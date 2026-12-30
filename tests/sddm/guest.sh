#!/bin/sh
# Single-use KVM test only. All fixtures use the public v1 test vector.
set -eu
test "$(systemd-detect-virt)" = kvm
test "$(cat /proc/sys/kernel/hostname)" = trial
test "$(pwd)" = /mnt/lopix
test "$(findmnt -n -o FSTYPE /mnt/lopix)" = iso9660
test -f ./lopix-test-guest
test ! -e /home/trial
if id trial >/dev/null 2>&1; then exit 2; fi
scenario=$1
policy=/etc/pam.d/sddm
original=$(sha256sum "$policy")
others=$(sha256sum /etc/pam.d/sddm-autologin /etc/pam.d/sddm-greeter /etc/pam.d/system-login)
case "$scenario" in
    custom) echo '# Admin-defined login configuration' >> "$policy"; original=$(sha256sum "$policy") ;;
    upgrade) pacman -U --noconfirm v1/*.zst ;;
    late) pacman -R --noconfirm sddm ;;
esac
pacman -U --noconfirm packages/lopix-server-*.zst packages/lopix-desktop-*.zst packages/lopix-keyring-*.zst
if test "$scenario" = late; then pacman -U --noconfirm sddm-*.zst; fi
test "$others" = "$(sha256sum /etc/pam.d/sddm-autologin /etc/pam.d/sddm-greeter /etc/pam.d/system-login)"
enroll=/usr/lib/lopix/keyring-enroll
if test "$scenario" = custom; then
    test "$original" = "$(sha256sum "$policy")"
else
    test "$(grep -c pam_lopix_keyring.so "$policy")" = 2
    enrolled=$(sha256sum "$policy")
    "$enroll" install sddm
    test "$enrolled" = "$(sha256sum "$policy")"
    "$enroll" remove sddm
    test "$original" = "$(sha256sum "$policy")"
    "$enroll" install sddm
    test "$enrolled" = "$(sha256sum "$policy")"
fi
echo "LOPIX package and policy checked"
if test "$scenario" = removed; then
    pacman -R --noconfirm lopix-desktop lopix-keyring-login
    test "$original" = "$(sha256sum "$policy")"
    test ! -e /usr/lib/security/pam_lopix_keyring.so
    test -x /usr/lib/lopix/lopix-keyring
    echo "LOPIX sddm removed passed"
    exit 0
fi
install -d -m755 /opt/lopix-test /opt/lopix-test/sessions /opt/lopix-test/empty
install -m755 session.sh /opt/lopix-test
install -d -m1777 /tmp/.X11-unix
useradd -m -s /bin/sh trial
printf 'trial:synthetic\n' | chpasswd
dir=/run/lopix-trial
install -d -m755 "$dir"
install -d -m700 -o trial -g trial "$dir/user"
home=/home/trial
runuser -u trial -- mkdir -p "$home/.local/share/lopix/keyring"
vault="$home/.local/share/lopix/keyring"
chmod 700 "$vault"
install -m600 -o trial -g trial sample "$vault/vault.v1"
echo "$scenario" > "$dir/case"
desktop=LOPIX
case "$scenario" in
    normal|early|expired|custom|logout|autologin) ;;
    upgrade|late) echo normal > "$dir/case" ;;
    manual)
        runuser -u trial -- sh -c 'mkdir -p ~/.config/lopix; echo 5 > ~/.config/lopix/keyring.conf' ;;
    other) desktop=OTHER ;;
    missing) mv /usr/lib/lopix/lopix-keyring-login /run/missing ;;
    unenrolled)
        "$enroll" remove sddm
        pacman -U --noconfirm packages/lopix-keyring-login-*.zst
        test "$original" = "$(sha256sum "$policy")" ;;
    *) exit 2 ;;
esac
# A single test-only session preserves SDDM's real PAM and logind path.
cat >/opt/lopix-test/sessions/test.desktop <<SESSION
[Desktop Entry]
Type=Application
Name=Lopix test
Exec=/opt/lopix-test/session.sh
DesktopNames=$desktop
SESSION
theme=/usr/share/sddm/themes/lopix-test
install -d -m755 "$theme" /etc/sddm.conf.d
cat >"$theme/metadata.desktop" <<'THEME'
[SddmGreeterTheme]
Name=Lopix test
MainScript=Main.qml
QtVersion=6
THEME
cat >"$theme/Main.qml" <<'QML'
import QtQuick
Rectangle {
    Timer {
        interval: 700
        running: true
        onTriggered: sddm.login("trial", "synthetic", 0)
    }
}
QML
cat >/etc/sddm.conf.d/guest.conf <<'CONF'
[General]
DisplayServer=x11
GreeterEnvironment=QT_QUICK_BACKEND=software
[Theme]
Current=lopix-test
[X11]
SessionDir=/opt/lopix-test/empty
[Wayland]
SessionDir=/opt/lopix-test/sessions
CONF
if test "$scenario" = autologin; then
    printf '%s\n' '[Autologin]' 'User=trial' 'Session=test.desktop' >>/etc/sddm.conf.d/guest.conf
fi
systemctl stop getty@tty1.service
systemctl start sddm
for i in $(seq 1 200); do
    if test -e "$dir/user/done"; then break; fi
    sleep .1
done
cat "$dir/user/desktop.log" 2>/dev/null || :
cat "$dir/user/state" 2>/dev/null || :
test -f "$dir/user/done"
if test "$scenario" = autologin; then
    grep -qx 'Service=sddm-autologin' "$dir/user/desktop.log"
else
    grep -qx 'Service=sddm' "$dir/user/desktop.log"
fi
grep -qx 'Active=yes' "$dir/user/desktop.log"
case "$scenario" in
    normal|upgrade|late)
        grep -qx 'Type=wayland' "$dir/user/desktop.log"
        grep -qx 'Type=x11' "$dir/user/desktop.log"
        grep -Fxq "('unlocked',)" "$dir/user/state" ;;
    early) sleep .5 ;;
    logout) sleep .5; test -s "$dir/user/closed" ;;
    *) grep -Fxq "('locked',)" "$dir/user/state" ;;
esac
test -z "$(find /run/lopix-keyring -type s -print 2>/dev/null)"
test "$(sha256sum <sample)" = "$(sha256sum <"$vault/vault.v1")"
if journalctl -b -u sddm --no-pager | grep -q synthetic; then exit 4; fi
echo "LOPIX sddm $scenario passed"
