"""Check native SFTP file handling against scripted wire bytes in a private directory."""
import os
from pathlib import Path
import select
import struct
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[2]
BRIDGE = r'''
import "ssh/sftp-files.flex";
fn ssh_channel_subsystem(s,name) {return sw_eq(name,4,"sftp");}
fn ssh_channel_close(s) {return 1;}
fn ssh_channel_write(s,p,n) {return sf_write_all(1,p,n);}
fn ssh_channel_read(s,p,n,stream) {
    store64(stream,0);
    if n>1007 {n=1007;}
    return syscall(0,0,p,n,0,0,0);
}
fn main(argc,argv) {
    if argc!=3 {return 10;}
    let f=ssh_sftp_open(1);if !f {return 11;}
    let op=load8(load64(argv+8));let local=load64(argv+16);
    let ok=0;
    if op==103 {ok=ssh_sftp_get(f,"remote",local);}
    if op==108 {ok=ssh_sftp_get_limit(f,"remote",local,3);}
    if op==122 {ok=ssh_sftp_get_limit(f,"remote",local,0);}
    if op==112 {ok=ssh_sftp_put(f,local,"remote");}
    if op==114 {ok=ssh_sftp_put_replace(f,local,"remote");}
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


def run(exe, directory, op, name, steps, result=0):
    sent, received = zip(HELLO, *steps)
    child = subprocess.run([exe, op, name], input=b"".join(received), capture_output=True,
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


def main():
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
            print(f"Passed isolated SFTP file transfers and publication race ({pipeline})")


if __name__ == "__main__":
    main()
