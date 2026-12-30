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
LIBS_SOURCE ?=
LIBS = build/libs-$(LOPIX_LIBS_REV)-$(CRYPTO_ABI)$(if $(LIBS_SOURCE),-export)
FLAGS = -O2 --memory=$(MEMORY) --mem-warnings-as-errors --mem-strict-static -Wmem-unchecked-alloc
COMPILE = $(FICSHC) -I src -I $(LIBS)/src -I $(FICSH_ROOT) $(FLAGS)
MODS = $(wildcard src/keyring/*.fsc)
LOGIN_MODS = $(wildcard src/login/*.fsc)
unexport DISPLAY XAUTHORITY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS SSH_AUTH_SOCK
# Optional extracted distro userspace. No host libraries are mounted when set.
TARGET_ROOT ?=
PRIVATE = timeout 30 bwrap --die-with-parent --new-session --unshare-all --clearenv \
 --ro-bind $(TARGET_ROOT)/usr /usr --ro-bind $(TARGET_ROOT)/etc /etc --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib64 /lib64 \
 --tmpfs /usr/share/dbus-1/services --tmpfs /etc/pam.d --dev /dev --proc /proc --tmpfs /tmp \
 --perms 0700 --dir /tmp/home --perms 0700 --dir /tmp/run --setenv XDG_RUNTIME_DIR /tmp/run \
 --setenv HOME /tmp/home --setenv LANG C.UTF-8 --setenv PATH /usr/bin --setenv LOPIX_KEYRING_TEST 1 \
 --ro-bind $(abspath $(OUT)) /suite --ro-bind $(abspath tests/data/v1.bin) /vector \
 $(CROSS) --chdir /tmp --

.PHONY: all test matrix transfer pam integration daemon persistent
all: daemon
daemon: $(OUT)/lopix-keyring
ifneq ($(LIBS_SOURCE),)
$(LIBS)/ready: $(wildcard $(LIBS_SOURCE)/src/lopix/service/*.fsc)
endif
$(LIBS)/ready: dependencies.lock Makefile
	mkdir -p $(@D)
ifeq ($(LIBS_SOURCE),)
	git -C "$(LOPIX_LIBS_REPO)" archive $(LOPIX_LIBS_REV) src tests/service/transfer.fsc tests/service/secrets.fsc LICENSE NOTICE >$(@D)/input.tar
	tar -xf $(@D)/input.tar -C $(@D)
else
	cp -R "$(LIBS_SOURCE)/src" "$(LIBS_SOURCE)/LICENSE" "$(LIBS_SOURCE)/NOTICE" $(@D)/
	if test -f "$(LIBS_SOURCE)/tests/service/transfer.fsc"; then mkdir -p $(@D)/tests/service; cp "$(LIBS_SOURCE)/tests/service/"*.fsc $(@D)/tests/service/; fi
endif
	sed -i 's/^extern "libcrypto\.so\.3"/extern "libcrypto.so.$(CRYPTO_ABI)"/' $(@D)/src/lopix/service/secret_*.fsc
	touch $@
$(OUT):
	mkdir -p $@
$(OUT)/provider: src/main.fsc $(MODS) $(LIBS)/ready | $(OUT)
	$(COMPILE) $< -o $@
$(OUT)/lopix-keyring: src/daemon.fsc $(MODS) $(LOGIN_MODS) $(LIBS)/ready | $(OUT)
	$(COMPILE) $< -o $@
$(OUT)/transfer: $(LIBS)/ready | $(OUT)
	$(COMPILE) $(LIBS)/tests/service/transfer.fsc -o $@
$(OUT)/pam_probe.so: tests/pam_probe.fsc Makefile | $(OUT)
	$(FICSHC) -I $(FICSH_ROOT) $(FLAGS) --shared $< -o $@
# SDDM and greetd share these production binaries. Retain the original
# staging location for packaging compatibility. Never install the private
# test binaries in the parent directory. The provider is independent of PAM.
.PHONY: login-package
$(OUT)/greetd:
	mkdir -p $@
$(OUT)/greetd/pam_lopix_keyring.so: src/login/pam.fsc $(LOGIN_MODS) $(MODS) $(LIBS)/ready | $(OUT)/greetd
	$(COMPILE) --shared $< -o $@
$(OUT)/greetd/lopix-keyring-login: src/login/relay.fsc $(LOGIN_MODS) $(MODS) $(LIBS)/ready | $(OUT)/greetd
	$(COMPILE) $< -o $@
login-package: $(OUT)/greetd/pam_lopix_keyring.so $(OUT)/greetd/lopix-keyring-login
	@for program in $^; do \
		imports=$$(readelf -d $$program | sed -n 's/.*Shared library: \[\(libcrypto\.so\.[^]]*\|libssl\.so[^]]*\|libsodium\.so[^]]*\)\].*/\1/p'); \
		case "$$program" in *.so) want=libcrypto.so.$(CRYPTO_ABI) ;; *) want="" ;; esac; \
		test "$$imports" = "$$want" || { echo "Unexpected crypto import in $$program"; exit 1; }; \
	done
# Login test fixtures are never part of 'all' or an installation target.
.PHONY: login login-test
$(OUT)/pam_lopix_fixture.so: tests/login_module.fsc $(LOGIN_MODS) $(MODS) $(LIBS)/ready | $(OUT)
	$(COMPILE) --shared $< -o $@
$(OUT)/login_auth.so: tests/login_auth.fsc $(LIBS)/ready | $(OUT)
	$(COMPILE) --shared $< -o $@
$(OUT)/fixture-relay: tests/login_helper.fsc $(LOGIN_MODS) $(MODS) $(LIBS)/ready | $(OUT)
	$(COMPILE) $< -o $@
$(OUT)/login $(OUT)/login_provider: $(LOGIN_MODS)
login: $(OUT)/pam_lopix_fixture.so $(OUT)/login_auth.so $(OUT)/fixture-relay $(OUT)/login_provider $(OUT)/login
	printf '%s\n' 'auth required /suite/login_auth.so' 'auth optional /suite/pam_lopix_fixture.so' \
	 'account required /suite/login_auth.so' 'session required /suite/login_auth.so' \
	 'session optional /suite/pam_lopix_fixture.so' >$(OUT)/lopix-fixture
	sed '/pam_lopix_fixture/d' $(OUT)/lopix-fixture >$(OUT)/lopix-no-plugin
login-test: login
	$(PRIVATE) dbus-run-session -- /suite/login
$(OUT)/%: tests/%.fsc $(MODS) $(LOGIN_MODS) $(LIBS)/ready | $(OUT)
	$(COMPILE) $< -o $@
transfer: $(OUT)/transfer
	$(PRIVATE) /suite/transfer
pam: $(OUT)/pam_probe.so $(OUT)/pam
	printf '%s\n' 'auth required /suite/pam_probe.so' 'session required /suite/pam_probe.so' >$(OUT)/lopix-probe
	$(PRIVATE) /suite/pam
integration: $(OUT)/provider $(OUT)/suite
	$(PRIVATE) dbus-run-session -- /suite/suite
.PHONY: native
$(OUT)/native: $(LIBS)/ready | $(OUT)
	$(COMPILE) $(LIBS)/tests/service/secrets.fsc -o $@
$(OUT)/harness: tests/harness.fsc tests/collections.fsc $(LOGIN_MODS) $(MODS) $(LIBS)/ready | $(OUT)
	$(COMPILE) -I tests $< -o $@
BUS_PROGRAMS = $(OUT)/isolated $(OUT)/harness $(OUT)/prompt
native: $(BUS_PROGRAMS) $(OUT)/native $(OUT)/restart
	$(PRIVATE) dbus-run-session -- /suite/harness native setup store verify restart locked cancel unlock verify change restart locked unlock verify lock lookup-interactive remove missing store remove-item missing
	$(PRIVATE) /suite/restart
.PHONY: recovery collections
collections: $(BUS_PROGRAMS) $(OUT)/native
	$(PRIVATE) dbus-run-session -- /suite/harness collections
recovery: $(BUS_PROGRAMS) $(OUT)/native
	$(PRIVATE) dbus-run-session -- /suite/harness recovery
persistent: $(BUS_PROGRAMS)
	$(PRIVATE) dbus-run-session -- /suite/harness stock
.PHONY: vault benchmark abi
benchmark: $(OUT)/vault
	$(PRIVATE) /suite/vault benchmark
abi: $(OUT)/provider $(OUT)/vault $(OUT)/transfer $(OUT)/lopix-keyring
	@for program in $^; do \
		imports=$$(readelf -d $$program | sed -n 's/.*Shared library: \[\(libcrypto\.so\.[^]]*\|libssl\.so[^]]*\|libsodium\.so[^]]*\)\].*/\1/p'); \
		test "$$imports" = "libcrypto.so.$(CRYPTO_ABI)" || { echo "Unexpected crypto import in $$program"; exit 1; }; \
	done
vault: $(OUT)/vault
	$(PRIVATE) /suite/vault
	ulimit -l 0 && $(PRIVATE) /suite/vault no-lock
test: abi transfer pam integration vault native persistent recovery collections login-test
matrix:
	$(MAKE) test MEMORY=fast CRYPTO_ABI=3
	$(MAKE) test MEMORY=strict CRYPTO_ABI=3
	$(MAKE) test MEMORY=fast CRYPTO_ABI=4
	$(MAKE) test MEMORY=strict CRYPTO_ABI=4
	$(MAKE) exchange MEMORY=fast
	$(MAKE) exchange MEMORY=strict
.PHONY: exchange
exchange: CROSS = --ro-bind $(abspath build/crypto3-$(MEMORY)/vault) /v3 --ro-bind $(abspath build/crypto4-$(MEMORY)/vault) /v4
exchange:
	$(MAKE) build/crypto3-$(MEMORY)/vault CRYPTO_ABI=3
	$(MAKE) build/crypto4-$(MEMORY)/vault CRYPTO_ABI=4
	$(PRIVATE) sh -ec '/v3 create && /v4 update && /v3 verify'
	$(PRIVATE) sh -ec '/v4 create && /v3 update && /v4 verify'
