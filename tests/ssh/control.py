"""Foreground Flexscript master, independent clients and a loopback OpenSSH peer."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, ExitStack
import errno
import os
from pathlib import Path
import select
import socket
import stat
import struct
import subprocess
import sys
import tempfile
import time

from fixture import temporary_peer

ROOT = Path(__file__).resolve().parents[2]
NATIVE = {"PATH": ""}
DATA = bytes(range(256)) * 3073 + b"\x00last\xff"


def run(args, data=b"", out=b"", err=b"", code=0):
    p = subprocess.run(args, input=data, capture_output=True, timeout=30, env=NATIVE)
    if p.returncode != code or p.stdout != out or (err is not None and p.stderr != err):
        raise AssertionError((str(args)[:250], p.returncode, len(p.stdout), p.stdout[:80], p.stderr[:200]))


def finish(p):
    if p.poll() is None:
        p.terminate()
        try:
            p.wait(3)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait(3)


@contextmanager
def master(args, f):
    path = args[1]
    with subprocess.Popen(args + ["master", f.known, f.client, f.user], env=NATIVE,
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as p:
        try:
            for _ in range(500):
                if p.poll() is not None:
                    raise AssertionError((p.returncode, p.stderr.read()))
                if path.is_socket():
                    break
                time.sleep(.02)
            else:
                raise TimeoutError("control master startup")
            info = path.lstat()
            assert info.st_uid == os.geteuid() and stat.S_IMODE(info.st_mode) == 0o600
            run(args + ["check"])
            yield p
            assert p.wait(10) == 0, p.stderr.read()
            assert not p.stdout.read() and not p.stderr.read()
        finally:
            finish(p)


def local(path):
    peer = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
    peer.settimeout(8)
    peer.connect(str(path))
    return peer


def frame(kind, data=b""):
    return b"FS1" + struct.pack(">BI", kind, len(data)) + data


def request(args, command):
    fields = (args[2].encode(), args[4].encode(), command)
    return frame(1, struct.pack(">I", int(args[3])) + b"".join(
        struct.pack(">I", len(s)) + s for s in fields))


def rejects(args):
    for pos, value in ((2, "localhost"), (3, str(int(args[3]) % 65535 + 1)), (4, "other-user")):
        wrong = args.copy()
        wrong[pos] = value
        run(wrong + ["exec", "printf misdirected"], code=255)
        run(wrong + ["check"], code=1)
        run(wrong + ["stop"], code=1)
    run(args + ["exec", ""], code=255)
    run(args + ["exec", "x" * 32769], code=255)
    valid = request(args, b"printf bad")
    for packet in (b"\x00", b"BAD" + valid[3:], valid[:-1], valid + b"x",
                   request(args, b"printf bad\x00suffix"), frame(5), frame(4, DATA[:32769])):
        with local(args[1]) as peer:
            peer.sendall(packet)
            assert not peer.recv(64)
    run(args + ["check"])


def bounds(args):
    # Fill every request slot. The next client is rejected promptly. Idle
    # sockets expire even in the presence of SSH keepalive packets.
    with ExitStack() as stack:
        peers = [stack.enter_context(local(args[1])) for _ in range(33)]
        run(args + ["check"], code=1)
        assert not peers[0].recv(8)
        run(args + ["check"])
    run(args + ["exec", "printf available"], out=b"available")


def disconnect(args):
    with subprocess.Popen(args + ["exec", "printf ready; cat"], env=NATIVE,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as client:
        try:
            assert select.select([client.stdout], [], [], 10)[0]
            assert client.stdout.read(5) == b"ready"
            client.terminate()
            assert client.wait(5) == 255
        finally:
            finish(client)
    run(args + ["exec", "printf after"], out=b"after")


def parallel(args):
    # Each client sends a distinct payload while both its output streams
    # cross SSH receive-window and rekey boundaries. Any crossed channel,
    # interleaved byte or misrouted exit request fails an exact comparison.
    def exchange(i):
        prefix = 270000 + i * 111
        data = bytes([i]) * 300000 + DATA[-51200:]
        command = f"head -c {prefix} /dev/zero >&2; cat; exit {i}"
        run(args + ["exec", command], data, out=data, err=bytes(prefix), code=i)

    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(exchange, (11, 23, 47)))


def sessions(args, f):
    with master(args, f) as owner:
        bounds(args)
        disconnect(args)
        parallel(args)
        # A silent client cannot block other operations or keep the master
        # running after a stop. A blocked stdout cannot stall a second exec.
        with local(args[1]), local(args[1]) as slow:
            slow.sendall(request(args, b"head -c 1048576 /dev/zero"))
            assert slow.recv(32) == frame(129)
            run(args + ["exec", "printf ok; printf 'e\\000r' >&2; exit 42"],
                out=b"ok", err=b"e\x00r", code=42)
        rejects(args)
        run(args + ["exec", "cat; exit 37"], DATA, out=DATA, code=37)
        run(args + ["exec", "cat >&2"], DATA, err=DATA)
        for _ in range(3):
            run(args + ["exec", "printf done; exit 9"], DATA, out=b"done", code=9)
        with subprocess.Popen(args + ["exec", "printf ready; cat; exit 31"], env=NATIVE,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE) as held:
            try:
                assert select.select([held.stdout], [], [], 10)[0]
                assert held.stdout.read(5) == b"ready"
                run(args + ["exec", "printf second; exit 17"], out=b"second", code=17)
                assert held.poll() is None
                run(args + ["stop"])
                assert not args[1].exists() and owner.poll() is None
                run(args + ["check"], code=1)
                assert held.communicate(b"final\x00bytes", timeout=10) == (b"final\x00bytes", b"")
                assert held.returncode == 31
            finally:
                finish(held)
    log = (f.dir / "sshd.log").read_bytes()
    assert log.count(b"Accepted publickey for ") == 1, log
    run(args + ["exec", "printf no-fallback"], code=255)


def lifecycle(args, f):
    path = args[1]
    run(args + ["master", f.known, f.client, "other-user"], code=11, err=None)
    assert not path.exists()
    with master(args, f) as owner:
        owner.terminate()
    assert not path.exists()
    with master(args, f) as owner:
        run(args + ["listen"], code=1)
        run(args + ["check"])
        original = path.with_name("original")
        path.rename(original)
        path.write_bytes(b"replacement")
        owner.terminate()
    assert path.read_bytes() == b"replacement" and original.is_socket()
    run(args + ["listen"], code=1)
    assert path.read_bytes() == b"replacement"
    run([args[0], original, *args[2:], "listen"], code=1)
    assert original.is_socket()
    # A new owner-only socket at the same name must survive old-master
    # cleanup too. The retained descriptor prevents inode-number reuse.
    replacement = path.with_name("replacement")
    other = [args[0], replacement, *args[2:]]
    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as peer:
        with master(other, f) as owner:
            replacement.rename(path.with_name("previous"))
            peer.bind(str(replacement))
            replacement.chmod(0o600)
            inode = replacement.lstat().st_ino
            owner.terminate()
        assert replacement.is_socket() and replacement.lstat().st_ino == inode
    assert not list(path.parent.glob(".flex-ctl-*"))


def renamed_parent(args, f):
    private = f.dir / "initial"
    moved = f.dir / "moved"
    private.mkdir(mode=0o700)
    original = private / "master"
    with master([args[0], original, *args[2:]], f):
        private.rename(moved)
        private.mkdir(mode=0o700)
        original.write_bytes(b"keep")
        current = [args[0], moved / "master", *args[2:]]
        run(current + ["check"])
        run(current + ["stop"])
    assert original.read_bytes() == b"keep" and not list(moved.iterdir())


def ipv6(binary):
    try:
        with socket.socket(socket.AF_INET6) as sock:
            sock.bind(("::1", 0))
    except OSError as exc:
        if exc.errno not in (errno.EADDRNOTAVAIL, errno.EAFNOSUPPORT):
            raise
        print("Skipping unavailable IPv6 loopback", flush=True)
        return
    with temporary_peer(ipv6=True) as f, f.server():
        args = [binary, f.dir / "master", "[::1]", str(f.port), f.user]
        with master(args, f):
            args[2] = "::1"
            run(args + ["exec", "printf ipv6"], out=b"ipv6")
            run([*args[:2], "0:0:0:0:0:0:0:1", *args[3:], "check"], code=1)
            run(args + ["stop"])


def scripted_peer(args):
    # Independent records exercise the native client's response parser.
    # A failed greeting must leave the entire input untouched.
    path = args[1]
    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as server:
        server.settimeout(8)
        server.bind(str(path))
        path.chmod(0o600)
        server.listen(1)
        ack = frame(129)
        status = frame(8, struct.pack(">I", 73))
        for reply, out, err, code in (
                ([frame(130)], b"", b"", 255),
                ([ack, frame(6, b"x")], b"x", b"", 255),
                ([ack, frame(8, b"\x00")], b"", b"", 255),
                ([ack, frame(6, DATA[:32768]) + b"bad"], b"", b"", 255),
                ([ack, frame(6, b"a\x00"), frame(7, b"\xff"), frame(6, b"b"), status],
                 b"a\x00b", b"\xff", 73)):
            with tempfile.TemporaryFile() as inp:
                inp.write(DATA)
                inp.seek(0)
                with subprocess.Popen(args + ["exec", "cmd"], env=NATIVE, stdin=inp,
                                      stdout=subprocess.PIPE, stderr=subprocess.PIPE) as client:
                    try:
                        with server.accept()[0] as peer:
                            peer.settimeout(8)
                            assert peer.recv(33303) == request(args, b"cmd")
                            assert os.lseek(inp.fileno(), 0, os.SEEK_CUR) == 0
                            for packet in reply:
                                peer.sendall(packet)
                        assert client.communicate(timeout=8) == (out, err)
                        assert client.returncode == code
                        if reply[0] != ack:
                            assert os.lseek(inp.fileno(), 0, os.SEEK_CUR) == 0
                    finally:
                        finish(client)
    path.unlink()


def filesystem(args):
    path = args[1]
    folder = path.parent
    run(args + ["listen"])
    assert not path.exists()
    # Even a umask that masks owner bits cannot publish a broken socket.
    masked = subprocess.run(args + ["listen"], env=NATIVE, stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=5, umask=0o777)
    assert masked.returncode == 1 and not list(folder.iterdir())
    max_name = folder / ("x" * (106 - len(os.fsencode(folder))))
    run([args[0], max_name, *args[2:], "listen"])
    run([args[0], str(max_name) + "x", *args[2:], "listen"], code=1)
    folder.chmod(0o750)
    run(args + ["listen"], code=1)
    folder.chmod(0o700)
    alias = folder.with_name("alias")
    alias.symlink_to(folder)
    run([args[0], alias / path.name, *args[2:], "listen"], code=1)
    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as peer:
        peer.bind(str(path))
        peer.listen(4)
        path.chmod(0o666)
        run(args + ["check"], code=1)
        assert not select.select([peer], [], [], 0)[0]
        path.chmod(0o600)
        link = folder / "link"
        link.symlink_to(path)
        run([args[0], link, *args[2:], "check"], code=1)
        run([args[0], link, *args[2:], "listen"], code=1)
        assert link.is_symlink() and not select.select([peer], [], [], 0)[0]
    path.unlink()


def main():
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    with tempfile.TemporaryDirectory() as work:
        binary = Path(work) / "control"
        for pipeline in ("ir", "direct"):
            subprocess.run([sys.argv[1], "--native-pipeline", pipeline,
                            ROOT / "tests/ssh/control.flex", "-o", binary], check=True,
                           env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")})
            with temporary_peer() as f:
                private = f.dir / "private"
                private.mkdir(mode=0o700)
                args = [binary, private / "master", f.address, str(f.port), f.user]
                filesystem(args)
                scripted_peer(args)
                with f.server(limit="128K"):
                    sessions(args, f)
                    lifecycle(args, f)
                    renamed_parent(args, f)
            ipv6(binary)
            print(f"Native connection sharing with OpenSSH passed ({pipeline})", flush=True)


if __name__ == "__main__":
    main()
