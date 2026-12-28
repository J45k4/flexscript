"""Disposable, unprivileged, loopback-only OpenSSH peer for optional tests."""
from contextlib import contextmanager
import os
from pathlib import Path
import pwd
import shutil
import socket
import subprocess
import tempfile
import time


def key(path, password=""):
    subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", password,
                    "-C", "disposable", "-f", path], check=True, stdin=subprocess.DEVNULL)


def trust(path, host, port_number, pub):
    path.write_text(f"[{host}]:{port_number} " + pub.read_text())


class Fixture:
    def __init__(self, path, ipv6):
        self.dir = Path(path)
        self.user = pwd.getpwuid(os.getuid()).pw_name
        self.host = self.dir / "host"
        self.client = self.dir / "client"
        self.known = self.dir / "known_hosts"
        self.address = "::1" if ipv6 else "127.0.0.1"
        with socket.socket(socket.AF_INET6 if ipv6 else socket.AF_INET) as sock:
            sock.bind((self.address, 0))
            self.port = sock.getsockname()[1]
        key(self.host)
        key(self.client)
        trust(self.known, self.address, self.port, self.host.with_suffix(".pub"))

    @contextmanager
    def server(self, forward_port=None, limit="1G", force=None, *, allow_remote=False,
               host_certificate=None, options=()):
        # Never use a distribution wrapper that might start a system service.
        sshd = next((p for p in ("/usr/sbin/sshd", "/usr/bin/sshd")
                     if os.access(p, os.X_OK)), None)
        if not sshd or not shutil.which("ssh-keygen"):
            raise RuntimeError("OpenSSH server and client tools required for INTEROP=1")
        if os.getuid() == 0:
            raise RuntimeError("Run these isolated SSH tests as an unprivileged user")
        config = self.dir / "sshd_config"
        forwarding = "AllowTcpForwarding no"
        if forward_port:
            forwarding = f"AllowTcpForwarding local\nPermitOpen 127.0.0.1:{forward_port}"
        if allow_remote:
            local = f"127.0.0.1:{forward_port}" if forward_port else "none"
            forwarding = (f"AllowTcpForwarding yes\nPermitOpen {local}\n"
                          "PermitListen 127.0.0.1:*\nGatewayPorts no")
        config.write_text(f"""ListenAddress {self.address}
Port {self.port}
PidFile none
HostKey "{self.host}"
{f'HostCertificate "{host_certificate}"' if host_certificate else ""}
{os.linesep.join(options)}
AuthorizedKeysFile "{self.client}.pub"
AllowUsers {self.user}
UsePAM no
PasswordAuthentication no
KbdInteractiveAuthentication no
AuthenticationMethods publickey
PubkeyAuthentication yes
PermitRootLogin no
StrictModes no
PermitUserEnvironment no
PermitUserRC no
AllowAgentForwarding no
AllowStreamLocalForwarding no
X11Forwarding no
PrintMotd no
UseDNS no
RekeyLimit {limit}
{forwarding}
Subsystem sftp internal-sftp
LogLevel VERBOSE
{("ForceCommand " + force) if force else ""}
""")
        logfile = self.dir / "sshd.log"
        with logfile.open("wb") as errors, subprocess.Popen(
                [sshd, "-D", "-e", "-f", config], cwd=self.dir, stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL, stderr=errors,
                env={"PATH": "/usr/sbin:/usr/bin:/bin", "LANG": "C"}) as proc:
            try:
                for _ in range(250):
                    if proc.poll() is not None:
                        raise RuntimeError("sshd exited during startup")
                    if f"Server listening on {self.address} ".encode() in logfile.read_bytes():
                        break
                    time.sleep(.02)
                else:
                    raise TimeoutError("sshd startup")
                yield self
            except BaseException:
                print(logfile.read_text())
                raise
            finally:
                proc.terminate()
                try:
                    proc.wait(5)
                except subprocess.TimeoutExpired:
                    proc.kill()


@contextmanager
def temporary_peer(ipv6=False):
    with tempfile.TemporaryDirectory(prefix="flexscript-ssh-") as directory:
        yield Fixture(directory, ipv6)
