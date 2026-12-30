#!/bin/sh
# Run as the newly authenticated test account in a disposable guest.
set -eu
test "$(id -un)" = trial
dir=/run/lopix-trial
exec >"$dir/user/desktop.log" 2>&1
loginctl show-session "$XDG_SESSION_ID" -p Service -p Leader -p Active -p Seat -p VTNr -p Class -p Type -p Desktop
scenario=$(cat "$dir/case")
socket=/run/lopix-keyring/session-$XDG_SESSION_ID
case "$scenario" in
    delayed)
        # The marker is created before the test launcher sleeps for 15 s.
        # PAM must already have retired and reaped that exact process.
        test -f "$dir/delayed"
        if ps -eo comm= | grep -q '^lopix-keyring-l$'; then exit 5; fi
        echo 'LOPIX delayed launcher reaped before desktop start' ;;
    early)
        test -S "$socket"
        touch "$dir/user/done"
        exit 0 ;;
    logout)
        # End the greetd session during a connected, incomplete delivery.
        # Never send a request. The child checks for EOF with no payload.
        python3 - "$socket" <<'PY'
import os, select, socket, sys, time
from pathlib import Path
# Start the EOF observer before timing the request. Keep the same logind
# session, but detach its terminal so a VT hangup cannot kill the observer
# between the PAM close and its result write. The observer exits in 200 ms.
ready, notify = os.pipe()
if os.fork():
    os.close(notify)
    assert os.read(ready, 1) == b"R"
    os._exit(0)
os.close(ready)
os.setsid()
with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as channel:
    channel.settimeout(.2)
    start = time.monotonic()
    channel.connect(sys.argv[1])
    # The real relay unlinks the endpoint as soon as it accepts. Require
    # that specific transition before allowing the session to end.
    assert not select.select([channel], [], [], .025)[0]
    assert not Path(sys.argv[1]).exists()
    os.write(notify, b"R")
    os.close(notify)
    assert channel.recv(1) == b""
    elapsed = time.monotonic() - start
    assert elapsed < .20
    Path("/run/lopix-trial/user/closed").write_text(str(round(elapsed * 1000)))
PY
        touch "$dir/user/done"
        exit 0 ;;
    expired)
        test -S "$socket"
        sleep 9
        test ! -e "$socket" ;;
esac
export XDG_CONFIG_HOME="$HOME/.config" DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
mode=headless
case "$(loginctl show-session "$XDG_SESSION_ID" -p Service --value)" in
    sddm|sddm-autologin) mode=native ;;
esac
/usr/bin/lopix-session-launcher --server-mode "$mode" --server-arg --software --no-notifications &
desktop=$!
call() {
    gdbus call --session --dest org.freedesktop.secrets --object-path /org/freedesktop/secrets --method "$@"
}
status() { call org.lopix.Keyring1.Status 2>/dev/null || :; }
owner() {
    gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.GetConnectionUnixProcessID org.freedesktop.secrets 2>/dev/null |
        sed -n 's/^(uint32 \([0-9]*\),)$/\1/p'
}
for i in $(seq 1 65); do
    state=$(status)
    if test "$state" = "('unlocked',)"; then break; fi
    sleep .08
done
echo "$state" > "$dir/user/state"
loginctl show-session "$XDG_SESSION_ID" -p Desktop -p Type -p Service -p VTNr
if test "$scenario" = normal; then
    test "$state" = "('unlocked',)"
    pid=$(owner)
    test -n "$pid"
    test "$(ps -p "$pid" -o comm=)" = lopix-keyring
    call org.freedesktop.Secret.Service.Lock "['/org/freedesktop/secrets/aliases/default']" >/dev/null
    test "$(status)" = "('locked',)"
    kill -TERM "$pid"
    for i in $(seq 1 100); do
        next=$(owner)
        if test -n "$next" && test "$next" != "$pid"; then break; fi
        sleep .05
    done
    test -n "$next"
    test "$next" != "$pid"
    sleep .4
    test "$(status)" = "('locked',)"
    echo "LOPIX locked and restarted under the same login"
fi
touch "$dir/user/done"
wait "$desktop"
