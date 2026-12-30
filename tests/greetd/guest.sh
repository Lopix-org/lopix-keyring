#!/bin/sh
# Disposable offline KVM fixture only. Start each scenario in a fresh overlay.
set -eu
test "$(systemd-detect-virt)" = kvm
test "$(hostname)" = trial
test "$(pwd)" = /mnt/lopix
test "$(findmnt -n -o FSTYPE /mnt/lopix)" = iso9660
test -f ./lopix-test-guest
test ! -e /home/trial
if id trial >/dev/null 2>&1; then exit 2; fi
test "$(dpkg-query -W -f='${Version}' greetd)" = 0.10.3-4
scenario=$1
export DEBIAN_FRONTEND=noninteractive
systemctl stop getty@tty1.service
install -d -m755 /opt/lopix-test
install -m755 greeter.py session.sh /opt/lopix-test
install -d -m1777 /tmp/.X11-unix
useradd -m -s /bin/sh trial
python3 - "$scenario" <<'PY'
import subprocess, sys
def change(test_value):
    subprocess.run(["chpasswd"], input=b"trial:" + test_value + b"\n", check=True)
change(b"synthetic")
if sys.argv[1] == "changed":
    change(b"example-change")
if sys.argv[1] == "passwordless":
    subprocess.run(["passwd", "-d", "trial"], check=True)
PY
dir=/run/lopix-trial
install -d -m755 "$dir"
install -d -m700 -o _greetd "$dir/greeter"
install -d -m700 -o trial "$dir/user"
home=/home/trial
runuser -u trial -- mkdir -p "$home/.config/lopix" "$home/.local/share/lopix/keyring"
vault="$home/.local/share/lopix/keyring"
chmod 700 "$vault"
install -m600 -o trial -g trial sample "$vault/vault.v1"
pref="$home/.config/lopix/keyring.conf"
runuser -u trial -- sh -c 'echo 1 >"$1"' test "$pref"
echo "$scenario" > "$dir/case"
helper=/usr/lib/lopix/lopix-keyring-login
module=/usr/lib/x86_64-linux-gnu/security/pam_lopix_keyring.so
test -f "$module"
test -x "$helper"
install -m644 /usr/share/doc/lopix-keyring-login/examples/pam-greetd-lopix.example /etc/pam.d/greetd
vt=1
case "$scenario" in
    normal|denied|changed|passwordless|expired|early|logout|slow|delayed) ;;
    account) chage -E 1970-01-02 trial ;;
    missing) mv "$helper" "$helper.off" ;;
    unsafe) chmod 0644 "$vault/vault.v1" ;;
    disabled) echo 0 > "$pref" ;;
    unsupported) vt=2; systemctl mask --runtime --now getty@tty2.service autovt@tty2.service ;;
    removed)
        dpkg --purge lopix-keyring-login
        test ! -e "$module"
        test ! -e "$helper"
        test -x /usr/lib/lopix/lopix-keyring ;;
    *) exit 2 ;;
esac
cat >/etc/greetd/config.toml <<CONFIG
[terminal]
vt = $vt
[default_session]
command = "/opt/lopix-test/greeter.py"
user = "_greetd"
CONFIG
chvt "$vt"
systemctl start greetd
for i in $(seq 1 240); do
    if test -e "$dir/user/done" || test -e "$dir/greeter/rejected"; then break; fi
    sleep .1
done
cat "$dir/user/desktop.log" 2>/dev/null || :
cat "$dir/user/state" 2>/dev/null || :
if test "$scenario" = denied || test "$scenario" = account; then
    test -f "$dir/greeter/rejected"
    test ! -e "$dir/user/desktop.log"
else
    test -f "$dir/user/done"
    grep -qx 'Service=greetd' "$dir/user/desktop.log"
    grep -qx 'Active=yes' "$dir/user/desktop.log"
    case "$scenario" in
        normal) grep -Fxq "('unlocked',)" "$dir/user/state" ;;
        early) sleep .5 ;;
        logout)
            sleep .5
            test -s "$dir/user/closed"
            echo "LOPIX logout closed pending connection in $(cat "$dir/user/closed") ms" ;;
        slow) test -f "$dir/user/validated"; grep -Fxq "('locked',)" "$dir/user/state" ;;
        disabled) test ! -s "$dir/user/state" || grep -qx '' "$dir/user/state" ;;
        unsafe) grep -Eq "damaged|locked" "$dir/user/state" ;;
        *) grep -Fxq "('locked',)" "$dir/user/state" ;;
    esac
fi
sleep .3
test -z "$(find /run/lopix-keyring -type s -print 2>/dev/null)"
if ps -eo comm= | grep -q '^lopix-keyring-l$'; then exit 3; fi
cmp sample "$vault/vault.v1"
if journalctl -b -u greetd --no-pager | grep -Eq 'synthetic|example-change'; then exit 4; fi
echo "LOPIX greetd $scenario passed"
