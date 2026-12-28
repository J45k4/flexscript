"""Exercise the native SSH resolver against isolated loopback fixtures."""
from contextlib import ExitStack
import errno
import ipaddress
import os
from pathlib import Path
import random
import select
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[2]
QUESTION = b"\xc0\x0c"
V4 = socket.inet_pton(socket.AF_INET, "127.0.0.1")
V6 = b"\0" * 15 + b"\1"


def word(number):
    return struct.pack("!H", number)


def name(text):
    return b"".join(bytes([len(label)]) + label.encode("ascii")
                    for label in text.rstrip(".").lower().split(".")) + b"\0"


def rr(kind, data, owner=QUESTION, cls=1):
    return owner + struct.pack("!HHIH", kind, cls, 30, len(data)) + data


def reply(query, *answers, flags=0x8180, extra=()):
    return (query[:2] + struct.pack("!HHHHH", flags, 1, len(answers), 0, len(extra))
            + query[12:] + b"".join(answers) + b"".join(extra))


def read_exact(sock, n):
    data = bytearray()
    while len(data) < n:
        part = sock.recv(min(n - len(data), 8192))
        if not part:
            raise AssertionError(f"short stream after {len(data)} of {n} bytes")
        data.extend(part)
    return data


def bound(stack, address, kind, port=0):
    family = socket.AF_INET6 if ":" in address else socket.AF_INET
    sock = stack.enter_context(socket.socket(family, kind))
    sock.settimeout(4)
    sock.bind((address, port))
    return sock


def listeners(stack, address, *companions):
    # An ephemeral TCP port can be occupied by UDP or on another address.
    # Reserve the whole group before starting the probe, retrying only bind
    # collisions. Failures after the probe starts must always reach the test.
    for attempt in range(16):
        with ExitStack() as group:
            server = bound(group, address, socket.SOCK_STREAM)
            port = server.getsockname()[1]
            try:
                others = [bound(group, host, kind, port) for host, kind in companions]
            except OSError as exc:
                if exc.errno != errno.EADDRINUSE or attempt == 15:
                    raise
                continue
            server.listen(1)
            stack.enter_context(group.pop_all())
            return server, *others


def respond(udp, tcp, host, kind, action):
    query, source = udp.recvfrom(1024)
    expected = b"\x01\0\0\x01" + bytes(6) + name(host) + word(kind) + word(1)
    assert query[2:] == expected, (action, query[2:], expected)
    answer = rr(kind, V4 if kind == 1 else V6)
    good = reply(query, answer)
    if action == "silent":
        return
    if action == "tcp":
        udp.sendto(reply(query, flags=0x8380), source)
        with tcp.accept()[0] as peer:
            peer.settimeout(3)
            assert read_exact(peer, len(query) + 2) == word(len(query)) + query
            packet = word(len(good)) + good
            for block in (packet[:1], packet[1:3], packet[3:17], packet[17:]):
                peer.sendall(block)
                time.sleep(0.002)
        return
    if action == "forged":
        # A different source port cannot supply an answer even with the
        # right transaction and question. Follow it with a real negative.
        with socket.socket(udp.family, socket.SOCK_DGRAM) as other:
            other.bind((udp.getsockname()[0], 0))
            other.sendto(good, source)
        good = reply(query, flags=0x8183)
    elif action == "malformed":
        for bad in (bytes([good[0] ^ 1]) + good[1:], good[:13] + b"z" + good[14:],
                    good[:2] + word(0x0180) + good[4:],
                    good[:4] + word(2) + good[6:], good[:len(query)-1] + b"\2" + good[len(query):],
                    good[:-1], good + bytes(4096), good + b"\0"):
            udp.sendto(bad, source)
        return
    elif action == "alias":
        # Out-of-order CNAME with a compressed suffix in the first owner.
        # The target pointer references that earlier encoded owner.
        target = b"\x06target\xc0\x10"
        good = reply(query, rr(kind, V4, target), rr(5, word(0xc000 + len(query))))
    elif action in ("chain8", "chain9"):
        owner, chain = QUESTION, []
        for i in range(int(action[-1])):
            target = name(f"target{i}.example")
            chain.append(rr(5, target, owner))
            owner = target
        good = reply(query, *chain, rr(kind, V4, owner))
    elif action in ("records64", "records65"):
        good = reply(query, *([answer] * int(action[-2:])))
    elif action == "unrelated":
        good = reply(query, rr(kind, V4, name("elsewhere.test")), rr(kind, V4, cls=3),
                     extra=(answer,))
    elif action == "conflict":
        good = reply(query, rr(5, name("first.test")), rr(5, name("second.test")),
                     rr(kind, V4, name("first.test")), rr(kind, V4, name("second.test")))
    elif action == "cycle":
        good = reply(query, rr(5, QUESTION), rr(kind, V4, name("other.test")))
    elif action == "empty":
        good = reply(query)
    elif action != "address":
        raise ValueError(action)
    udp.sendto(good, source)


def exercise(binary, tmp, actions=(), *, host="Ssh.Example.", dest="127.0.0.1",
             resolver="127.0.0.1", hosts="", success=True, timeout=1600, fallback=False):
    with ExitStack() as stack:
        # Reserve the first hosts-file address without listening. It must
        # refuse the connection before the second hosts-file entry is tried.
        refused = [("127.0.0.2", socket.SOCK_STREAM)] if "127.0.0.2" in hosts else []
        server = listeners(stack, dest, *refused)[0]
        port = server.getsockname()[1]
        endpoints = [(resolver, socket.SOCK_DGRAM)]
        if fallback:
            endpoints.append(("127.0.0.2", socket.SOCK_DGRAM))
        tcp, udp, *first = listeners(stack, resolver, *endpoints)
        dns_port = tcp.getsockname()[1]
        config = f"search ignored.test\nnameserver invalid\nnameserver {resolver}\n"
        if fallback:
            config = "nameserver 127.0.0.2\n" + config
        (tmp / "hosts").write_text(hosts)
        (tmp / "resolv.conf").write_text(config)
        args = [binary, host, str(port), str(timeout), tmp / "hosts",
                tmp / "resolv.conf", str(dns_port)]
        started = time.monotonic()
        proc = subprocess.Popen(args, env={"PATH": ""})
        try:
            if first:
                respond(first[0], tcp, host, 1, "silent")
            for kind, action in actions:
                respond(udp, tcp, host, kind, action)
            if success:
                with server.accept()[0] as peer:
                    peer.settimeout(4)
                    # The client sets SO_SNDBUF to 4 KiB, then sends 256 KiB.
                    time.sleep(0.01)
                    assert read_exact(peer, 262144) == bytes(range(256)) * 1024
                    peer.sendall(b"d")
                    time.sleep(0.003)
                    peer.sendall(b"one")
            status = proc.wait(timeout=5)
            assert status == (0 if success else 60), (host, actions, status)
            assert not select.select([server, udp, tcp], [], [], 0)[0], (host, actions)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
        return time.monotonic() - started


def fixtures(binary, tmp):
    exercise(binary, tmp, hosts="127.0.0.1\tother SSH.example # alias\n")
    exercise(binary, tmp, hosts="127.0.0.2 ssh.example\n127.0.0.1 ssh.example")
    exercise(binary, tmp, hosts="127.0.0.2 ssh.example", success=False)
    exercise(binary, tmp, host="name.localhost")
    exercise(binary, tmp, host="01.2.3.4", success=False)
    exercise(binary, tmp, hosts=" " * 65537, success=False)
    exercise(binary, tmp, [(1, "address")], host=".".join(["a"*63]*3 + ["b"*61]))
    exercise(binary, tmp, [(1, "alias")])
    exercise(binary, tmp, [(1, "chain8")])
    exercise(binary, tmp, [(1, "records64")])
    exercise(binary, tmp, [(1, "tcp")])
    exercise(binary, tmp, [(1, "address")], fallback=True)
    for action in ("forged", "malformed", "unrelated", "conflict", "cycle", "chain9", "records65"):
        exercise(binary, tmp, [(1, action), (28, "empty")], success=False, timeout=400)
    elapsed = exercise(binary, tmp, [(1, "silent"), (28, "silent")], success=False, timeout=200)
    assert 0.18 <= elapsed < 1.0, elapsed
    try:
        with ExitStack() as stack:
            bound(stack, "::1", socket.SOCK_STREAM)
    except OSError as exc:
        if exc.errno not in (errno.EADDRNOTAVAIL, errno.EAFNOSUPPORT):
            raise
        print("IPv6 loopback unavailable, skipping IPv6 socket fixtures")
    else:
        exercise(binary, tmp, host="::1", dest="::1")
        exercise(binary, tmp, host="[::1]", dest="::1")
        exercise(binary, tmp, [(1, "empty"), (28, "address")], dest="::1", resolver="::1")


def check_addresses(binary, tmp):
    rng = random.Random(4271)
    records = bytearray()
    for _ in range(128):
        v4 = str(ipaddress.IPv4Address(rng.getrandbits(32)))
        v6 = ipaddress.IPv6Address(rng.getrandbits(128))
        short = str(ipaddress.IPv6Address(rng.getrandbits(64)))
        cut = rng.randrange(1, len(v6.exploded))
        for text in (v4, v6.exploded.upper(), short, "::ffff:" + v4,
                     "0" + v4, v4 + ".1", short + "::", v6.exploded[:cut]):
            family = socket.AF_INET6 if ":" in text else socket.AF_INET
            try:
                address = socket.inet_pton(family, text)
            except OSError:
                family, address = 0, b""
            records.extend(struct.pack("B46sB16s", len(text), text.encode("ascii"), family, address))
    vectors = tmp / "addresses"
    vectors.write_bytes(records)
    subprocess.run([binary, vectors], check=True, timeout=5, env={"PATH": ""})


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get(
        "FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="ssh-net-") as directory:
        tmp = Path(directory)
        for pipeline in ("ir", "direct"):
            binary = tmp / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/tests/net.flex",
                            "-o", binary], env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            if shutil.which("readelf"):
                headers = subprocess.check_output(["readelf", "-l", binary])
                assert b"INTERP" not in headers and b"DYNAMIC" not in headers
            subprocess.run([binary], check=True, timeout=10, env={"PATH": ""})
            check_addresses(binary, tmp)
            fixtures(binary, tmp)
            print(f"Passed isolated TCP and DNS tests ({pipeline})")


if __name__ == "__main__":
    main()
