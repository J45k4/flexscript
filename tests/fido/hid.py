"""Offline CTAPHID peer. Only inherited Unix socketpairs and pipes are used."""
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import select
import socket
import struct
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[2]
BROADCAST = 0xFFFFFFFF
CID = 0x812345FE
OTHER = 0x92345612
INIT, CBOR, CANCEL, KEEPALIVE, ERROR = 0x86, 0x90, 0x91, 0xBB, 0xBF
MAXIMUM = 57 + 128 * 59


def first(cid, cmd, count, data=b""):
    return (struct.pack(">IBH", cid, cmd, count) + data[:57]).ljust(64, b"\0")


def frames(cid, cmd, data):
    yield first(cid, cmd, len(data), data)
    for seq, pos in enumerate(range(57, len(data), 59)):
        yield (struct.pack(">IB", cid, seq) + data[pos:pos + 59]).ljust(64, b"\0")


def read_report(sock):
    if sock.type == socket.SOCK_STREAM:
        raw = bytearray()
        while len(raw) < 65:
            piece = sock.recv(65 - len(raw))
            if not piece:
                break
            raw.extend(piece)
    else:
        raw = sock.recv(66)
    if len(raw) != 65 or raw[0] != 0:
        raise AssertionError(f"expected unnumbered 65-byte write, got {raw!r}")
    return bytes(raw[1:])


def expect(sock, cmd, data):
    for expected in frames(CID, cmd, data):
        actual = read_report(sock)
        if actual != expected:
            raise AssertionError(f"CTAPHID write {actual.hex()} != {expected.hex()}")


def send(sock, frame):
    if sock.type == socket.SOCK_STREAM:
        # A stream has no report boundaries. Force short reads.
        sock.sendall(frame[:3])
        time.sleep(0.001)
        sock.sendall(frame[3:17])
        time.sleep(0.001)
        sock.sendall(frame[17:])
    else:
        sock.sendall(frame)


def nonce(sock):
    frame = read_report(sock)
    value = frame[7:15]
    if frame != first(BROADCAST, INIT, 8, value):
        raise AssertionError("incorrect INIT header, nonce size or padding")
    return value


def init_body(value, cid=CID, version=2, capabilities=0x0D):
    return value + struct.pack(">IBBBBB", cid, version, 1, 2, 3, capabilities)


def initialize(sock, *, noise=False):
    value = nonce(sock)
    reply = init_body(value)
    if noise:
        # Another channel, then a different client's broadcast reply.
        send(sock, first(OTHER, INIT, 17, init_body(value, OTHER)))
        wrong = bytes([value[0] ^ 1]) + value[1:]
        for frame in frames(BROADCAST, INIT, init_body(wrong, OTHER) + bytes(77)):
            send(sock, frame)
        reply += bytes(range(96))  # extension crosses two packet boundaries
    for frame in frames(BROADCAST, INIT, reply):
        send(sock, frame)
    return value


def exchange(peer, script, tasks=(), *, kind=socket.SOCK_SEQPACKET, ms=2000,
             opened=True, presignal=False, small_buffer=False):
    """Run one native device lifetime and check every result and output byte."""
    host, client = socket.socketpair(type=kind)
    read_fd, write_fd = os.pipe()
    with host, client, os.fdopen(read_fd, "rb", buffering=0) as reader, \
            os.fdopen(write_fd, "wb", buffering=0) as writer:
        if small_buffer:
            client.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 1024)
        host.settimeout(4)
        command = bytearray(struct.pack(">IIII", client.fileno(), read_fd, ms, len(tasks)))
        expected = bytearray([opened])
        for request, cap, result in tasks:
            command.extend(struct.pack(">II", len(request), cap) + request)
            if isinstance(result, int):
                expected.extend(struct.pack(">i", result))
            else:
                expected.extend(struct.pack(">i", len(result)) + result)
        if presignal:
            writer.write(b"!")
        with subprocess.Popen([peer, "peer"], pass_fds=(client.fileno(), read_fd),
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              env={"PATH": ""}) as proc, ThreadPoolExecutor(max_workers=1) as pool:
            client.close()
            future = pool.submit(proc.communicate, input=command, timeout=6)
            try:
                value = script(host, writer)
                output, _ = future.result()
            finally:
                if proc.poll() is None:
                    proc.kill()
            if proc.returncode or output != expected:
                raise AssertionError(f"native status {proc.returncode}, expected {len(expected)} bytes, "
                                     f"got {len(output)} starting {output[:32].hex()}")
        if presignal or script is cancel:
            os.set_blocking(read_fd, False)
            if reader.read(1) != b"!":
                raise AssertionError("cancellation consumed the caller's signal")
        return value


def pattern(n, seed):
    return bytes((i * 43 + seed) & 255 for i in range(n))


def valid(peer):
    lengths = [1, 2, 56, 57, 58, 115, 116, 117, 118, MAXIMUM - 1, MAXIMUM]
    tasks = [(b"\x04" + pattern(n - 1, 17), m, b"\0" + pattern(m - 1, 143))
             for n, m in zip(lengths, reversed(lengths))]
    tasks.extend([(b"\x06", MAXIMUM, b"\x31"), (b"\x04", 5, b"\0\xa1\x01\x80")])

    def success(sock, writer):
        value = initialize(sock, noise=True)
        for request, _, response in tasks:
            expect(sock, CBOR, request)
            for status in (1, 2):
                send(sock, first(CID, KEEPALIVE, 1, bytes([status])))
            send(sock, first(OTHER, ERROR, 1, b"\x06"))
            for index, frame in enumerate(frames(CID, CBOR, response)):
                if index == 1:
                    send(sock, first(OTHER, CBOR, 1, b"\x31"))
                send(sock, frame)
        return value

    value = exchange(peer, success, tasks)
    tasks = [(b"\x02" + pattern(72, 10), 200, b"\0" + pattern(188, 21))]
    if exchange(peer, success, tasks, kind=socket.SOCK_STREAM) == value:
        raise AssertionError("two INITs used the same nonce")
    exchange(peer, success, tasks, kind=socket.SOCK_DGRAM)


def invalid_init(peer):
    for case in (
        lambda v: first(BROADCAST, INIT, 17, init_body(v, 0)),
        lambda v: first(BROADCAST, INIT, 17, init_body(v, BROADCAST)),
        lambda v: first(BROADCAST, INIT, 17, init_body(v, version=1)),
        lambda v: first(BROADCAST, INIT, 17, init_body(v, capabilities=9)),
        lambda v: first(BROADCAST, INIT, 16, init_body(v)),
        lambda v: first(BROADCAST, INIT, MAXIMUM + 1, init_body(v)),
        lambda v: first(BROADCAST, CBOR, 17, init_body(v)),
        lambda v: first(BROADCAST, ERROR, 1, b"\x01"),
        lambda v: first(BROADCAST, INIT, 17, init_body(v))[:-1],
        lambda v: b"\0" + first(BROADCAST, INIT, 17, init_body(v)),
    ):
        def malformed(sock, writer):
            send(sock, case(nonce(sock)))

        exchange(peer, malformed, opened=False)

    def mismatch(sock, writer):
        v = nonce(sock)
        send(sock, first(BROADCAST, INIT, 17, init_body(bytes(x ^ 1 for x in v))))
        send(sock, first(OTHER, INIT, 17, init_body(v)))

    exchange(peer, mismatch, ms=100, opened=False)


def invalid_cbor(peer):
    # Even if the caller retries, a failed exchange cannot be reused.
    tasks = [(b"\x04", 150, -1), (b"\x04", 150, -1)]
    start, cont, last = list(frames(CID, CBOR, bytes(range(120))))
    for sequence in (
        [first(CID, CBOR, 0)], [first(CID, CBOR, 151)], [first(CID, CBOR, 65535)],
        [first(CID, INIT, 17)], [first(CID, ERROR, 1, b"\x06")],
        [first(CID, KEEPALIVE, 1, b"\0")], [first(CID, KEEPALIVE, 1, b"\x03")],
        [first(CID, KEEPALIVE, 2, b"\x02\x01")],
        [start[:-1]], [b"\x01" + start], [start + b"\0"],
        [cont], [start, last], [start, cont, cont], [start, start],
        [start, first(CID, KEEPALIVE, 1, b"\x01")], [start, cont[:-1]],
    ):
        def malformed(sock, writer):
            initialize(sock)
            expect(sock, CBOR, b"\x04")
            for frame in sequence:
                send(sock, frame)

        exchange(peer, malformed, tasks)

    def oversized(sock, writer):
        initialize(sock)
        expect(sock, CBOR, b"\x04")
        send(sock, first(CID, CBOR, MAXIMUM + 1))

    exchange(peer, oversized, [(b"\x04", MAXIMUM, -1)])


def cancel(sock, writer):
    initialize(sock)
    expect(sock, CBOR, b"\x04")
    # Keep the inbound queue empty. Closing a Unix packet socket with
    # unread data can reset the peer before it sees the outgoing CANCEL.
    writer.write(b"!")
    expect(sock, CANCEL, b"")
    # Race an answer to the old request against channel retirement.
    try:
        send(sock, first(CID, CBOR, 1, b"\0"))
    except (BrokenPipeError, ConnectionResetError):
        pass


def termination(peer):
    def before_request(sock, writer):
        initialize(sock)
        if sock.recv(66):
            raise AssertionError("an already-cancelled call emitted a request")

    def hangup(sock, writer):
        initialize(sock)
        expect(sock, CBOR, b"\x04")
        writer.close()
        expect(sock, CANCEL, b"")

    def blocked(sock, writer):
        initialize(sock)
        if read_report(sock) != first(CID, CBOR, MAXIMUM, bytes(MAXIMUM)):
            raise AssertionError("wrong first packet under backpressure")
        # Leave the rest unread. A nonblocking sender must still cancel.
        writer.write(b"!")

    def deadline(sock, writer):
        initialize(sock)
        expect(sock, CBOR, b"\x04")
        start = time.monotonic()
        # A relative timeout restarted for each report never expires here.
        while not select.select([sock], [], [], 0.01)[0]:
            if time.monotonic() - start > 2:
                raise AssertionError("keepalives or other channels extended the deadline")
            send(sock, first(CID, KEEPALIVE, 1, b"\x01"))
            send(sock, first(OTHER, CBOR, 1, b"\0"))
        expect(sock, CANCEL, b"")

    def incomplete(sock, writer):
        initialize(sock)
        expect(sock, CBOR, b"\x04")
        send(sock, first(CID, CBOR, 58, bytes(range(57))))
        expect(sock, CANCEL, b"")

    def disconnected(sock, writer):
        initialize(sock)
        expect(sock, CBOR, b"\x04")
        sock.shutdown(socket.SHUT_WR)

    attempts = [(b"\x04", 100, -3), (b"\x04", 100, -1)]
    exchange(peer, before_request, attempts, presignal=True)
    exchange(peer, cancel, attempts)
    exchange(peer, hangup, attempts)
    exchange(peer, blocked, [(bytes(MAXIMUM), 100, -3)], small_buffer=True)
    attempts[0] = (b"\x04", 100, -2)
    exchange(peer, deadline, attempts, ms=150)
    exchange(peer, incomplete, attempts, ms=100)
    exchange(peer, disconnected, [(b"\x04", 100, -1)], kind=socket.SOCK_STREAM)


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "build/stage2")
    with tempfile.TemporaryDirectory(prefix="fido-hid-") as directory:
        for pipeline in ("direct", "ir"):
            peer = Path(directory) / f"hid-{pipeline}"
            subprocess.run([compiler, "--native-pipeline", pipeline, "libs/fido/tests/hid.flex",
                            "-o", peer], cwd=ROOT, check=True,
                           env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")})
            subprocess.run([peer], env={"PATH": ""}, check=True, timeout=5)
            valid(peer)
            invalid_init(peer)
            invalid_cbor(peer)
            termination(peer)
            print(f"CTAPHID socketpair tests passed ({pipeline})")


if __name__ == "__main__":
    main()
