"""First-use enrollment against a disposable OpenSSH server and private PTYs."""
import base64
from contextlib import contextmanager, ExitStack
import fcntl
import hashlib
import hmac
import os
from pathlib import Path
import pty
import resource
import select
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import termios
import time

from fixture import temporary_peer
from hosts import host_certificate, host_key, padded


ROOT = Path(__file__).resolve().parents[2]
UNKNOWN = b"Unknown SSH host key"
CONFLICT = b"SSH host key changed"
REVOKED = b"SSH host key revoked"
CERTIFICATE = b"SSH host certificate invalid or missing a trusted authority"
INVALID = b"Unsafe, invalid or inaccessible"
DECLINED = b"SSH host key confirmation"
REQUEST = b"Invalid SSH host verification request"
QUESTION = b"Type 'yes' to accept (yes/no) "


def hashed(name):
    salt = bytes(range(20))
    digest = hmac.digest(salt, name, "sha1")
    return b"|1|" + base64.b64encode(salt) + b"|" + base64.b64encode(digest)


def require(condition, detail):
    if not condition:
        raise AssertionError(detail)


def incoming(stream, kind):
    """Read exactly one cleartext handshake message from a disposable peer."""
    if kind == 0:
        line = stream.readline(256)
        require(line.startswith(b"SSH-2.0-") and line.endswith(b"\n"), line)
        return line
    header = stream.read(4)
    size = int.from_bytes(header, "big")
    require(len(header) == 4 and 6 <= size <= 262144, "invalid initial SSH packet length")
    packet = header + stream.read(size)
    require(len(packet) == size + 4 and packet[5] == kind, (kind, packet[:6]))
    return packet


class Enrollment:
    def __init__(self, binary, fixture, servers):
        self.binary = binary
        self.f = fixture
        self.host = fixture.address
        self.path = fixture.dir / ("enroll-" + binary.name)
        self.count = 0
        self.servers = servers
        self.algorithm = None
        self.restart_at = 0
        pub = fixture.host.with_suffix(".pub")
        self.key = b" ".join(pub.read_bytes().split()[:2])
        self.label = {b"ssh-ed25519": b"ED25519", b"ecdsa-sha2-nistp256": b"ECDSA",
                      b"ssh-rsa": b"RSA"}[self.key.split()[0]]
        self.other = b" ".join(fixture.client.with_suffix(".pub").read_bytes().split()[:2])
        # Check both the OpenSSH utility's output and an independent hash of K_S.
        self.fingerprint = subprocess.check_output(
            ["ssh-keygen", "-lf", pub, "-E", "sha256"], timeout=5).split()[1]
        blob = base64.b64decode(self.key.split()[1], validate=True)
        digest = base64.b64encode(hashlib.sha256(blob).digest()).rstrip(b"=")
        require(self.fingerprint == b"SHA256:" + digest, "OpenSSH fingerprint")
        self.name = self.lookup(self.host)
        self.line = self.name + b" " + self.key + b"\n"

    def lookup(self, host):
        return f"[{host.lower()}]:{self.f.port}".encode()

    @contextmanager
    def client(self, *, host=None, path=None, ask=1, timeout=3000, tty=True, port=None,
               short_write=False, queued=False):
        # OpenSSH 9.8+ penalizes many client disconnects before login. Each
        # negative test must disconnect without authenticating. Keep the
        # unmodified fixture in small batches, preserving the keys and port.
        if self.servers is not None and self.count >= self.restart_at:
            self.servers.close()
            self.servers.enter_context(self.f.server())
            self.restart_at = self.count + 10
        master, slave = pty.openpty()
        try:
            initial = termios.tcgetattr(slave)
            if queued:
                initial[3] &= ~(termios.ECHO | termios.ECHONL)
                termios.tcsetattr(slave, termios.TCSANOW, initial)
                os.write(master, b"yes\n")

            def control():
                os.setsid()
                fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
                os.umask(0o777)  # Publication must still produce exactly 0600.
                if short_write:
                    # Permit one partial staging write, then force EFBIG.
                    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
                    resource.setrlimit(resource.RLIMIT_FSIZE, (16, 16))

            options = ({"preexec_fn": control, "pass_fds": (slave,)}
                       if tty else {"start_new_session": True})
            f = self.f
            args = [self.binary, f.address, str(port or f.port), path or self.path, str(ask),
                    str(timeout), f.user, f.client, self.fingerprint, host or self.host]
            if self.algorithm:
                args.append(self.algorithm)
            # Preload the redirected answer before exec. An immediate
            # rejection (e.g. timeout=0) can otherwise beat stdin.flush().
            reader, writer = os.pipe()
            with os.fdopen(writer, "wb") as stream:
                stream.write(b"yes\n")
            with os.fdopen(reader, "rb") as answers, subprocess.Popen(
                    args, cwd=f.dir, env={"PATH": "", "HOME": str(f.dir)},
                    stdin=answers, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **options) as proc:
                try:
                    yield proc, master, slave, initial
                finally:
                    if proc.poll() is None:
                        proc.kill()
                        proc.wait(3)
        finally:
            os.close(slave)
            os.close(master)

    def prompt(self, client, host=None):
        proc, master, slave, _ = client
        end = time.monotonic() + 6
        data = bytearray()
        while not data.endswith(QUESTION):
            if proc.poll() is not None:
                raise AssertionError(("missing prompt", bytes(data), proc.returncode, proc.stderr.read()))
            if time.monotonic() >= end or len(data) > 1024:
                raise TimeoutError(("first-use prompt", bytes(data)))
            if select.select([master], [], [], .05)[0]:
                data += os.read(master, 2048)
        expect = self.lookup(host or self.host)
        require(data.startswith(b"Unknown SSH host " + expect + b"\r\n"), bytes(data))
        require(data.count(self.label + b" key fingerprint is " + self.fingerprint + b"\r\n") == 1,
                bytes(data))
        require(b"\x1b" not in data and data.count(b"SHA256:") == 1, bytes(data))
        require(not termios.tcgetattr(slave)[3] & (termios.ICANON | termios.ECHO), "tty left in cooked mode")

    def finish(self, client, error=b"", code=None):
        proc, master, slave, initial = client
        out, err = proc.communicate(timeout=8)
        expected = int(bool(error)) if code is None else code
        require(proc.returncode == expected and not out and (error in err if error else not err),
                (self.binary.name, self.count, proc.args, proc.returncode, out, err, error))
        require(termios.tcgetattr(slave) == initial, "terminal attributes not restored")
        while select.select([master], [], [], 0)[0]:
            extra = os.read(master, 2048)
            require(extra and not extra.strip(b"\r\n"), ("unexpected terminal output", extra))
        self.count += 1

    def run(self, error=b"", *, answer=None, action=None, **options):
        with self.client(**options) as client:
            if answer is not None:
                self.prompt(client, options.get("host"))
                if action:
                    action(client[0])
                if answer:
                    os.write(client[1], answer)
            self.finish(client, error)
        require(not list(self.f.dir.glob(".flex-hosts-*")), "orphaned staging file")

    def answers(self):
        path = self.path
        self.run(UNKNOWN, ask=0)
        self.run(DECLINED, tty=False)
        self.run(REQUEST, ask=2)
        self.run(REQUEST, timeout=0)
        self.run(REQUEST, timeout=2147483648)
        self.run(INVALID, host="bad\x1b[2J")
        self.run(INVALID, host="*")
        self.run(DECLINED, queued=True, answer=b"no\n")
        for answer in (b"\r", b"no\n", b"Y\n", b"Yes\n", b"YES\r", b" yes\n", b"yes \n",
                       b"yesx", b"yes\0", b"ye\x7fs\r", b"\x15yes\n", b"\x03", b"\x04"):
            self.run(DECLINED, answer=answer)
        self.run(DECLINED, answer=b"", action=lambda proc: proc.send_signal(signal.SIGTERM))
        start = time.monotonic()
        self.run(DECLINED, answer=b"yes", timeout=250)
        require(.20 < time.monotonic() - start < 4, "incomplete confirmation deadline")
        require(not path.exists(), "decline or error created a file")
        self.run(answer=b"yes\r")
        require(path.read_bytes() == self.line and path.stat().st_mode & 0o7777 == 0o600, "first use")
        old = path.stat()
        self.run(tty=False)
        self.run(ask=0)
        require(path.stat().st_ino == old.st_ino and path.stat().st_mtime_ns == old.st_mtime_ns,
                "known host was rewritten")
        # OpenSSH can independently find the exact new record.
        match = subprocess.check_output(["ssh-keygen", "-F", self.name, "-f", path], timeout=5)
        require(match.endswith(self.line), match)
        # ssh_client_fd accepts an identity distinct from the transport
        # address. Use a documentation IPv6 address on the loopback socket.
        relative = "./ipv6-" + self.binary.name
        self.run(answer=b"yes\n", host="2001:DB8::1", path=relative)
        self.run(host="[2001:db8::1]", path=relative)
        require((self.f.dir / relative).read_bytes() == self.lookup("2001:db8::1") + b" " + self.key + b"\n",
                "IPv6 lookup identity")

    def bad_signature(self):
        # Flip one byte in the disposable server's signature. Send its
        # entire reply and NEWKEYS so a missing packet cannot mask failure.
        with socket.socket() as listener:
            listener.bind((self.f.address, 0))
            listener.listen(1)
            listener.settimeout(5)
            with self.client(port=listener.getsockname()[1]) as client:
                downstream, _ = listener.accept()
                with downstream, socket.create_connection((self.f.address, self.f.port), timeout=5) as upstream:
                    downstream.settimeout(5)
                    with downstream.makefile("rb") as local, upstream.makefile("rb") as remote:
                        for kind in (0, 20):
                            upstream.sendall(incoming(local, kind))
                            downstream.sendall(incoming(remote, kind))
                        upstream.sendall(incoming(local, 30))
                        reply = bytearray(incoming(remote, 31))
                        reply[-reply[4] - 1] ^= 1
                        downstream.sendall(reply + incoming(remote, 21))
                        self.finish(client, code=3)

    def policy(self):
        path, key, other = self.path, self.key, self.other
        wildcard = b"[127.?.*]:" + str(self.f.port).encode()
        prefix = b"* " + key + b"\n"
        for field in (self.name, wildcard, hashed(self.name), b"other,*"):
            good = field + b" " + key + b"\n"
            changed = field + b" " + other + b"\n"
            revoked = b"@revoked " + good
            for data, error in ((good, b""), (changed, CONFLICT), (revoked, REVOKED),
                                (prefix + revoked, REVOKED), (revoked + prefix, REVOKED),
                                (b"@cert-authority " + good, CONFLICT),
                                (b"@revoked " + changed, CONFLICT), (changed + good, b"")):
                path.write_bytes(data)
                self.run(error)
                require(path.read_bytes() == data, "existing policy changed")
        ecdsa = self.f.dir / ("ecdsa-" + self.binary.name)
        subprocess.run(["ssh-keygen", "-q", "-t", "ecdsa", "-N", "", "-f", ecdsa],
                       check=True, timeout=10, stdin=subprocess.DEVNULL)
        path.write_bytes(hashed(self.name) + b" " + ecdsa.with_suffix(".pub").read_bytes())
        self.run(CONFLICT)
        for data in (b"@other * " + key, b"|2|garbage " + other, b"*, " + key,
                     b"other ssh-ed25519 AA=", prefix + b"@revoked *", b"#\0", b"#\r",
                     b"#" * 16385, b"\n" * 1048577):
            path.write_bytes(data)
            self.run(INVALID)
            require(path.read_bytes() == data, "invalid input changed")
        for data in (b"", b"# comment", b"other " + other + b"\r\n",
                     b"*,!" + self.name + b" " + other,
                     hashed(self.lookup("elsewhere.test")) + b" " + other + b"\n"):
            path.write_bytes(data)
            self.run(answer=b"yes\n")
            gap = b"\n" if data and not data.endswith(b"\n") else b""
            require(path.read_bytes() == data + gap + self.line, "original records not preserved")

    def filesystem(self):
        path = self.path
        nested = self.f.dir / ("parent-" + self.binary.name)
        nested.mkdir(mode=0o700)
        self.run(INVALID, path=nested)
        self.run(INVALID, path=nested / ".." / path.name)
        self.run(INVALID, path=nested / "absent" / "known_hosts")
        link = nested / "linked"
        link.symlink_to(path)
        self.run(INVALID, path=link)
        self.run(INVALID, path=link / "known_hosts")
        link.unlink()
        link.symlink_to(self.f.dir, target_is_directory=True)
        self.run(INVALID, path=link / path.name)
        link.unlink()
        link.symlink_to(nested / "missing")
        self.run(INVALID, path=link)
        require(not (nested / "missing").exists(), "followed a dangling symlink")
        link.unlink()
        os.mkfifo(link)
        self.run(INVALID, path=link)
        link.unlink()
        os.link(path, link)
        self.run(INVALID)
        link.unlink()
        nested.chmod(0o777)
        self.run(INVALID, path=nested / "known_hosts")
        nested.chmod(0o700)
        for mode in (0o666, 0o620, 0o602, 0o700, 0o4600):
            path.chmod(mode)
            self.run(INVALID)
        path.chmod(0o400)
        self.run()
        path.chmod(0o600)
        path.write_bytes(b"# unknown")
        path.chmod(0o400)
        self.run(INVALID)
        path.chmod(0o644)
        self.run(answer=b"yes\r")
        require(path.stat().st_mode & 0o7777 == 0o600, "updated mode")
        before = b"# preserve despite short write\n"
        path.write_bytes(before)
        old_inode = path.stat().st_ino
        self.run(INVALID, answer=b"yes\n", short_write=True)
        require(path.stat().st_ino == old_inode and path.read_bytes() == before, "partial replacement")
        padding = b"#" * 1023 + b"\n"
        room = 1048576 - len(self.line)
        data = padding * (room // 1024) + b"\n" * (room % 1024)
        path.write_bytes(data + b"\n")
        self.run(INVALID)
        path.write_bytes(data)
        self.run(answer=b"yes\n")
        require(path.read_bytes() == data + self.line, "1 MiB boundary")

    def races(self):
        path = self.path
        other = self.name + b" " + self.other + b"\n"
        # Change the file after the first lookup and before the answer.
        for data, error in ((self.line, b""), (other, CONFLICT),
                            (b"@revoked " + self.line, REVOKED), (b"bad", INVALID)):
            path.unlink()
            self.run(error, answer=b"yes\n", action=lambda _: path.write_bytes(data))
            require(path.read_bytes() == data, "file changed despite concurrent writer")
        path.write_bytes(b"# present")
        self.run(INVALID, answer=b"yes\n", action=lambda _: path.unlink())
        require(not path.exists(), "deleted file recreated")
        self.run(INVALID, answer=b"yes\n", action=lambda _: path.symlink_to(self.f.known))
        require(path.is_symlink(), "replaced an intervening symlink")
        path.unlink()
        path.write_bytes(b"# original")
        self.run(answer=b"yes\n", action=lambda _: path.write_bytes(b"# new contents"))
        require(path.read_bytes() == b"# new contents\n" + self.line, "lost a concurrent edit")
        path.write_bytes(b"# permissions")
        self.run(INVALID, answer=b"yes\n", action=lambda _: path.chmod(0o666))
        require(path.read_bytes() == b"# permissions", "unsafe file updated after prompt")
        path.chmod(0o600)
        folder = self.f.dir / ("moved-" + self.binary.name)
        folder.mkdir(mode=0o700)

        def substitute(_):
            folder.rename(folder.with_suffix(".old"))
            folder.mkdir(mode=0o700)

        self.run(INVALID, answer=b"yes\n", action=substitute, path=folder / "known_hosts")
        require(not (folder / "known_hosts").exists(), "approved a different directory")
        # Hold a real writer lock to exercise the deadline on both passes.
        path.write_bytes(b"# locked\n")
        with path.open("rb") as held:
            fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
            self.run(INVALID, timeout=150)
            fcntl.flock(held, fcntl.LOCK_UN)
            self.run(INVALID, answer=b"yes\n", timeout=250,
                     action=lambda _: fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB))
        require(path.read_bytes() == b"# locked\n", "ignored writer lock")
        for alias in (self.host, "AnOtHeR.Test"):
            path.unlink()
            with self.client() as first, self.client(host=alias) as second:
                self.prompt(first)
                self.prompt(second, alias)
                os.write(first[1], b"yes\n")
                os.write(second[1], b"yes\n")
                self.finish(first)
                self.finish(second)
            expected = {self.line, self.lookup(alias) + b" " + self.key + b"\n"}
            require(sorted(path.read_bytes().splitlines(keepends=True)) == sorted(expected),
                    "lost or duplicated an enrollment")
            require(not list(self.f.dir.glob(".flex-hosts-*")), "orphaned staging file")


class AlgorithmEnrollment(Enrollment):
    """Force an exact host algorithm on one disposable sshd connection."""

    def __init__(self, binary, f, algorithm, certificate=None):
        super().__init__(binary, f, None)
        self.algorithm = algorithm
        self.path = f.dir / (binary.name + "-" + algorithm)
        sshd = next(p for p in ("/usr/sbin/sshd", "/usr/bin/sshd") if os.access(p, os.X_OK))
        self.args = [sshd, "-i", "-e", "-f", "/dev/null", "-h", f.host]
        if certificate:
            self.args.extend(["-c", certificate])
            fp = subprocess.check_output(["ssh-keygen", "-lf", certificate], timeout=5).split()[1]
            require(self.fingerprint == fp, "OpenSSH certificate subject fingerprint")
        for option in (f"HostKeyAlgorithms={algorithm}", "UsePAM=no", "PasswordAuthentication=no",
                       "KbdInteractiveAuthentication=no", "AuthenticationMethods=publickey",
                       "PermitRootLogin=no", f"AllowUsers={f.user}", f"AuthorizedKeysFile={f.client}.pub",
                       "StrictModes=no", "PermitUserRC=no", "PermitUserEnvironment=no",
                       "DisableForwarding=yes", "UseDNS=no", "ForceCommand=/bin/false"):
            self.args.extend(["-o", option])

    @contextmanager
    def client(self, **options):
        with socket.socket() as listener, tempfile.TemporaryFile() as log:
            listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            listener.bind((self.f.address, self.f.port))
            listener.listen(1)
            listener.settimeout(5)
            with super().client(**options) as client, listener.accept()[0] as conn:
                listener.close()
                with subprocess.Popen(self.args, cwd=self.f.dir, stdin=conn, stdout=conn, stderr=log,
                                      env={"PATH": "/usr/sbin:/usr/bin:/bin", "LANG": "C"}) as server:
                    conn.close()
                    try:
                        yield client
                    except Exception:
                        log.seek(0)
                        print(log.read()[-1500:], file=sys.stderr)
                        raise
                    finally:
                        if server.poll() is None:
                            server.terminate()
                            server.wait(5)

    def ordinary(self):
        self.run(UNKNOWN, ask=0)
        self.run(answer=b"yes\n")
        require(self.path.read_bytes() == self.line, ("unexpected key record", self.algorithm))
        self.run(ask=0, tty=False)
        self.path.write_bytes(b"@revoked " + hashed(self.name) + b" " + self.key + b"\n")
        self.run(REVOKED)
        self.path.write_bytes(b"@cert-authority " + self.line)
        self.run(CONFLICT)
        data = padded(b"# before\n", 1048576 - len(self.line))
        self.path.write_bytes(data + b"\n")
        self.run(INVALID)
        self.path.write_bytes(data)
        self.run(answer=b"yes\n")
        require(self.path.read_bytes() == data + self.line, "generic record size at 1 MiB")

    def certified(self, ca, cert):
        self.run(CERTIFICATE)
        require(not self.path.exists(), "enrolled a certificate without a trusted authority")
        trust = b"@cert-authority " + hashed(self.name) + b" " + ca
        for data, error in ((self.line, CERTIFICATE), (b"* " + cert, CERTIFICATE),
                            (b"@cert-authority * " + self.other + b"\n", CERTIFICATE),
                            (trust, b""), (trust + b"@revoked * " + ca, REVOKED),
                            (b"@revoked " + self.line + trust, REVOKED),
                            (trust + b"@revoked * " + cert, REVOKED)):
            self.path.write_bytes(data)
            self.run(error)
            require(self.path.read_bytes() == data, "rewrote certificate policy")
        self.path.write_bytes(b"@cert-authority * " + ca)
        self.run(ask=0, tty=False)
        self.run(CERTIFICATE, host="wrong.test")


def algorithms(binary):
    count = 0
    with temporary_peer() as f:
        for kind, issuer, choices in (
                ("ed25519", "rsa", ("ssh-ed25519",)),
                ("ecdsa", "ed25519", ("ecdsa-sha2-nistp256",)),
                ("rsa", "ecdsa", ("rsa-sha2-512", "rsa-sha2-256"))):
            f.host = f.dir / kind
            host_key(f.dir, kind, kind)
            ca = host_key(f.dir, "ca-" + issuer, issuer)
            cert = host_certificate(f.dir, kind, issuer, principals="edge.test," + f.address)
            for name in choices:
                plain = AlgorithmEnrollment(binary, f, name)
                plain.ordinary()
                signed = AlgorithmEnrollment(binary, f, name + "-cert-v01@openssh.com",
                                             f.dir / (kind + "-cert.pub"))
                signed.certified(ca, cert)
                count += plain.count + signed.count
    return count


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flex-enroll-tests-") as directory, temporary_peer() as f:
        for pipeline in ("ir", "direct"):
            with ExitStack() as servers:
                binary = Path(directory) / pipeline
                subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/tests/enroll.flex",
                                "-o", binary], env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
                if shutil.which("readelf"):
                    headers = subprocess.check_output(["readelf", "-l", binary])
                    require(b"INTERP" not in headers and b"DYNAMIC" not in headers, "dynamic dependency")
                subprocess.run([binary], env={"PATH": ""}, timeout=10, check=True)
                cases = Enrollment(binary, f, servers)
                cases.answers()
                cases.bad_signature()
                cases.policy()
                cases.filesystem()
                cases.races()
                print(f"Passed {cases.count} OpenSSH host enrollment checks and native tests ({pipeline})")
            print(f"Passed {algorithms(binary)} forced host key and CA enrollment checks ({pipeline})")


if __name__ == "__main__":
    main()
