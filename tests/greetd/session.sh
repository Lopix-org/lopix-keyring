#!/bin/sh
# Run as the newly authenticated test account in a disposable guest.
set -eu
test "$(id -un)" = trial
dir=/run/lopix-trial
exec >"$dir/user/desktop.log" 2>&1
loginctl show-session "$XDG_SESSION_ID" -p Service -p Leader -p Active -p Seat -p VTNr -p Class -p Type
scenario=$(cat "$dir/case")
socket=/run/lopix-keyring/session-$XDG_SESSION_ID
case "$scenario" in
    delayed)
        # The marker is created before the test launcher sleeps for 15 s.
        # PAM must already have retired and reaped that exact process.
        test -f "$dir/delayed"
        if ps -eo comm= | grep -q '^lopix-keyring-l$'; then exit 5; fi
        echo 'LOPIX delayed launcher reaped before desktop start' ;;
    logout)
        # End the greetd session during a connected, incomplete delivery.
        # Never send a request. The child checks for EOF with no payload.
        python3 - "$socket" <<'PY'
import os, select, socket, sys, time
from pathlib import Path
with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as channel:
    channel.settimeout(.2)
    start = time.monotonic()
    channel.connect(sys.argv[1])
    # Synchronize while the socket is connected and the session is live.
    # The relay waits 250 ms for the first request, starting after accept.
    assert not select.select([channel], [], [], .025)[0]
    if os.fork() == 0:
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
/usr/bin/lopix-session-launcher --server-mode headless --server-arg --software --no-notifications &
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
