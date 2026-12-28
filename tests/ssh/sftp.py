"""Check native SFTP file handling against scripted wire bytes in a private directory."""
import fcntl
import os
from pathlib import Path
import re
import select
import struct
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[2]
BRIDGE = r'''
import "ssh/sftp-tree.flex";
fn ssh_channel_subsystem(s,name) {return sw_eq(name,4,"sftp");}
fn ssh_channel_current(s) {return 1;}
fn ssh_channel_select(s,id) {return id==1;}
fn ssh_channel_close(s) {return 1;}
fn ssh_channel_write(s,p,n) {return sf_write_all(1,p,n);}
fn ssh_channel_read(s,p,n,stream) {
    store64(stream,0);
    if n>1007 {n=1007;}
    return syscall(0,0,p,n,0,0,0);
}
fn main(argc,argv) {
    if argc!=3 && argc!=6 {return 10;}
    let f=ssh_sftp_open(1);if !f {return 11;}
    let op=load8(load64(argv+8));let local=load64(argv+16);
    let ok=0;
    if op==103 {ok=ssh_sftp_get(f,"remote",local);}
    if op==108 {ok=ssh_sftp_get_limit(f,"remote",local,3);}
    if op==122 {ok=ssh_sftp_get_limit(f,"remote",local,0);}
    if op==112 {ok=ssh_sftp_put(f,local,"remote");}
    if op==114 {ok=ssh_sftp_put_replace(f,local,"remote");}
    if argc==6 {
        let recursive=load8(load64(argv+24))-48;
        let resume=load8(load64(argv+32))-48;
        let p=load64(argv+40);let depth=load8(p)-48;
        if load8(p+1) {depth=depth*10+load8(p+1)-48;}
        if op==100 {ok=ssh_sftp_download(f,"remote",local,recursive,resume,depth);}
        if op==117 {ok=ssh_sftp_upload(f,local,"remote",recursive,resume,depth);}
    }
    let status=ssh_sftp_status(f);
    let closed=ssh_sftp_close(f);
    if ok {if !closed || status {return 12;}return 0;}
    if status== -2 && !closed {return 2;}
    if status== -1 && closed {return 1;}
    if status>0 && closed {return 3;}
    return 13;
}
'''


def word(n):
    return struct.pack(">I", n)


def quad(n):
    return struct.pack(">Q", n)


def field(p):
    return word(len(p)) + p


def packet(kind, seq, body=b""):
    return field(bytes([kind]) + word(seq) + body)


def status(seq, code):
    return packet(101, seq, word(code) + field(b"fixture") + field(b"en"))


HANDLE = field(bytes(range(256)))
HELLO = (packet(1, 3), packet(2, 3, field(b"example") + field(b"1")))
GET = (packet(3, 1, field(b"remote") + word(1) + word(0)), packet(102, 1, HANDLE))


def run(exe, directory, op, name, steps, result=0, options=()):
    sent, received = zip(HELLO, *steps)
    child = subprocess.run([exe, op, name, *map(str, options)], input=b"".join(received), capture_output=True,
                           cwd=directory, env={"PATH": ""}, timeout=8)
    if child.returncode != result or child.stdout != b"".join(sent):
        raise AssertionError((op, name, child.returncode, result, len(child.stdout), child.stderr))
    if list(directory.rglob(".flex-sftp-*")):
        raise AssertionError("left a staging file")


def download(data):
    steps = [GET, (packet(8, 2, HANDLE), packet(105, 2, word(5) + quad(len(data)) + word(0o100777)))]
    for at in range(0, len(data), 32768):
        n = len(steps) + 1
        chunk = data[at:at + 32768]
        steps.append((packet(5, n, HANDLE + quad(at) + word(len(chunk))), packet(103, n, field(chunk))))
    n = len(steps) + 1
    steps.extend([(packet(5, n, HANDLE + quad(len(data)) + word(1)), status(n, 1)),
                  (packet(4, n + 1, HANDLE), status(n + 1, 0))])
    return steps


def upload(data, replace=False):
    flags = 26 if replace else 42
    steps = [(packet(3, 1, field(b"remote") + word(flags) + word(4) + word(0o600)), packet(102, 1, HANDLE))]
    for at in range(0, len(data), 32768):
        n = len(steps) + 1
        steps.append((packet(6, n, HANDLE + quad(at) + field(data[at:at + 32768])), status(n, 0)))
    n = len(steps) + 1
    steps.append((packet(4, n, HANDLE), status(n, 0)))
    return steps


def publication_race(exe, directory):
    # Hold the last CLOSE acknowledgement until a competing file exists.
    # This exercises the final no-replace rename after the preflight check.
    sent, received = zip(HELLO, *download(b"temporary"))
    expected = b"".join(sent)
    with subprocess.Popen([exe, "get", "winner"], cwd=directory, env={"PATH": ""},
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        try:
            child.stdin.write(b"".join(received[:-1]))
            child.stdin.flush()
            deadline = time.monotonic() + 5
            actual = bytearray()
            while len(actual) < len(expected):
                if not select.select([child.stdout], [], [], max(0, deadline - time.monotonic()))[0]:
                    raise TimeoutError("waiting for SFTP CLOSE")
                part = os.read(child.stdout.fileno(), 4096)
                if not part:
                    raise AssertionError("unexpected client EOF")
                actual.extend(part)
            winner = directory / "winner"
            if actual != expected or winner.exists():
                raise AssertionError("published before CLOSE acknowledgement")
            winner.write_bytes(b"keep")
            extra, _ = child.communicate(received[-1], timeout=5)
            if extra or child.returncode != 1 or winner.read_bytes() != b"keep" or list(directory.glob(".flex-sftp-*")):
                raise AssertionError("overwrote a competing file or leaked a stage")
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()


def exercise(exe, directory):
    (directory / "sub").mkdir()
    for size in (0, 1, 32767, 32768, 32769, 65536, 196615):
        data = bytes((i * 37 + i // 257) & 255 for i in range(size))
        name = f"sub/fixture-{size}"
        run(exe, directory, "get", name, download(data))
        dest = directory / name
        if dest.read_bytes() != data or dest.stat().st_mode & 0o077:
            raise AssertionError("download byte mismatch or unsafe permissions")
        run(exe, directory, "put", name, upload(data))
    run(exe, directory, "replace", name, upload(data, replace=True))
    run(exe, directory, "put", name, [(upload(data)[0][0], status(1, 4))], 3)
    failed = upload(data)[:2]
    failed[1] = (failed[1][0], status(2, 4))
    failed.append((packet(4, 3, HANDLE), status(3, 0)))
    run(exe, directory, "put", name, failed, 3)

    (directory / "link").symlink_to(name)
    (directory / "dangling").symlink_to("missing")
    os.mkfifo(directory / "fifo")
    for target in (name, "link", "dangling", "sub", "fifo"):
        run(exe, directory, "get", target, [], 1)
    for source in ("link", "dangling", "sub", "fifo", "missing"):
        run(exe, directory, "put", source, [], 1)
    if dest.read_bytes() != data or (directory / "missing").exists():
        raise AssertionError("modified an existing destination or followed a symlink")

    short = download(b"abc")
    run(exe, directory, "zero", "empty", download(b""))
    if (directory / "empty").read_bytes():
        raise AssertionError("nonempty zero-limit download")
    run(exe, directory, "limit", "exact", short)
    if (directory / "exact").read_bytes() != b"abc":
        raise AssertionError("exact limit")
    run(exe, directory, "limit", "bad", download(b"abcd")[:2] + [(packet(4, 3, HANDLE), status(3, 0))], 1)
    for attrs in (word(1) + quad(1 << 63), word(4) + word(0o040755), word(4) + word(0o010600)):
        run(exe, directory, "get", "bad", [GET, (packet(8, 2, HANDLE), packet(105, 2, attrs)),
                                            (packet(4, 3, HANDLE), status(3, 0))], 1)
    unsized = [GET, (packet(8, 2, HANDLE), packet(105, 2, word(0))), short[2]]
    run(exe, directory, "limit", "unsized", unsized + short[3:])
    if (directory / "unsized").read_bytes() != b"abc":
        raise AssertionError("missing size field")
    run(exe, directory, "limit", "bad", unsized + [(short[3][0], packet(103, 4, field(b"x"))), short[4]], 1)
    run(exe, directory, "get", "bad", short[:3] + [(short[3][0], status(4, 3)), short[4]], 3)
    run(exe, directory, "get", "bad", short[:-1] + [(short[4][0], status(5, 4))], 3)
    run(exe, directory, "get", "bad", short[:3] + [(short[3][0], b"")], 2)
    if (directory / "bad").exists():
        raise AssertionError("published a partial download")
    publication_race(exe, directory)


def attrs(seq, size, mode=0o100600):
    return packet(105, seq, word(5) + quad(size) + word(mode))


def tree_rejections(exe, directory):
    # The longname is for display only. Every filename, including the
    # last one in a batch, must be checked before creating anything.
    begin = [(packet(7, 1, field(b"remote")), attrs(1, 0, 0o040700)),
             (packet(11, 2, field(b"remote")), packet(102, 2, HANDLE))]
    close = (packet(4, 4, HANDLE), status(4, 0))
    for names, result in (([b"good", b"../escape"], 2), ([b"/absolute"], 2),
                          ([b"a\0b"], 2), ([b""], 2), ([b"bad\\name"], 1),
                          ([b"bad\nname"], 1), ([b"x" * 256], 1),
                          ([b".", b"..", b"."], 1), ([b"x", b"x"], 1)):
        body = word(len(names)) + b"".join(field(n) + field(b"../escape") + word(0) for n in names)
        steps = begin + [(packet(12, 3, HANDLE), packet(104, 3, body))]
        if result == 1:
            steps.append(close)
        run(exe, directory, "download", "tree", steps, result, (1, 0, 4))
        assert not (directory / "tree").exists() and not (directory / "escape").exists()
    # Cross packet boundaries with maximum-length names in reverse
    # order. A duplicate in the last packet and a 4097th distinct name
    # must both stop before creating the destination.
    for count, last in ((1500, 1500), (4096, 0)):
        names = [b"x" * 251 + f"{i:04d}".encode() for i in [*range(count, 0, -1), last]]
        steps = begin.copy()
        for start in range(0, len(names), 800):
            batch = names[start:start + 800]
            body = word(len(batch)) + b"".join(field(n) + field(b"") + word(0) for n in batch)
            seq = len(steps) + 1
            steps.append((packet(12, seq, HANDLE), packet(104, seq, body)))
        seq = len(steps) + 1
        steps.append((packet(4, seq, HANDLE), status(seq, 0)))
        run(exe, directory, "download", "tree", steps, 1, (1, 0, 4))
        assert not (directory / "tree").exists()
    for payload in (word(0), word(1) + quad(3), word(4) + word(0o100644),
                    word(5) + quad(1 << 63) + word(0o100644),
                    word(5) + quad((1 << 30) + 1) + word(0o100644)):
        steps = [(packet(7, 1, field(b"remote")), packet(105, 1, payload))]
        run(exe, directory, "download", "tree", steps, 1, (0, 0, 4))
        assert not (directory / "tree").exists()

    # Do not use a directory changed into a link while we were listing
    # it, or one reported as a successful MKDIR but actually a symlink.
    steps = begin + [(packet(12, 3, HANDLE), status(3, 1)), close,
                     (packet(7, 5, field(b"remote")), attrs(5, 0, 0o120777))]
    run(exe, directory, "download", "tree", steps, 1, (1, 0, 4))
    assert not (directory / "tree").exists()
    (directory / "empty-source").mkdir()
    steps = [(packet(7, 1, field(b"remote")), status(1, 2)),
             (packet(14, 2, field(b"remote") + word(4) + word(0o700)), status(2, 0)),
             (packet(7, 3, field(b"remote")), attrs(3, 0, 0o120777))]
    run(exe, directory, "upload", "empty-source", steps, 1, (1, 0, 4))


class Peer:
    """Hold back all replies until a complete request window arrives."""

    def __init__(self, exe, directory, op, name, resume, depth):
        self.depth, self.seq = depth, 0
        self.proc = subprocess.Popen([exe, op, name, "0", str(resume), str(depth)],
                                     cwd=directory, env={"PATH": ""}, bufsize=0,
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        os.set_blocking(self.proc.stdin.fileno(), False)
        os.set_blocking(self.proc.stdout.fileno(), False)

    def __enter__(self):
        return self

    def __exit__(self, *unused):
        if self.proc.poll() is None:
            self.proc.kill()
        self.proc.wait()
        self.proc.stdin.close()
        self.proc.stdout.close()

    def send(self, data):
        fd, deadline = self.proc.stdin.fileno(), time.monotonic() + 5
        data = memoryview(data)
        while data:
            if not select.select([], [fd], [], max(0, deadline - time.monotonic()))[1]:
                raise TimeoutError(("sending SFTP reply", self.seq))
            data = data[os.write(fd, data):]

    def read(self, n):
        fd, deadline = self.proc.stdout.fileno(), time.monotonic() + 5
        data = bytearray()
        while len(data) < n:
            if not select.select([fd], [], [], max(0, deadline - time.monotonic()))[0]:
                raise TimeoutError(("waiting for SFTP request", self.seq))
            chunk = os.read(fd, n - len(data))
            if not chunk:
                raise EOFError(("unexpected client EOF", self.seq, self.proc.poll()))
            data.extend(chunk)
        return bytes(data)

    def start(self):
        assert self.read(len(HELLO[0])) == HELLO[0]
        self.send(HELLO[1])

    def request(self, kind, expected=None):
        self.seq += 1
        length, = struct.unpack(">I", self.read(4))
        assert 5 <= length <= 262144
        raw = self.read(length)
        assert raw[:5] == bytes([kind]) + word(self.seq), (self.seq, raw[:20], kind)
        if expected is not None:
            assert raw[5:] == expected, (self.seq, len(raw), len(expected))
        return raw[5:]

    def finish(self, result):
        assert self.proc.wait(5) == result
        assert self.proc.stdout.read() == b""

    def stat(self, size, kind=7, name=b"remote"):
        self.request(kind, HANDLE if kind == 8 else field(name))
        self.send(attrs(self.seq, size) if size is not None else status(self.seq, 2))

    def open(self, flags):
        body = self.request(3)
        name = b"remote"
        metadata = word(0)
        if flags == 42:
            name = body[4:47]
            assert re.fullmatch(rb"\.flex-sftp-[0-9a-f]{32}", name)
            metadata = word(4) + word(0o600)
        assert body == field(name) + word(flags) + metadata
        self.send(packet(102, self.seq, HANDLE))
        return name

    def window(self, data, at, end, writing=False, split=False):
        pending = []

        def expect(start, n):
            tail = field(data[start:start + n]) if writing else word(n)
            self.request(6 if writing else 5, HANDLE + quad(start) + tail)
            pending.append((self.seq, start, n))

        while at < end and len(pending) < self.depth:
            size = min(end - at, 32768)
            expect(at, size)
            at += size
        # A client sending more than its configured window would have
        # produced another request without receiving a single reply.
        if pending:
            assert not select.select([self.proc.stdout], [], [], .01)[0]
        while pending:
            seq, start, n = pending.pop()  # last request answered first
            if split and n > 1:
                take = n // 2
                self.send(packet(103, seq, field(data[start:start + take])))
                expect(start + take, n - take)
                split = False
            else:
                reply = status(seq, 0) if writing else packet(103, seq, field(data[start:start + n]))
                self.send(reply)
                if at < end:
                    size = min(end - at, 32768)
                    expect(at, size)
                    at += size

    def eof(self, size):
        self.request(5, HANDLE + quad(size) + word(1))
        self.send(status(self.seq, 1))


def pipeline_transfers(exe, directory):
    data = bytes((i * 19 + i // 257 + i // 32768) & 255 for i in range(32768 * 21 + 101))
    path = directory / "pipelined"
    for prefix in (None, 65543):
        if prefix is not None:
            path.write_bytes(data[:prefix])
        with Peer(exe, directory, "download", path, int(prefix is not None), 4) as peer:
            peer.start()
            peer.stat(len(data))
            peer.open(1)
            peer.stat(len(data), 8)
            peer.window(data, 0, prefix or 0)
            peer.window(data, prefix or 0, len(data), split=True)
            peer.eof(len(data))
            peer.stat(len(data))
            peer.request(4, HANDLE)
            if prefix is None:
                assert not path.exists()
            else:
                assert path.read_bytes() == data[:prefix]
            peer.send(status(peer.seq, 0))
            peer.finish(0)
        assert path.read_bytes() == data

        with Peer(exe, directory, "upload", path, int(prefix is not None), 16) as peer:
            peer.start()
            peer.stat(prefix)
            name = peer.open(7 if prefix is not None else 42)
            if prefix is not None:
                peer.stat(prefix, 8)
                peer.window(data, 0, prefix, split=True)
                peer.eof(prefix)
                peer.stat(prefix)
                peer.stat(prefix, 8)
            peer.window(data, prefix or 0, len(data), writing=True)
            peer.stat(len(data), 8)
            peer.request(4, HANDLE)
            peer.send(status(peer.seq, 0))
            peer.stat(len(data), name=name)
            if prefix is None:
                peer.request(18, field(name) + field(b"remote"))
                peer.send(status(peer.seq, 0))
            peer.finish(0)
        assert not list(directory.glob(".flex-sftp-*"))


def pipeline_failures(exe, directory):
    data = b"keep-prefix" + b"x" * 32769
    path = directory / "pipelined"
    prefix = b"keep-prefix"
    # A competing symlink wins even after every DATA packet arrived.
    # Publishing the transfer may neither follow nor displace it.
    winner = directory / "new-link"
    victim = directory / "link-target"
    victim.write_bytes(b"untouched")
    with Peer(exe, directory, "download", winner, 0, 2) as peer:
        peer.start()
        peer.stat(len(data))
        peer.open(1)
        peer.stat(len(data), 8)
        peer.window(data, 0, len(data))
        peer.eof(len(data))
        peer.stat(len(data))
        peer.request(4, HANDLE)
        assert not winner.exists()
        winner.symlink_to(victim)
        peer.send(status(peer.seq, 0))
        peer.finish(1)
    assert winner.is_symlink() and victim.read_bytes() == b"untouched"

    # A busy local prefix fails promptly, before opening the source.
    path.write_bytes(prefix)
    with path.open("rb+") as busy:
        fcntl.flock(busy, fcntl.LOCK_EX | fcntl.LOCK_NB)
        run(exe, directory, "download", path, [(packet(7, 1, field(b"remote")), attrs(1, len(data)))],
            1, (0, 1, 2))
    assert path.read_bytes() == prefix

    for case in ("mismatch", "malformed", "bad-close", "replacement", "mutation", "swapped-source"):
        path.write_bytes(prefix)
        with Peer(exe, directory, "download", path, 1, 2) as peer:
            peer.start()
            peer.stat(len(data))
            peer.open(1)
            peer.stat(len(data), 8)
            peer.request(5, HANDLE + quad(0) + word(len(prefix)))
            peer.send(packet(103, peer.seq, field(b"keep-prefi!" if case == "mismatch" else prefix)))
            if case == "malformed":
                peer.request(5, HANDLE + quad(len(prefix)) + word(32768))
                peer.request(5, HANDLE + quad(len(data) - 1) + word(1))
                peer.send(packet(103, peer.seq, field(b"y")) * 2)
                peer.finish(2)
            else:
                if case != "mismatch":
                    peer.window(data, len(prefix), len(data))
                    peer.eof(len(data))
                    if case == "swapped-source":
                        peer.request(7, field(b"remote"))
                        peer.send(attrs(peer.seq, len(data), 0o120777))
                    else:
                        peer.stat(len(data))
                peer.request(4, HANDLE)
                assert path.read_bytes() == prefix
                if case == "replacement":
                    path.rename(directory / "old-prefix")
                    path.write_bytes(b"other-owner")
                if case == "mutation":
                    path.write_bytes(b"other-bytes")
                peer.send(status(peer.seq, 4 if case == "bad-close" else 0))
                peer.finish(3 if case == "bad-close" else 1)
        if case == "replacement":
            assert (directory / "old-prefix").read_bytes() == prefix
            assert path.read_bytes() == b"other-owner"
        elif case == "mutation":
            assert path.read_bytes() == b"other-bytes"
        else:
            assert path.read_bytes() == prefix
        assert not list(directory.glob(".flex-sftp-*"))

    # A mismatch or a changed remote path must not issue even one WRITE.
    path.write_bytes(data)
    for case in ("mismatch", "changed-size", "symlink"):
        with Peer(exe, directory, "upload", path, 1, 2) as peer:
            peer.start()
            peer.stat(len(prefix))
            peer.open(7)
            peer.stat(len(prefix), 8)
            peer.request(5, HANDLE + quad(0) + word(len(prefix)))
            peer.send(packet(103, peer.seq, field(b"keep-prefi!" if case == "mismatch" else prefix)))
            if case != "mismatch":
                peer.eof(len(prefix))
                peer.request(7, field(b"remote"))
                if case == "changed-size":
                    peer.send(attrs(peer.seq, len(prefix) + 1))
                else:
                    peer.send(attrs(peer.seq, len(prefix), 0o120777))
            peer.request(4, HANDLE)
            peer.send(status(peer.seq, 0))
            peer.finish(1)

    # A failed WRITE, CLOSE or no-replace RENAME can clean up only the
    # private sibling created by this invocation, never the final name.
    for case in ("write", "close", "rename", "source-changed", "swapped-stage",
                 "write-swapped", "close-resized", "rename-swapped",
                 "changed-owner", "changed-mtime", "unknown-stage", "malformed-stage"):
        path.write_bytes(data)
        with Peer(exe, directory, "upload", path, 0, 2) as peer:
            peer.start()
            peer.stat(None)
            name = peer.open(42)
            staged = len(data)
            if case in ("write", "write-swapped", "unknown-stage", "malformed-stage"):
                peer.request(6, HANDLE + quad(0) + field(data[:32768]))
                peer.request(6, HANDLE + quad(32768) + field(data[32768:]))
                peer.send(status(peer.seq, 3) + status(peer.seq - 1, 0))
                staged = 32768
            else:
                peer.window(data, 0, len(data), writing=True)
                if case == "source-changed":
                    path.write_bytes(data + b"more")
            peer.request(8, HANDLE)
            metadata = word(15) + quad(staged) + word(42) + word(43) + word(0o100600) + word(44) + word(45)
            if case == "malformed-stage":
                peer.send(packet(105, peer.seq, metadata[:-1]))
                peer.finish(2)
                continue
            peer.send(status(peer.seq, 4) if case == "unknown-stage" else packet(105, peer.seq, metadata))
            peer.request(4, HANDLE)
            peer.send(status(peer.seq, 4 if case in ("close", "close-resized") else 0))
            if case == "unknown-stage":
                peer.finish(3)
                continue
            if case in ("rename", "rename-swapped"):
                peer.stat(staged, name=name)
                peer.request(18, field(name) + field(b"remote"))
                peer.send(status(peer.seq, 4))
            if case in ("swapped-stage", "write-swapped", "rename-swapped"):
                peer.request(7, field(name))
                peer.send(attrs(peer.seq, staged, 0o120777))
                peer.finish(1 if case == "swapped-stage" else 3)
                continue
            if case == "close-resized":
                peer.stat(staged + 1, name=name)
                peer.finish(3)
                continue
            if case in ("changed-owner", "changed-mtime"):
                peer.request(7, field(name))
                changed = bytearray(metadata)
                changed[15 if case == "changed-owner" else -1] ^= 1
                peer.send(packet(105, peer.seq, changed))
                peer.finish(1)
                continue
            peer.stat(staged, name=name)
            peer.request(13, field(name))
            peer.send(status(peer.seq, 0))
            peer.finish(1 if case == "source-changed" else 3)


def main():
    if not __debug__:
        raise RuntimeError('Run with assertions enabled')
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flex-sftp-") as name:
        tmp = Path(name)
        source = tmp / "client.flex"
        source.write_text(BRIDGE)
        for pipeline in ("ir", "direct"):
            exe = tmp / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline, source, "-o", exe],
                           env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            directory = tmp / f"files-{pipeline}"
            directory.mkdir()
            exercise(exe, directory)
            tree_rejections(exe, directory)
            pipeline_transfers(exe, directory)
            pipeline_failures(exe, directory)
            print(f"Passed SFTP wire, pipeline, tree rejection and publication tests ({pipeline})", flush=True)
            if os.environ.get("INTEROP") == "1":
                from sftp_openssh import check_openssh
                check_openssh(compiler, pipeline, tmp)


if __name__ == "__main__":
    main()
