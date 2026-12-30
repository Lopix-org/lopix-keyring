FICSH_ROOT ?= $(HOME)/Desktop/FicshScript
FICSHC ?= $(FICSH_ROOT)/build/ficshc
LOPIX_LIBS_REPO ?= ../lopix-libs
include dependencies.lock
MEMORY ?= fast
CRYPTO_ABI ?= $(if $(wildcard /usr/lib/libcrypto.so.4 /usr/lib64/libcrypto.so.4),4,3)
ifneq ($(CRYPTO_ABI),3)
ifneq ($(CRYPTO_ABI),4)
$(error Choose CRYPTO_ABI=3 or CRYPTO_ABI=4)
endif
endif
OUT = build/crypto$(CRYPTO_ABI)-$(MEMORY)
LIBS = build/libs-$(LOPIX_LIBS_REV)-$(CRYPTO_ABI)
FLAGS = -O2 --memory=$(MEMORY) --mem-warnings-as-errors --mem-strict-static -Wmem-unchecked-alloc
COMPILE = $(FICSHC) -I src -I $(LIBS)/src -I $(FICSH_ROOT) $(FLAGS)
MODS = $(wildcard src/keyring/*.fsc)
unexport DISPLAY XAUTHORITY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS SSH_AUTH_SOCK
# Optional package probe on an Arch-family build host. Overlay only the
# selected files in the private mount namespace. Resolve all links up front.
ifneq ($(TARGET_ROOT),)
TARGET_LIB = $(firstword $(wildcard $(TARGET_ROOT)/usr/lib/x86_64-linux-gnu $(TARGET_ROOT)/usr/lib64))
OVERLAY = --ro-bind $(realpath $(TARGET_ROOT)/usr/bin/secret-tool) /usr/bin/secret-tool \
 --ro-bind $(realpath $(TARGET_LIB)/libcrypto.so.$(CRYPTO_ABI)) /usr/lib/libcrypto.so.$(CRYPTO_ABI) \
 --ro-bind $(realpath $(TARGET_LIB)/libsecret-1.so.0) /usr/lib/libsecret-1.so.0.0.0
endif
PRIVATE = bwrap --die-with-parent --new-session --unshare-all --clearenv \
 --ro-bind /usr /usr --ro-bind /etc /etc --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib64 /lib64 \
 --tmpfs /usr/share/dbus-1/services --tmpfs /etc/pam.d --dev /dev --proc /proc --tmpfs /tmp \
 --perms 0700 --dir /tmp/home --perms 0700 --dir /tmp/run --setenv XDG_RUNTIME_DIR /tmp/run \
 --setenv HOME /tmp/home --setenv LANG C.UTF-8 --setenv PATH /usr/bin --setenv LOPIX_KEYRING_TEST 1 \
 $(OVERLAY) --ro-bind $(abspath $(OUT)) /suite --chdir /tmp -- /usr/bin/timeout 30

.PHONY: all test matrix transfer pam integration
all: $(OUT)/provider
$(LIBS)/ready: dependencies.lock Makefile
	mkdir -p $(@D)
	git -C "$(LOPIX_LIBS_REPO)" archive $(LOPIX_LIBS_REV) src tests/service/transfer.fsc LICENSE NOTICE >$(@D)/input.tar
	tar -xf $(@D)/input.tar -C $(@D)
	sed -i 's/^extern "libcrypto\.so\.3"/extern "libcrypto.so.$(CRYPTO_ABI)"/' $(@D)/src/lopix/service/secret_*.fsc
	touch $@
$(OUT):
	mkdir -p $@
$(OUT)/provider: src/main.fsc $(MODS) $(LIBS)/ready | $(OUT)
	$(COMPILE) $< -o $@
$(OUT)/transfer: $(LIBS)/ready | $(OUT)
	$(COMPILE) $(LIBS)/tests/service/transfer.fsc -o $@
$(OUT)/pam_probe.so: tests/pam_probe.fsc Makefile | $(OUT)
	$(FICSHC) -I $(FICSH_ROOT) $(FLAGS) --shared $< -o $@
$(OUT)/%: tests/%.fsc $(MODS) $(LIBS)/ready | $(OUT)
	$(COMPILE) $< -o $@
transfer: $(OUT)/transfer
	$(PRIVATE) /suite/transfer
pam: $(OUT)/pam_probe.so $(OUT)/pam
	printf '%s\n' 'auth required /suite/pam_probe.so' 'session required /suite/pam_probe.so' >$(OUT)/lopix-probe
	$(PRIVATE) /suite/pam
integration: $(OUT)/provider $(OUT)/suite
	$(PRIVATE) dbus-run-session -- /suite/suite
test: transfer pam integration
matrix:
	$(MAKE) test MEMORY=fast CRYPTO_ABI=3
	$(MAKE) test MEMORY=strict CRYPTO_ABI=3
	$(MAKE) test MEMORY=fast CRYPTO_ABI=4
	$(MAKE) test MEMORY=strict CRYPTO_ABI=4
