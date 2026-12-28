"""Flexscript masters, independent clients and a loopback OpenSSH peer."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, ExitStack
import errno
import fcntl
import os
from pathlib import Path
import pty
import select
import signal
import socket
import stat
import struct
import subprocess
import sys
import tempfile
import termios
import time

import tunnels
from fixture import temporary_peer
from interop import line, window

ROOT = Path(__file__).resolve().parents[2]
NATIVE = {"PATH": ""}
DATA = bytes(range(256)) * 3073 + b"\x00last\xff"


def run(args, data=b"", out=b"", err=b"", code=0, **kwargs):
    p = subprocess.run(args, input=data, capture_output=True, timeout=30, env=NATIVE, **kwargs)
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


def request(args, command, kind=1):
    fields = (args[2].encode(), args[4].encode(), command)
    return frame(kind, struct.pack(">I", int(args[3])) + b"".join(
        struct.pack(">I", len(s)) + s for s in fields))


def rejects(args):
    for pos, value in ((2, "localhost"), (3, str(int(args[3]) % 65535 + 1)), (4, "other-user")):
        wrong = args.copy()
        wrong[pos] = value
        run(wrong + ["exec", "printf misdirected"], code=255)
        run(wrong + ["pty", "printf misdirected"], code=255)
        run(wrong + ["shell"], code=255)
        run(wrong + ["download", "a", "b", "0", "0", "1"], code=255)
        run(wrong + ["forward", "1"], code=255)
        run(wrong + ["check"], code=1)
        run(wrong + ["stop"], code=1)
    run(args + ["exec", ""], code=255)
    run(args + ["exec", "x" * 32769], code=255)
    valid = request(args, b"printf bad")
    for packet in (b"\x00", b"BAD" + valid[3:], valid[:-1], valid + b"x",
                   request(args, b"printf bad\x00suffix"), frame(5), frame(4, DATA[:32769]),
                   request(args, b"hidden", 9), request(args, b"hidden", 11),
                   request(args, b"hidden", 13), request(args, b"no geometry", 10),
                   frame(14, bytes(16)), frame(15), frame(12, bytes(8))):
        with local(args[1]) as peer:
            peer.sendall(packet)
            assert not peer.recv(64)
    with local(args[1]) as peer:
        peer.sendall(request(args, b"", 13))
        assert peer.recv(32) == frame(141)
        peer.sendall(request(args, b"", 3))
        assert not peer.recv(64)
    with local(args[1]) as peer:
        peer.sendall(request(args, b"cat"))
        assert peer.recv(32) == frame(129)
        peer.sendall(frame(12, struct.pack(">II", 40, 20)))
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


def transfers(args, f):
    # The client runs in a private working directory unknown to the
    # master. Relative paths must be opened only by the originating client.
    cwd = f.dir / "client cwd"
    source, remote, back = cwd / "source", f.dir / "remote tree", cwd / "copy"
    leaf = Path("nested dir/文件")
    (source / "empty").mkdir(parents=True)
    (source / leaf).parent.mkdir()
    (source / leaf).write_bytes(DATA)
    (source / "zero").touch()
    upload = args + ["upload", "source", remote, "1"]
    download = args + ["download", "copy", remote, "1"]
    run(upload + ["0", "16"], cwd=cwd)
    assert (remote / leaf).read_bytes() == DATA
    with ThreadPoolExecutor(max_workers=3) as pool:
        jobs = [pool.submit(run, download + ["0", "16"], cwd=cwd),
                pool.submit(run, args + ["exec", "cat; exit 17"], DATA[:192301],
                            out=DATA[:192301], code=17),
                pool.submit(run, args + ["download", "single", remote / leaf,
                                         "0", "0", "7"], cwd=cwd)]
        for job in jobs:
            job.result()
    assert (back / leaf).read_bytes() == (cwd / "single").read_bytes() == DATA
    assert (back / "empty").is_dir() and (back / "zero").read_bytes() == b""
    run(download + ["0", "16"], cwd=cwd, code=1)
    (remote / leaf).write_bytes(DATA[:65539])
    (back / leaf).write_bytes(DATA[:137103])
    inode = (back / leaf).stat().st_ino
    run(upload + ["1", "5"], cwd=cwd)
    run(download + ["1", "9"], cwd=cwd)
    assert (back / leaf).read_bytes() == (remote / leaf).read_bytes() == DATA
    assert (back / leaf).stat().st_ino == inode
    (back / leaf).write_bytes(b"mismatch")
    run(download + ["1", "8"], cwd=cwd, code=1)
    assert (back / leaf).read_bytes() == b"mismatch"
    (remote / leaf).write_bytes(b"wrong prefix")
    run(upload + ["1", "8"], cwd=cwd, code=1)
    assert (remote / leaf).read_bytes() == b"wrong prefix"
    assert not list(f.dir.rglob(".flex-sftp-*"))
    run(args + ["check"])


def interactive(args, f):
    # The forced program records exactly what OpenSSH received, without
    # starting a login shell or sourcing interactive user configuration.
    app = f.dir / "control-terminal.py"
    app.write_text("""import os, time
cmd = os.environ.get('SSH_ORIGINAL_COMMAND', 'shell')
if not os.isatty(0):
    print(cmd, input(), flush=True)
    raise SystemExit(43)
print(cmd, os.getenv('TERM'), *os.get_terminal_size(0), flush=True)
for _ in range(300):
    if os.get_terminal_size(0).columns == 103:
        print('resized', *os.get_terminal_size(0), flush=True)
        if cmd == 'redirected':
            raise SystemExit(17)
        print('reply', input(), flush=True)
        raise SystemExit(13)
    time.sleep(.02)
raise SystemExit(1)
""")
    with f.server(force=f"{sys.executable} -I {app}"), master(args, f):
        run(args + ["shell"], data=b"plain\n", out=b"shell plain\n", code=43)
        for cmd, interrupt in (([], False), (["requested"], False), ([], True)):
            tty, slave = pty.openpty()
            try:
                window(slave, 83, 25)
                saved = termios.tcgetattr(slave)
                flags = fcntl.fcntl(slave, fcntl.F_GETFL)
                with subprocess.Popen(args + ["pty", *cmd], env=NATIVE, stdin=slave,
                                      stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0) as p:
                    try:
                        expected = b"requested" if cmd else b"shell"
                        assert line(p.stdout).strip() == expected + b" xterm-256color 83 25"
                        assert not (termios.tcgetattr(slave)[3] & (termios.ICANON | termios.ECHO))
                        run(args + ["exec", "second"], data=b"abc\n",
                            out=b"second abc\n", code=43)
                        if interrupt:
                            p.terminate()
                            assert p.wait(8) == 255
                        else:
                            window(slave, 103, 37)
                            if cmd:  # shell case has no controlling tty or explicit notification
                                p.send_signal(signal.SIGWINCH)
                            assert line(p.stdout).strip() == b"resized 103 37"
                            os.write(tty, b"hello\r")
                            out, err = p.communicate(timeout=10)
                            assert p.returncode == 13 and b"reply hello" in out and not err
                        assert termios.tcgetattr(slave) == saved
                        assert fcntl.fcntl(slave, fcntl.F_GETFL) == flags
                    finally:
                        finish(p)
            finally:
                os.close(slave)
                os.close(tty)
        # A forced PTY with redirected stdin gets its size from stdout.
        # Keep the pipe open because OpenSSH may close its PTY write fd
        # on EOF and ignore subsequent window-change requests.
        tty, slave = pty.openpty()
        try:
            window(slave, 83, 25)
            with subprocess.Popen(args + ["pty", "redirected"], env=NATIVE, stdin=subprocess.PIPE,
                                  stdout=slave, stderr=subprocess.PIPE) as p:
                try:
                    seen = bytearray()
                    while b"redirected xterm-256color 83 25" not in seen:
                        assert len(seen) < 1024 and select.select([tty], [], [], 8)[0]
                        seen.extend(os.read(tty, 1024))
                    window(slave, 103, 37)
                    p.send_signal(signal.SIGWINCH)
                    status = p.wait(8)
                    while select.select([tty], [], [], 0)[0]:
                        seen.extend(os.read(tty, 1024))
                    err = p.stderr.read()
                    assert status == 17 and not err, (status, err, seen)
                finally:
                    finish(p)
        finally:
            os.close(slave)
            os.close(tty)
        run(args + ["stop"])


def sessions(args, f):
    with master(args, f) as owner:
        bounds(args)
        disconnect(args)
        parallel(args)
        transfers(args, f)
        run(args + ["pty", "test -t 1 && printf pty; exit 29"], out=b"pty", code=29)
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


def wait_removed(path, seconds=4):
    end = time.monotonic() + seconds
    while path.exists() and time.monotonic() < end:
        time.sleep(.02)
    assert not path.exists(), path


@contextmanager
def background(args, f, idle):
    path = args[1]
    read, write = os.pipe()
    try:
        try:
            run(args + ["daemon", f.known, f.client, f.user, str(idle)], pass_fds=(write,))
        finally:
            os.close(write)
        # A successful return must imply immediate readiness, stdio EOF
        # and release of any unrelated inherited file descriptions.
        assert path.is_socket() and stat.S_IMODE(path.stat().st_mode) == 0o600
        assert select.select([read], [], [], 2)[0] and os.read(read, 1) == b""
        with local(path) as sock:
            pid, uid, _ = struct.unpack("3i", sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
            assert uid == os.geteuid() and os.getsid(pid) == pid
        run(args + ["check"])
        yield
    finally:
        os.close(read)
        if path.is_socket():
            subprocess.run(args + ["stop"], env=NATIVE, timeout=8, capture_output=True)


def persistence(args, f):
    path = args[1]
    # A missing key or incorrect login binding cannot yield readiness.
    run(args + ["daemon", f.known, f.dir / "missing", f.user, "0"], code=12,
        err=b"Control master failed\n")
    run(args + ["daemon", f.known, f.client, "other-user", "0"], code=12,
        err=b"Control master failed\n")
    assert not path.exists()
    with background(args, f, 0):
        run(args + ["absent"], code=1)
        inode = path.stat().st_ino
        run(args + ["daemon", f.known, f.client, f.user, "0"], code=12)
        assert path.stat().st_ino == inode
        run(args + ["exec", "printf original"], out=b"original")
        run(args + ["stop"])
        assert not path.exists()
    with background(args, f, 900):
        # Keep a channel up longer than the entire idle period. The last
        # channel starts a fresh interval after returning its status.
        with subprocess.Popen(args + ["exec", "printf ready; cat"], env=NATIVE,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE) as held:
            try:
                assert select.select([held.stdout], [], [], 10)[0] and held.stdout.read(5) == b"ready"
                time.sleep(1.05)
                run(args + ["exec", "printf awake"], out=b"awake")
                assert held.communicate(b"tail", timeout=8) == (b"tail", b"")
                assert held.returncode == 0
            finally:
                finish(held)
        with local(path) as pending:
            for _ in range(3):
                time.sleep(.18)
                run(args + ["check"])
            # Neither pending handshakes nor keepalives nor check probes
            # may extend the timer. A continually probing client must lose.
            end = time.monotonic() + 3
            while path.is_socket() and time.monotonic() < end:
                subprocess.run(args + ["check"], env=NATIVE, capture_output=True, timeout=3)
                time.sleep(.08)
            assert not path.exists() and pending.recv(8) == b""
    with background(args, f, -1):
        # Checks before the first actual command must not consume the
        # initial grace period, even for automatic non-persistent masters.
        run(args + ["check"])
        run(args + ["exec", "printf once; exit 5"], out=b"once", code=5)
        wait_removed(path)
    assert not list(path.parent.glob(".flex-ctl-*"))


def readiness(args, f):
    # Drive the parent's side independently. No queued client request
    # may be dispatched before startup commits. A late confirmation must
    # still leave the first full idle period available.
    for reply in (None, b"\x02\x00", b"\x02"):
        parent, child = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        with parent, child:
            fd = child.fileno()
            cmd = args + ["notify", f.known, f.client, f.user, "500", str(fd)]
            with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, env=NATIVE, pass_fds=(fd,)) as p:
                try:
                    child.close()
                    parent.settimeout(8)
                    assert parent.recv(8) == b"\x01"
                    with local(args[1]) as pending:
                        pending.sendall(request(args, b"", 2))
                        if reply is None:
                            parent.close()
                        elif len(reply) > 1:
                            parent.sendall(reply)
                        else:
                            assert not select.select([pending], [], [], .6)[0]
                            parent.sendall(reply)
                            assert parent.recv(8) == b"\x03"
                            assert pending.recv(8) == frame(130)
                            run(args + ["check"])
                        assert p.wait(8) == (0 if reply == b"\x02" else 11)
                    assert not args[1].exists()
                finally:
                    finish(p)


@contextmanager
def listeners(args, target, command=None):
    cmd = args + ["forward", str(target)]
    if command:
        cmd.append(command)
    with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          env=NATIVE, bufsize=0) as p:
        try:
            ports = [int(line(p.stdout)) for _ in range(3)]
            assert len(set(ports)) == 3
            yield p, ports
        finally:
            finish(p)


def forwarded(ports, listener):
    local_port, socks, remote = ports
    for port in (local_port, remote, socks):
        with tunnels.connect(port) as src:
            if port == socks:
                tunnels.negotiate(src)
                src.sendall(tunnels.request(listener.getsockname()[1]))
                tunnels.reply(src, 0)
            with tunnels.accept(listener) as dest:
                tunnels.exchange(src, dest, b"sent\0" + DATA[:65577], b"received\xff")


def released(ports):
    for port in ports:
        try:
            with tunnels.connect(port):
                raise AssertionError(f"listener still active on {port}")
        except ConnectionRefusedError:
            pass


def forwarding(args, f):
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(8)
        target = listener.getsockname()[1]
        with f.server(target, allow_remote=True), master(args, f):
            with listeners(args, target) as (abrupt, ports):
                abrupt.kill()
                abrupt.wait(8)
                run(args + ["check"])
                released(ports)
            with listeners(args, target) as (alone, first):
                with listeners(args, target, "printf ready; cat; exit 27") as (attached, second):
                    assert select.select([attached.stdout], [], [], 8)[0]
                    assert attached.stdout.read(5) == b"ready"
                    with tunnels.connect(first[1]) as slow:
                        slow.sendall(tunnels.HELLO[:1])
                        forwarded(second, listener)
                        run(args + ["exec", "printf separate"], out=b"separate")
                        forwarded(first, listener)
                    assert attached.communicate(b"session", timeout=8) == (b"session", b"")
                    assert attached.returncode == 27
                    released(second)
                run(args + ["stop"])
                assert not args[1].exists()
                forwarded(first, listener)
                alone.terminate()
                assert alone.wait(8) == 0
                released(first)
        # A rejected third rule must release the first two as well.
        with f.server(target), master(args, f):
            run(args + ["forward", str(target)], code=255)
            with local(args[1]) as group:
                group.sendall(request(args, b"", 13))
                assert group.recv(32) == frame(141)
                address = b"127.0.0.1"
                for kind in (1, 2):
                    group.sendall(frame(14, struct.pack(">IIII", kind, 0, target, len(address)) + address))
                    reply = group.recv(32)
                    if kind == 1:
                        port = int.from_bytes(reply[8:], "big")
                        assert 0 < port <= 65535 and reply == frame(142, struct.pack(">I", port))
                    else:
                        assert not reply
                        released([port])
            run(args + ["exec", "printf retained"], out=b"retained")
            run(args + ["stop"])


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
        scripted_sftp(args, server)
        scripted_resize(args, server)
    path.unlink()


def scripted_resize(args, server):
    # Window changes remain valid FS1 records after local input EOF. Test
    # the exact wire bytes independently of the remote server's tty policy.
    tty, slave = pty.openpty()
    try:
        window(slave, 83, 25)
        with subprocess.Popen(args + ["pty", "eof"], env=NATIVE, stdin=subprocess.DEVNULL,
                              stdout=slave, stderr=subprocess.PIPE) as p:
            try:
                with server.accept()[0] as peer:
                    peer.settimeout(8)
                    term = b"xterm-256color"
                    prefix = request(args, b"", 10)[8:-4]
                    options = struct.pack(">III", 83, 25, len(term)) + term
                    assert peer.recv(33570) == frame(10, prefix + options + struct.pack(">I", 3) + b"eof")
                    peer.sendall(frame(138))
                    assert peer.recv(16) == frame(5)
                    window(slave, 103, 37)
                    p.send_signal(signal.SIGWINCH)
                    assert peer.recv(24) == frame(12, struct.pack(">II", 103, 37))
                    peer.sendall(frame(8, struct.pack(">I", 17)))
                assert p.wait(8) == 17 and not p.stderr.read()
            finally:
                finish(p)
    finally:
        os.close(slave)
        os.close(tty)


def scripted_sftp(args, server):
    remote = b"remote-name"
    local_target = "private-local-target"
    cmd = args + ["download", local_target, remote.decode(), "0", "0", "1"]
    init = struct.pack(">IBI", 5, 1, 3)
    version = struct.pack(">IBI", 5, 2, 3)
    lstat = struct.pack(">IBII", 9 + len(remote), 7, 1, len(remote)) + remote
    missing = struct.pack(">IBIIII", 17, 101, 1, 2, 0, 0)
    for ending in ("clean", "nonzero", "missing", "extra"):
        with subprocess.Popen(cmd, env=NATIVE, cwd=args[1].parent, stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE) as client:
            try:
                with server.accept()[0] as peer:
                    peer.settimeout(8)
                    # The master only sees a subsystem request and remote
                    # SFTP packets. The client never transmits its local path.
                    assert peer.recv(33570) == request(args, b"", 11)
                    peer.sendall(frame(139))
                    assert peer.recv(32777) == frame(4, init)
                    peer.sendall(frame(6, version[:2]))
                    peer.sendall(frame(7, b"diagnostic"))
                    peer.sendall(frame(6, version[2:]))
                    assert peer.recv(32777) == frame(4, lstat)
                    peer.sendall(frame(6, missing + (b"tail" if ending == "extra" else b"")))
                    if ending != "extra":
                        assert peer.recv(16) == frame(5)
                        if ending != "missing":
                            peer.sendall(frame(7, b"closing"))
                            peer.sendall(frame(8, struct.pack(">I", int(ending == "nonzero"))))
                assert client.communicate(timeout=8) == (b"", b"")
                assert client.returncode == (1 if ending == "clean" else 255), ending
                assert not (args[1].parent / local_target).exists()
            finally:
                finish(client)


def filesystem(args):
    path = args[1]
    folder = path.parent
    run(args + ["absent"])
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
    run(args + ["absent"], code=1)
    folder.chmod(0o700)
    alias = folder.with_name("alias")
    alias.symlink_to(folder)
    run([args[0], alias / path.name, *args[2:], "listen"], code=1)
    run([args[0], alias / path.name, *args[2:], "absent"], code=1)
    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as peer:
        peer.bind(str(path))
        peer.listen(4)
        path.chmod(0o666)
        run(args + ["absent"], code=1)
        run(args + ["check"], code=1)
        assert not select.select([peer], [], [], 0)[0]
        path.chmod(0o600)
        link = folder / "link"
        link.symlink_to(path)
        run([args[0], link, *args[2:], "absent"], code=1)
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
                interactive(args, f)
                forwarding(args, f)
                with f.server():
                    readiness(args, f)
                    persistence(args, f)
                with f.server(limit="128K"):
                    sessions(args, f)
                    lifecycle(args, f)
                    renamed_parent(args, f)
            ipv6(binary)
            print(f"Native connection sharing with OpenSSH passed ({pipeline})", flush=True)


if __name__ == "__main__":
    main()
