"""Forward-only fMP4 playback checks. Socket tests use loopback on request."""
import os
import select
import socket
import struct
import subprocess as sp
import sys
import time
from pathlib import Path


app = Path(sys.argv[1]) / "flexvideo"
frame_size = 64 * 48 * 3 // 2
frames = [bytes([32+4*i])*(64*48) + bytes([128])*(64*48//2) for i in range(8)]
unbounded = [app, "encode", "--width", "64", "--height", "48", "--fps", "30",
             "--input", "yuv420p", "--fragment", "1", "--async", "2"]
encode = [*unbounded, "--frames", str(len(frames))]
data = b"".join(frames)
fragmented = sp.check_output([*encode, "--output", "-"], input=data)
reference = sp.check_output([app, "live", "yuv"], input=fragmented)
assert len(reference) == len(data)


def receive(stream, count):
    end = time.monotonic() + 8
    buf = bytearray()
    while len(buf) < count:
        assert select.select([stream], [], [], max(0, end - time.monotonic()))[0], "no frame before EOF"
        chunk = os.read(stream.fileno(), count - len(buf))
        assert chunk, "early EOF"
        buf.extend(chunk)
    return bytes(buf)


def stop(p):
    if p.poll() is None:
        p.kill()
    p.wait(timeout=5)


def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return str(sock.getsockname()[1])


def listener(p, timeout):
    proc = sp.Popen([app, "live", "yuv", "--port", p, "--timeout", str(timeout)],
                    stdout=sp.PIPE, stderr=sp.PIPE)
    assert receive(proc.stderr, len(b"Listening")) == b"Listening", "listener startup"
    return proc


def roundtrip(network, known):
    if network:
        p = port()
        reader = listener(p, 5000)
        dest = ["--connect", "127.0.0.1", "--port", p, "--timeout", "5000"]
    else:
        reader = sp.Popen([app, "live", "yuv"], stdin=sp.PIPE, stdout=sp.PIPE)
        dest = ["--output", "-"]
    options = encode if known else unbounded
    writer = sp.Popen([*options, *dest], stdin=sp.PIPE, stdout=reader.stdin)
    if reader.stdin:
        reader.stdin.close()
    try:
        # Keep the input pipe open until each picture has arrived on its
        # own. A reader that waits for the entire recording would hang here.
        for i, frame in enumerate(frames):
            writer.stdin.write(frame)
            writer.stdin.flush()
            assert receive(reader.stdout, frame_size) == reference[i*frame_size:(i+1)*frame_size]
            # A fixed-length writer can close the socket immediately after
            # its final picture, even while the input pipe is still open.
            if not known or i + 1 < len(frames):
                assert reader.poll() is None
        writer.stdin.close()
        assert writer.wait(timeout=5) == 0
        assert reader.wait(timeout=5) == 0 and reader.stdout.read() == b""
    finally:
        stop(writer)
        stop(reader)


def malformed(movie):
    r = sp.run([app, "live", "yuv"], input=movie, stdout=sp.DEVNULL, stderr=sp.PIPE, timeout=5)
    assert r.returncode == 1, (r.returncode, r.stderr)


for known in (False, True):
    roundtrip(False, known)
# A clock with a large rational denominator crosses 32-bit tfdt in three
# frames. No full-movie index or fixed duration is needed on either end.
wide = sp.check_output([app, "encode", "--width", "64", "--height", "48", "--fps", "2000000000",
                        "--scale", "2000000000", "--input", "yuv420p", "--fragment", "1",
                        "--async", "2", "--output", "-"], input=data)
assert struct.unpack_from(">Q", wide, wide.rindex(b"tfdt") + 8)[0] == 14_000_000_000
assert sp.check_output([app, "live", "yuv"], input=wide) == reference
# A complete header with a truncated payload, an interrupted fragment, a
# missing whole fragment and a corrupt track timeline must all be rejected.
first = fragmented.index(b"moof") - 4
second = fragmented.index(b"moof", first + 8) - 4
last = fragmented.rindex(b"moof") - 4
for cut in (0, 7, first-1, first, first+3, second-1, second, last, len(fragmented)-1):
    malformed(fragmented[:cut])
malformed(fragmented[:first] + fragmented[second:])
malformed(fragmented + b"x")
for tag, offset, value in [(b"moov", -4, 0x7fffffff), (b"mdat", -4, 8), (b"tfdt", 12, 1),
                           (b"mfhd", 8, 3), (b"trun", 12, 0), (b"trun", 16, 0)]:
    at = fragmented.index(tag) + offset
    malformed(fragmented[:at] + struct.pack(">I", value) + fragmented[at+4:])
print("Native fMP4 emitted each picture before the next input frame and rejected damaged streams")

if "--network" in sys.argv:
    for known in (False, True):
        roundtrip(True, known)
    p = port()
    proc = listener(p, 300)
    try:
        with socket.create_connection(("127.0.0.1", int(p)), timeout=3) as sock:
            sock.sendall(fragmented[:7])
            assert proc.wait(timeout=3) == 1, "partial header must time out"
    finally:
        stop(proc)
    # Force a reset after the init segment. A closed peer must become a
    # failed export, including on the worker, without a SIGPIPE or a hang.
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        sock.listen(1)
        sock.settimeout(4)
        writer = sp.Popen([*encode, "--connect", "127.0.0.1", "--port", str(sock.getsockname()[1])],
                          stdin=sp.PIPE, stderr=sp.PIPE)
        try:
            peer, _ = sock.accept()
            with peer:
                peer.settimeout(3)
                assert peer.recv(8, socket.MSG_WAITALL)[4:] == b"ftyp"
                peer.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            writer.communicate(data, timeout=6)
            assert writer.returncode == 1, writer.returncode
        finally:
            stop(writer)
    print("Native TCP sender and receiver passed loopback, timeout and early reset tests")
