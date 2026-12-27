"""Check both sides against stock OpenSSH with throwaway identities on loopback."""
import errno
import fcntl
import os
from pathlib import Path
import pty
import select
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import termios
import time

from fixture import key, temporary_peer, trust

ROOT = Path(__file__).resolve().parents[2]
NATIVE = {"PATH": ""}
LOOPBACK = "127.0.0.1"
DATA = bytes(range(256)) * 2049 + b"\x00last\xff"


def check(args, data=b"", code=0, expected=b"", stderr=b"", env=None):
    result = subprocess.run(args, input=data, capture_output=True, timeout=30, env=env or NATIVE)
    if (result.returncode != code or result.stdout != expected or
            (stderr is not None and result.stderr != stderr)):
        raise AssertionError((args, result.returncode, len(result.stdout), result.stdout[:100], result.stderr[:1000]))
    return result


def line(stream, timeout=10):
    if not select.select([stream], [], [], timeout)[0]:
        raise TimeoutError("peer did not produce output")
    value = stream.readline()
    if not value:
        raise EOFError("unexpected peer exit")
    return value


def stop(proc):
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(3)


def client_args(binary, f, host=LOOPBACK):
    return [binary, host, str(f.port), f.known, f.user]


def native_server(binary, f, client=None):
    # Each invocation uses a fresh listener and the fixture's explicit keys.
    for command, data, expected, code in (("ping", b"", b"pong\n", 0), ("echo", DATA, DATA, 0),
                                         ("denied", b"", b"", 255)):
        with subprocess.Popen([binary, "0", f.host, f.user, f.client.with_suffix(".pub")],
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL,
                              env=NATIVE) as child:
            try:
                port = int(line(child.stdout))
                trust(f.known, LOOPBACK, port, f.host.with_suffix(".pub"))
                if client is None:
                    # No user config, default identities, shared control socket or agent.
                    args = ["ssh", "-q", "-T", "-F", "/dev/null", "-p", str(port),
                            "-o", f"UserKnownHostsFile={f.known}", "-o", "GlobalKnownHostsFile=/dev/null",
                            "-o", "StrictHostKeyChecking=yes", "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
                            "-o", "IdentityAgent=none", "-o", "RekeyLimit=128K",
                            "-i", f.client, f.user + "@" + LOOPBACK, command]
                    env = {"PATH": os.defpath}
                    errors = b"flexscript\n" if command == "ping" else None
                else:
                    args = [client, LOOPBACK, str(port), f.known, f.user, "key", f.client, "exec", command]
                    env = NATIVE
                    errors = {"ping": b"flexscript\n", "echo": b"", "denied": b"SSH operation failed\n"}[command]
                check(args, data=data, code=code, expected=expected, env=env, stderr=errors)
                if child.wait(10):
                    raise AssertionError((command, child.stderr.read()))
            finally:
                stop(child)


def agent_auth(args, f):
    sock = f.dir / "sock"
    env = {"HOME": str(f.dir), "PATH": os.defpath, "SSH_AUTH_SOCK": str(sock), "SSH_ASKPASS_REQUIRE": "never"}
    with subprocess.Popen(["ssh-agent", "-D", "-a", sock], env=env, stdin=subprocess.DEVNULL,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True) as agent:
        try:
            for _ in range(250):
                if sock.is_socket():
                    break
                time.sleep(.02)
            subprocess.run(["ssh-add", "-q", f.client], env=env, check=True, timeout=5,
                           stdin=subprocess.DEVNULL)
            check(args + ["agent", sock, f.client.with_suffix(".pub"), "exec", "printf signed"], expected=b"signed")
        finally:
            stop(agent)


def encrypted_auth(args, f):
    path = f.dir / "protected"
    shutil.copyfile(f.client, path)
    path.chmod(0o600)
    subprocess.run(["ssh-keygen", "-q", "-p", "-N", "fixture", "-P", "", "-a", "4", "-f", path],
                   stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, check=True)
    # The shell here just maps the test's input pipe to fd 3 before exec.
    cmd = ["/bin/sh", "-c", 'exec "$@" 3<&0 </dev/null', "test"] + args + [
        "protected", path, "exec", "printf protected"]
    check(cmd, data=b"fixture\n", expected=b"protected")
    check(cmd, data=b"wrong\n", code=255, stderr=None)


def sftp(args, f):
    original = f.dir / "binary input"
    original.write_bytes(DATA)
    remote = f.dir / "remote"
    result = f.dir / "result"
    check(args + ["put", original, remote])
    assert remote.read_bytes() == DATA
    check(args + ["put", original, remote], code=255, stderr=None)
    check(args + ["get", remote, result])
    assert result.read_bytes() == DATA
    result.write_bytes(b"do not replace")
    check(args + ["get", remote, result], code=255, stderr=None)
    assert result.read_bytes() == b"do not replace"


def forward(args, service):
    with subprocess.Popen(args + ["forward", "0", LOOPBACK, str(service.getsockname()[1])],
                          env=NATIVE, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as client:
        try:
            port = int(line(client.stdout))
            with socket.create_connection((LOOPBACK, port), timeout=10) as local, service.accept()[0] as peer:
                peer.settimeout(10)
                local.sendall(DATA)
                local.shutdown(socket.SHUT_WR)
                assert peer.makefile("rb").read() == DATA
                peer.sendall(DATA[::-1])
                peer.shutdown(socket.SHUT_WR)
                assert local.makefile("rb").read() == DATA[::-1]
            if client.wait(10) != 0:
                raise AssertionError(client.stderr.read())
        finally:
            stop(client)


def native_client(binary, reuse, f):
    with socket.socket() as service:
        service.bind((LOOPBACK, 0))
        service.listen(1)
        service.settimeout(10)
        with f.server(forward_port=service.getsockname()[1], limit="128K"):
            args = client_args(binary, f)
            plain = args + ["key", f.client]
            check(plain + ["exec", "printf out; printf err >&2; exit 42"], code=42, expected=b"out", stderr=b"err")
            check(plain + ["exec", "cat"], data=DATA, expected=DATA)
            sample, link, folder = (f.dir.resolve() / name for name in ("sample", "link", "sftp test"))
            sample.write_bytes(bytes(range(17)))
            link.symlink_to(sample.name)
            check([reuse, str(f.port), f.known, f.user, f.client, sample, link, folder,
                   folder / "first", folder / "renamed", f.host.with_suffix(".pub")])
            assert not folder.exists() and sample.read_bytes() == bytes(range(17))
            sftp(plain, f)
            forward(plain, service)
            agent_auth(args, f)
            encrypted_auth(args, f)
            trust(f.known, "localhost", f.port, f.host.with_suffix(".pub"))
            check(client_args(binary, f, "localhost") + ["key", f.client, "exec", "printf local"], expected=b"local")
            trust(f.known, LOOPBACK, f.port, f.client.with_suffix(".pub"))
            failed = check(plain + ["exec", "printf no"], code=255, stderr=None)
            assert b"Untrusted host" in failed.stderr
            trust(f.known, LOOPBACK, f.port, f.host.with_suffix(".pub"))
            wrong = f.dir / "unauthorized"
            key(wrong)
            failed = check(args + ["key", wrong, "exec", "printf no"], code=255, stderr=None)
            assert b"Login failed" in failed.stderr


def ipv6_client(binary):
    # Both CLI spellings refer to the same [::1]:port known_hosts entry.
    # Exercise lookup and revocation as part of a live authentication.
    try:
        with socket.socket(socket.AF_INET6) as sock:
            sock.bind(("::1", 0))
    except OSError as exc:
        if exc.errno not in (errno.EADDRNOTAVAIL, errno.EAFNOSUPPORT):
            raise
        print("IPv6 loopback unavailable, skipping IPv6 OpenSSH fixture")
        return
    with temporary_peer(ipv6=True) as f, f.server():
        plain = f.known.read_text()
        subprocess.run(["ssh-keygen", "-q", "-H", "-f", f.known], check=True,
                       capture_output=True, stdin=subprocess.DEVNULL, timeout=5)
        hashed = f.known.read_text()
        assert hashed.startswith("|1|")
        command = ["key", f.client, "exec", "printf ipv6"]
        for host in ("::1", "[::1]"):
            check(client_args(binary, f, host) + command, expected=b"ipv6")
        f.known.write_text(hashed + "@revoked " + plain)
        failed = check(client_args(binary, f, "[::1]") + command, code=255, stderr=None)
        assert b"Untrusted host" in failed.stderr
        print("IPv6 with hashed and revoked OpenSSH host entries passed", flush=True)


def window(fd, cols, rows):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))


def terminal(binary, f):
    # The forced test program observes the remote PTY without starting a
    # login shell or sourcing the user's interactive configuration.
    app = f.dir / "pty.py"
    app.write_text("""import os, time
print('ready', *os.get_terminal_size(0), flush=True)
for _ in range(300):
    if os.get_terminal_size(0).columns == 103:
        print('resized', *os.get_terminal_size(0), flush=True)
        print('reply', input(), flush=True)
        raise SystemExit(13)
    time.sleep(.02)
raise SystemExit(1)
""")
    with f.server(force=f"{sys.executable} -I {app}"):
        for interrupt in (False, True):
            master, slave = pty.openpty()
            try:
                window(slave, 83, 25)
                original = termios.tcgetattr(slave)
                args = client_args(binary, f) + ["key", f.client, "shell", "xterm"]
                with subprocess.Popen(args, env=NATIVE, stdin=slave, stdout=subprocess.PIPE,
                                      stderr=subprocess.PIPE) as proc:
                    try:
                        assert line(proc.stdout).strip() == b"ready 83 25"
                        assert not (termios.tcgetattr(slave)[3] & termios.ICANON)
                        if interrupt:
                            proc.send_signal(signal.SIGTERM)
                            assert proc.wait(10) == 255
                        else:
                            window(slave, 103, 37)
                            proc.send_signal(signal.SIGWINCH)
                            assert line(proc.stdout).strip() == b"resized 103 37"
                            os.write(master, b"hello\r")
                            output, errors = proc.communicate(timeout=10)
                            assert proc.returncode == 13 and b"reply hello" in output, (output, errors)
                        assert termios.tcgetattr(slave) == original
                    finally:
                        stop(proc)
            finally:
                os.close(master)
                os.close(slave)


def main():
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    compiler = sys.argv[1]
    with tempfile.TemporaryDirectory() as directory:
        for pipeline in ("ir", "direct"):
            tmp = Path(directory)
            client, server, reuse = tmp / "client", tmp / "server", tmp / "reuse"
            for name, output in (("libs/ssh/examples/client.flex", client),
                                 ("libs/ssh/examples/echo-server.flex", server),
                                 ("tests/ssh/reuse.flex", reuse)):
                subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / name, "-o", output],
                               check=True, env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")})
            with temporary_peer() as f:
                native_client(client, reuse, f)
                print(f"OpenSSH client tests passed ({pipeline})", flush=True)
                terminal(client, f)
                print(f"PTY, resize, signal and terminal restoration passed ({pipeline})", flush=True)
                native_server(server, f)
                print(f"OpenSSH server tests passed ({pipeline})", flush=True)
                native_server(server, f, client)
                print(f"Native client and server passed with empty PATH ({pipeline})", flush=True)
            ipv6_client(client)


if __name__ == "__main__":
    main()
