"""Scripted Git replies for the disposable sshd. No command execution."""
import os
from pathlib import Path
import re
import signal
import sys
import time


def pkt(data):
    return f"{len(data) + 4:04x}".encode() + data


def send(data):
    sys.stdout.buffer.write(data)
    sys.stdout.buffer.flush()


def upload(case, base):
    oid = (base / "oid").read_bytes()
    caps = b"symref=HEAD:refs/heads/main object-format=sha1"
    if case.startswith("band-"):
        caps += b" side-band-64k"
    adv = pkt(oid + b" HEAD\0" + caps + b"\n") + pkt(oid + b" refs/heads/main\n") + b"0000"
    bad = {
        "invalid": b"fff1",
        "short": b"0040incomplete",
        "delimiter": b"0001",
        "empty": b"0004",
        "nonhex": b"g004",
        "err": pkt(b"ERR refused\x1b[2J\n"),
        "bad-name": pkt(oid + b" refs/heads/../config\n"),
        "bad-oid": pkt(b"x" * 40 + b" HEAD\n"),
        "bad-caps": pkt(oid + b" HEAD\0agent=first\0agent=other\n"),
        "bad-head": pkt(oid + b" HEAD\0symref=HEAD:refs/../config\n"),
        "bad-format": pkt(oid + b" HEAD\0object-format=sha256\n"),
        "duplicate-refs": adv[:-4] + pkt(oid + b" HEAD\n") + b"0000",
        "bad-boundary": adv[:-4] + pkt(b"shallow " + b"0" * 40 + b"\n") + b"0000",
    }
    if case in bad:
        send(bad[case])
        return
    if case == "fragment":
        # Split both headers and bodies across SSH data messages.
        for ch in pkt(b"version 1\n") + adv:
            send(bytes([ch]))
            time.sleep(.002)
    else:
        send(adv)
    request = sys.stdin.buffer.read()
    if request == b"0000":
        if case == "trailing":
            send(b"0000")
        elif case == "signalled":
            os.kill(os.getpid(), signal.SIGTERM)
        elif case == "exit":
            sys.exit(17)
        elif case == "fragment":
            sys.stderr.buffer.write(b"progress\x1b[2J\n" * 100000)
        return
    assert request.startswith(b"00") and b"want " + oid in request and request.endswith(pkt(b"done\n"))
    if case == "bad-ack":
        send(pkt(b"ACK " + b"a" * 40 + b"\n"))
        return
    send(pkt(b"NAK\n"))
    body = (base / "small.pack").read_bytes()
    if case == "bad-checksum":
        body = body[:-1] + bytes([body[-1] ^ 1])
    if case == "short-pack":
        body = body[:16]
    if case.startswith("band-"):
        if case == "band-error":
            send(pkt(b"\3stopped\n"))
        elif case == "band-invalid":
            send(pkt(b"\4invalid\n"))
        else:
            send(pkt(b"\2progress\n") + pkt(b"\1" + body))
            if case != "band-no-flush":
                send(b"0000")
    else:
        send(body)
    if case in ("pack-exit", "band-exit"):
        sys.exit(19)


def receive(case):
    caps = b"agent=fixture"
    if case != "no-status":
        caps += b" report-status"
    send(pkt(b"0" * 40 + b" capabilities^{}\0" + caps + b"\n") + b"0000")
    if case == "no-status":
        return
    if case == "busy":
        sys.stderr.buffer.write(b"busy\x1b\n" * 600000)
        sys.stderr.buffer.flush()
    data = sys.stdin.buffer.read()
    assert b" refs/heads/test\0" in data and b"report-status" in data and b"0000PACK" in data
    unpack = pkt(b"unpack ok\n")
    ok = pkt(b"ok refs/heads/test\n")
    responses = {
        "busy": unpack + pkt(b"ng refs/heads/test denied\n") + b"0000",
        "failed-unpack": pkt(b"unpack failed\n") + ok + b"0000",
        "missing": unpack + b"0000",
        "mismatch": unpack + pkt(b"ok refs/heads/rest\n") + b"0000",
        "prefix": unpack + pkt(b"ok refs/heads/test-more\n") + b"0000",
        "rejected": unpack + pkt(b"ng refs/heads/test denied\n") + b"0000",
        "duplicate": unpack + ok * 2 + b"0000",
        "no-flush": unpack + ok,
        "extra": unpack + ok + b"00000000",
    }
    send(responses.get(case, unpack + ok + b"0000"))
    if case == "exit":
        sys.exit(23)


if __name__ == "__main__":
    service, case = re.fullmatch(r"git-(upload|receive)-pack '([a-z-]+)'",
                                 os.environ["SSH_ORIGINAL_COMMAND"]).groups()
    if service == "upload":
        upload(case, Path(sys.argv[1]))
    else:
        receive(case)
