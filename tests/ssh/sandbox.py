"""Disposable OpenSSH and Linux process tests for the two native SSH images."""
import os
from pathlib import Path
import pty
import signal
import socket
import stat
import struct
import subprocess
import sys
import tempfile
import termios

from fixture import key, temporary_peer, trust
from interop import ipv6_client, line, terminal


ROOT = Path(__file__).resolve().parents[2]
EXAMPLES = ROOT / "libs/ssh/examples"
NATIVE = {"PATH": ""}
GRANTS = ["--native-safety", "checked", "--native-allow", "socket:3",
          "--native-allow", "socket:4", "--native-allow", "clock",
          "--native-allow", "random"]
DATA = bytes(range(256)) * 2049 + b"\0final\xff"


def build(compiler, pipeline, source, output, options=()):
    subprocess.run([compiler, "--native-pipeline", pipeline, *options, EXAMPLES / source,
                    "-o", output], check=True, env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")})
    # Check ELF64 directly so the test doesn't depend on binutils.
    elf = output.read_bytes()
    assert elf[:6] == b"\x7fELF\x02\x01" and struct.unpack_from("<H", elf, 16)[0] == 3
    table, = struct.unpack_from("<Q", elf, 32)
    size, count = struct.unpack_from("<HH", elf, 54)
    assert size == 56 and count >= 3
    for i in range(count):
        assert struct.unpack_from("<I", elf, table + size * i)[0] not in (2, 3)


def prefix(binary, f, mode="key", identity=None, trustfile=None):
    return [binary, f.address, str(f.port), trustfile or f.known, f.user, mode,
            identity or f.client]


def run(args, data=b"", status=0, out=b"", err=b"", **extra):
    result = subprocess.run(args, input=data, capture_output=True, timeout=40, env=NATIVE, **extra)
    if (result.returncode, result.stdout, result.stderr) != (status, out, err):
        # Never include the private input, passphrase or process environment.
        raise AssertionError((result.returncode, len(result.stdout), result.stderr[:160]))


def protected(args, secret, untouched=False, **kwargs):
    read, write = os.pipe()
    try:
        assert os.write(write, secret) == len(secret)
        os.close(write)
        write = -1
        # fd 3 either already existed, or was just allocated for this pipe.
        run(args, pass_fds=tuple({3, read}), preexec_fn=lambda: os.dup2(read, 3), **kwargs)
        assert os.read(read, len(secret) + 1) == (secret if untouched else b"")
    finally:
        os.close(read)
        if write >= 0:
            os.close(write)


def status_fields(pid):
    lines = Path(f"/proc/{pid}/status").read_text().splitlines()
    return {k: v.strip() for k, v in (line.split(":", 1) for line in lines)}


def only_worker(proc):
    child, = Path(f"/proc/{proc.pid}/task/{proc.pid}/children").read_text().split()
    root = Path("/proc") / child
    assert (root / "cmdline").read_bytes() == b"flexssh-worker\0"
    return root


def live_policy(binary, f):
    # Wait until the *checked* worker writes its version on the connected TCP
    # stream, but withhold the server version while inspecting the process.
    with socket.socket() as listener, open(os.devnull, "rb") as inherited:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(8)
        cmd = prefix(binary, f) + ["exec", "unused"]
        cmd[2] = str(listener.getsockname()[1])
        extra = os.dup(inherited.fileno())
        try:
            # Neither a forged argv[0] nor an unrelated working directory
            # may influence selection of the sibling executable.
            with subprocess.Popen(["decoy", *cmd[1:]], executable=binary, cwd=f.dir,
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, pass_fds=(extra,), env={"PATH": "", "TEST": "hidden"}) as proc:
                try:
                    with listener.accept()[0] as peer:
                        peer.settimeout(5)
                        with peer.makefile("rb") as stream:
                            assert stream.readline(256).startswith(b"SSH-2.0-")
                        root = only_worker(proc)
                        status = status_fields(root.name)
                        assert status["NoNewPrivs"] == "1" and status["Seccomp"] == "2"
                        if "Seccomp_filters" in status:
                            assert int(status["Seccomp_filters"]) > int(status_fields(proc.pid)["Seccomp_filters"])
                        assert (root / "environ").read_bytes() == b""
                        entries = sorted((root / "fd").iterdir())
                        assert [p.name for p in entries] == ["3", "4"]
                        assert all(stat.S_ISSOCK(p.stat().st_mode) for p in entries)
                        assert len({p.stat().st_ino for p in entries}) == 2
                        limits = (root / "limits").read_text()
                        for label, cap in (("Max core file size", 0), ("Max cpu time", 600),
                                           ("Max address space", 536870912)):
                            row, = [s for s in limits.splitlines() if s.startswith(label)]
                            soft, hard = row[len(label):].split()[:2]
                            assert 0 <= int(soft) <= int(hard) <= cap
                        proc.terminate()
                        proc.wait(5)
                        assert peer.recv(1) == b""  # PR_SET_PDEATHSIG closed the only TCP fd.
                finally:
                    if proc.poll() is None:
                        proc.kill()
        finally:
            os.close(extra)


def trust_checks(binary, f):
    rejected = b"Untrusted host or unsafe known_hosts\n"
    failed = b"Login failed\n"
    action = ["exec", "printf must-not-run"]
    original = f.known.read_bytes()
    trust(f.known, f.address, f.port, f.client.with_suffix(".pub"))
    # The broker must not even consume the passphrase pipe on failed trust.
    protected(prefix(binary, f, "protected") + action, b"untouched\n", untouched=True,
              status=255, err=rejected)
    f.known.write_bytes(original + b"@revoked " + original)
    run(prefix(binary, f) + action, status=255, err=rejected)
    f.known.write_bytes(original + b"malformed\n")
    run(prefix(binary, f) + action, status=255, err=rejected)
    f.known.write_bytes(original)
    f.known.chmod(0o666)
    run(prefix(binary, f) + action, status=255, err=rejected)
    f.known.chmod(0o644)
    link = f.dir / "alias"
    link.symlink_to(f.dir, target_is_directory=True)
    run(prefix(binary, f, trustfile=link / f.known.name) + action, status=255, err=rejected)
    run(prefix(binary, f, identity=link / f.client.name) + action, status=255, err=failed)


def key_checks(binary, f):
    failed = b"Login failed\n"
    action = ["exec", "printf must-not-run"]
    private = f.dir / "identity-link"
    private.symlink_to(f.client)
    run(prefix(binary, f, identity=private) + action, status=255, err=failed)
    private.unlink()
    os.link(f.client, private)
    run(prefix(binary, f) + action, status=255, err=failed)
    private.unlink()
    f.client.chmod(0o644)
    run(prefix(binary, f) + action, status=255, err=failed)
    f.client.chmod(0o600)
    os.mkfifo(private, 0o600)
    run(prefix(binary, f, identity=private) + action, status=255, err=failed)
    wrong = f.dir / "unauthorized"
    key(wrong)
    run(prefix(binary, f, identity=wrong) + action, status=255, err=failed)
    # Use a disposable passphrase and key. Only the test's ssh-keygen sees
    # this known fixture password in argv. Neither native program does.
    locked = f.dir / "locked"
    locked.write_bytes(f.client.read_bytes())
    locked.chmod(0o600)
    subprocess.run(["ssh-keygen", "-q", "-p", "-N", "fixture", "-P", "", "-a", "4",
                    "-f", locked], check=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
    locked_cmd = prefix(binary, f, "protected", locked) + ["exec", "cat"]
    # Missing passphrase fd must fail before an unrelated open reuses 3.
    run(locked_cmd, status=255, err=b"SSH sandbox setup or worker failed\n")
    protected(locked_cmd, b"fixture\n", data=b"protected", out=b"protected")
    protected(locked_cmd, b"wrong\n", status=255, err=failed)
    protected(locked_cmd, b"x" * 1025, status=255, err=failed)


def image_checks(compiler, pipeline, binary, worker, f):
    # Replacing the sibling with a raw build or one granting stdio must fail
    # before the worker writes an SSH version. Never fall back to a raw CLI.
    good = worker.with_suffix(".saved")
    worker.rename(good)
    cmd = prefix(binary, f) + ["exec", "printf must-not-run"]
    denied = b"SSH sandbox setup or worker failed\n"
    try:
        run(cmd, status=255, err=denied)
        worker.symlink_to(good)
        run(cmd, status=255, err=denied)
        worker.unlink()
        # A passive listener can also verify that no SSH bytes were sent.
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            listener.listen(1)
            listener.settimeout(5)
            cmd[2] = str(listener.getsockname()[1])
            for options in ([], GRANTS + ["--native-allow", "stdio"], GRANTS + ["--native-allow", "read:3"]):
                build(compiler, pipeline, "worker.flex", worker, options)
                run(cmd, status=255, err=denied)
                with listener.accept()[0] as peer:
                    peer.settimeout(5)
                    assert peer.recv(1) == b""
    finally:
        good.replace(worker)
    worker.chmod(0o777)
    run(cmd, status=255, err=denied)
    worker.chmod(0o755)


def worker_death(binary, f):
    # A worker crash is a local failure, even with no exit-status record.
    # The raw-mode terminal belongs to the surviving broker.
    with f.server(force="printf 'ready\\n'; cat"):
        master, slave = pty.openpty()
        try:
            original = termios.tcgetattr(slave)
            with subprocess.Popen(prefix(binary, f) + ["shell"], stdin=slave, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, env=NATIVE) as proc:
                try:
                    assert line(proc.stdout).strip() == b"ready"
                    assert not (termios.tcgetattr(slave)[3] & termios.ICANON)
                    worker = only_worker(proc)
                    os.kill(int(worker.name), signal.SIGKILL)
                    output, errors = proc.communicate(timeout=10)
                    assert proc.returncode == 255 and not output and errors == b"SSH operation failed\n"
                    assert termios.tcgetattr(slave) == original
                finally:
                    if proc.poll() is None:
                        proc.kill()
        finally:
            os.close(master)
            os.close(slave)


def check(compiler, pipeline, directory):
    binary = directory / "flexssh-sandbox"
    worker = directory / "flexssh-worker"
    build(compiler, pipeline, "launcher.flex", binary)
    build(compiler, pipeline, "worker.flex", worker, GRANTS)
    with temporary_peer() as f:
        for action in (["exec"], ["exec", ""], ["exec", "x" * 32769],
                       ["shell", "x" * 256], ["forward", "22"]):
            rejected = subprocess.run(prefix(binary, f) + action, capture_output=True,
                                      stdin=subprocess.DEVNULL, env=NATIVE, timeout=5)
            assert rejected.returncode == 2 and not rejected.stdout and rejected.stderr.startswith(b"Usage:")
        live_policy(binary, f)
        image_checks(compiler, pipeline, binary, worker, f)
        with f.server(limit="128K"):
            cmd = prefix(binary, f) + ["exec"]
            run(cmd + ["printf out; printf err >&2; exit 42"], status=42, out=b"out", err=b"err")
            run(cmd + ["cat"], data=DATA, out=DATA)
            run(cmd + ["cat >&2; exit 127"], data=DATA, status=127, err=DATA)
            run(cmd + ["printf done; exit 255"], data=DATA, status=255, out=b"done")
            command = "printf boundary #"
            run(cmd + [command.ljust(32768, "a")], out=b"boundary")
        # Count expected pre-authentication disconnects separately so an
        # OpenSSH per-source penalty can't mask a later rejection.
        with f.server():
            trust_checks(binary, f)
        with f.server():
            key_checks(binary, f)
        # Existing fixture checks PTY dimensions, resize, both graceful and
        # interrupted terminal restoration, stdin and the remote exit code.
        terminal(binary, f)
        worker_death(binary, f)
    ipv6_client(binary)
    print(f"Checked SSH worker, two-socket policy, broker, OpenSSH and PTY passed ({pipeline})", flush=True)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    for selected in ("ir", "direct"):
        with tempfile.TemporaryDirectory(prefix="flexscript-ssh-sandbox-") as directory:
            check(sys.argv[1], selected, Path(directory))
