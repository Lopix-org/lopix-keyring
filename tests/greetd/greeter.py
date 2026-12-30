#!/usr/bin/python3
"""Disposable guest only. Drive greetd's documented greeter protocol."""
import json
import os
from pathlib import Path
import socket
import struct
import time

# Same public test vector as tests/vault.fsc. This program never takes input
# from a person, a process environment variable or a real account.
case = Path("/run/lopix-trial/case").read_text().strip()
started = Path("/run/lopix-trial/greeter/started")
if case == "stop" or started.exists():
    time.sleep(60)
    raise SystemExit

with socket.socket(socket.AF_UNIX) as channel:
    channel.settimeout(8)
    channel.connect(os.environ["GREETD_SOCK"])

    def exchange(kind, **fields):
        data = json.dumps({"type": kind, **fields}).encode()
        channel.sendall(struct.pack("=I", len(data)) + data)
        size, = struct.unpack("=I", channel.recv(4, socket.MSG_WAITALL))
        assert 0 < size < 65536
        return json.loads(channel.recv(size, socket.MSG_WAITALL))

    reply = exchange("create_session", username="trial")
    prompts = 0
    for _ in range(10):
        if reply["type"] != "auth_message":
            break
        response = None
        if reply["auth_message_type"] == "secret":
            prompts += 1
            assert prompts == 1 and case != "passwordless"
            response = "example-change" if case in ("changed", "denied") else "synthetic"
        reply = exchange("post_auth_message_response", response=response)
    if case in ("denied", "account"):
        assert reply["type"] == "error" and prompts == 1
        Path("/run/lopix-trial/greeter/rejected").touch()
        time.sleep(60)
        raise SystemExit
    assert reply["type"] == "success"
    assert prompts == (0 if case == "passwordless" else 1)
    started.touch()
    reply = exchange("start_session", cmd=["/opt/lopix-test/session.sh"], env=[])
    assert reply["type"] == "success"
