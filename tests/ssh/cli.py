"""Exercise the installed-style interface with empty PATH and disposable local peers."""
from contextlib import contextmanager
import fcntl
import os
import pty
import select
import socket
import termios
import time
from pathlib import Path
import subprocess
import sys
import tempfile

import sk
import tunnels
from interop import stop
from fixture import key, temporary_peer, trust

ROOT = Path(__file__).resolve().parents[2]
DATA = bytes(range(256)) * 2063 + b"\0end\xff"


def config(peer, name, identity=True):
    return (f"Host {name}\n  HostName {peer.address}\n  Port {peer.port}\n  User {peer.user}\n"
            f"  UserKnownHostsFile {peer.known}\n  ServerAliveInterval 1\n"
            + (f"  IdentityFile {peer.client}\n" if identity else ""))


class Client:
    def __init__(self, exe, peer, *, prefix=()):
        self.command = [*prefix, exe]
        self.peer = peer
        self.home = peer.dir / exe.name
        self.ssh = self.home / ".ssh"
        self.ssh.mkdir(parents=True, mode=0o700)
        self.env = {"PATH": "", "HOME": str(self.home), "USER": "local"}
        self.config = self.ssh / "config"
        self.config.write_text(config(peer, "box", False))
        self.key = self.ssh / "id_ed25519"
        self.key.write_bytes(peer.client.read_bytes())
        self.key.chmod(0o600)
        self.count = 0

    def run(self, *args, **kwargs):
        # A private HOME alone still loads the runner's /etc/ssh/ssh_config.
        # config.py exercises implicit user and system files in isolation.
        return self.raw_run("-F", self.config, *args, **kwargs)

    def raw_run(self, *args, data=b"", out=b"", err=b"", code=0, env=None):
        p = subprocess.run([*self.command, *args], input=data, capture_output=True, timeout=30,
                           env=self.env if env is None else env, cwd=self.home, start_new_session=True)
        if p.returncode != code or (out is not None and p.stdout != out) or (err is not None and p.stderr != err):
            raise AssertionError((str(args)[:256], p.returncode, len(p.stdout), p.stdout[:120], p.stderr[:512]))
        self.count += 1
        return p

    def options(self):
        self.raw_run("--help", out=None)
        self.raw_run("-V", out=b"flexssh SSH-2.0\n")
        self.run("-G", "--auth", "agent", "box", out=None)
        # A non-login action must not try to find an agent. An actual
        # login without a socket still fails before opening a connection.
        self.run("--auth", "agent", "box", "true", code=2, err=None)
        self.run("--auth", "agent", "box", "true", code=2, err=None,
                 env=dict(self.env, SSH_AUTH_SOCK=""))
        with open("/dev/full", "wb") as full:
            for args in (("-G", "-F", self.config, "box"), ("--help",), ("-V",)):
                p = subprocess.run([*self.command, *args], env=self.env, stdout=full,
                                   stdin=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=5)
                assert p.returncode == 255, (args, p)
                self.count += 1
        for fd in range(3):
            p = subprocess.run([*self.command, "-G", "-F", self.config, "box"], env=self.env,
                               preexec_fn=lambda: os.close(fd), stdin=subprocess.DEVNULL,
                               capture_output=True, timeout=5)
            assert p.returncode == 255, (fd, p)
            self.count += 1
        p = self.run("-G", "-p2431", "-l", "override", "-oConnectTimeout=1m5s",
                     "-oServerAliveCountMax=9", "-J", "gateway", "ignored@box", out=None)
        fields = dict(line.split(" ", 1) for line in p.stdout.decode().splitlines())
        assert fields == {"hostname": self.peer.address, "port": "2431", "user": "override",
                          "connecttimeout": "65", "batchmode": "no", "stricthostkeychecking": "ask",
                          "userknownhostsfile": str(self.peer.known), "serveraliveinterval": "1",
                          "serveralivecountmax": "9", "proxyjump": "gateway", "identityfile": str(self.key),
                          "controlmaster": "no", "controlpersist": "no", "requesttty": "auto",
                          "compression": "no", "identitiesonly": "no",
                          "kexalgorithms": "mlkem768x25519-sha256,curve25519-sha256",
                          "hostkeyalgorithms": "ssh-ed25519-cert-v01@openssh.com,"
                          "ecdsa-sha2-nistp256-cert-v01@openssh.com,rsa-sha2-512-cert-v01@openssh.com,"
                          "rsa-sha2-256-cert-v01@openssh.com,ssh-ed25519,ecdsa-sha2-nistp256,"
                          "rsa-sha2-512,rsa-sha2-256"}, fields
        p = self.run("-GC", "-oCompression=no", "-oControlMaster=auto",
                     "-oControlPersist=1m30s", "-oIdentityAgent=none", "-oIdentitiesOnly=yes",
                     "-oRequestTTY=force", "-oCertificateFile=~/.ssh/cert.pub", "-S~/.ssh/%h-%p",
                     "-oKexAlgorithms=curve25519-sha256", "-oHostKeyAlgorithms=ssh-ed25519", "box", out=None)
        fields = dict(line.split(" ", 1) for line in p.stdout.decode().splitlines())
        assert {"compression": "yes", "controlmaster": "auto", "controlpersist": "90",
                "requesttty": "force", "identityagent": "none", "identitiesonly": "yes",
                "controlpath": str(self.ssh / f"{self.peer.address}-{self.peer.port}"),
                "certificatefile": str(self.ssh / "cert.pub"), "kexalgorithms": "curve25519-sha256",
                "hostkeyalgorithms": "ssh-ed25519"}.items() <= fields.items(), fields
        self.run("-S", self.home / "missing", "box", code=255, err=None)
        # These must fail before network I/O, even on a working alias.
        self.raw_run("-F", self.home / "missing", "box", code=2, err=None)
        for args in (("-oStrictHostKeyChecking=no",), ("-oProxyCommand=echo",), ("-oBadOption=yes",),
                     ("-p0",), ("-p65536",), ("-D", "0.0.0.0:0"),
                     ("-L", "127.0.0.1:99:host:0"), ("-R", "9:[::1:22"), ("-N",),
                     ("-M",), ("-O", "exit"), ("--pin",),
                     ("--get",), ("--put", "--get"), ("--pipeline", "17"), ("--resume",),
                     ("--auth", "other"), ("-J", "bad,,hop"), ("-J", "box")):
            self.run(*args, "box", code=2, err=None)
        self.run("box", "z" * 32769, code=2, err=None)
        self.run("box", "x" * 32767, "y", code=2, err=None)
        self.run("-G", "box", "command", code=2, err=None)
        self.raw_run("-Fnone", "-G", "-oBatchMode=yes", "-oIdentityFile=none", "[::1]", out=None)
        # A malformed form must not become command text on the configured
        # host or authenticate before rejecting its action.
        self.raw_run("box", "22", code=2, err=None)
        self.raw_run("box", "22", "known", code=2, err=None)
        for port, identity, action in (
                ("0", "key", ("exec", "greet")), ("65536", "key", ("exec", "greet")),
                ("bad", "protected", ("exec", "greet")), ("22", "keey", ("exec", "greet")),
                ("22", "key", ()), ("22", "agent", ("pub",)), ("22", "key", ("exec",)),
                ("22", "key", ("get", "one")), ("22", "key", ("exce", "greet"))):
            self.raw_run("box", port, "known", "local", identity, "file", *action, code=2, err=None)
        self.config.chmod(0o666)
        try:
            self.run("-G", "box", code=2, err=None)
        finally:
            self.config.chmod(0o600)

    @contextmanager
    def process(self, *args, **kw):
        with subprocess.Popen([*self.command, "-F", self.config, *args], env=self.env, cwd=self.home, bufsize=0,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, **kw) as proc:
            try:
                yield proc
            finally:
                stop(proc)

    def prompt(self, args, marker, answer, expected, code=0):
        master, slave = pty.openpty()
        try:
            initial = termios.tcgetattr(slave)

            def terminal():
                os.setsid()
                fcntl.ioctl(slave, termios.TIOCSCTTY, 0)

            with self.process(*args, preexec_fn=terminal, pass_fds=(slave,)) as p:
                seen = bytearray()
                while marker not in seen:
                    if not select.select([master], [], [], 5)[0]:
                        raise AssertionError((marker, seen, p.poll(), p.stderr.read() if p.poll() is not None else ""))
                    seen += os.read(master, 2048)
                assert not termios.tcgetattr(slave)[3] & termios.ECHO
                os.write(master, answer + b"\n")
                out, err = p.communicate(b"redirected\n", timeout=15)
                assert p.returncode == code and out == expected, (out[:80], err, p.returncode)
                assert termios.tcgetattr(slave) == initial
                while select.select([master], [], [], 0)[0]:
                    seen += os.read(master, 2048)
                if marker.startswith(b"Identity"):
                    assert answer not in seen and answer not in err
                self.count += 1
        finally:
            os.close(slave)
            os.close(master)

    def prompts(self):
        known = self.ssh / "new_hosts"
        opt = f"-oUserKnownHostsFile={known}"
        self.run("-oBatchMode=yes", opt, "box", "true", data=b"yes\n", code=255, err=None)
        self.run(opt, "box", "true", data=b"yes\n", code=255, err=None)
        assert not known.exists()
        self.prompt([opt, "box", "cat"], b"Type 'yes' to accept (yes/no)", b"yes", b"redirected\n")
        assert known.read_bytes().split()[:3] == self.peer.known.read_bytes().split()[:3]
        self.run("-oBatchMode=yes", opt, "box", "true")
        path = self.home / "protected"
        path.write_bytes(self.key.read_bytes())
        path.chmod(0o600)
        subprocess.run(["ssh-keygen", "-q", "-p", "-N", "fixture", "-P", "", "-a", "4", "-f", path],
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, check=True)
        self.run("-i", path, "-oBatchMode=yes", "box", "true", data=b"fixture\n", code=255, err=None)
        self.prompt(["-i", path, "box", "cat"], b"Identity passphrase:", b"fixture", b"redirected\n")
        self.prompt(["-i", path, "box", "true"], b"Identity passphrase:", b"wrong-secret", b"", 255)
        # An encrypted software key cannot authorize an SK offer or trigger
        # a passphrase request for a security-key identity.
        self.no_prompt(["--auth", "sk", "-i", path, "box", "true"])

    def no_prompt(self, args):
        master, slave = pty.openpty()
        try:
            def terminal():
                os.setsid()
                fcntl.ioctl(slave, termios.TIOCSCTTY, 0)

            with self.process(*args, preexec_fn=terminal, pass_fds=(slave,)) as p:
                out, err = p.communicate(timeout=6)
                assert p.returncode == 255 and not out and b"Login failed" in err, (p.returncode, out, err)
                assert not select.select([master], [], [], 0)[0]
                self.count += 1
        finally:
            os.close(slave)
            os.close(master)

    def security_key_prompts(self, kind):
        # A refused unsigned offer must not prompt. After acceptance decrypt
        # the file, then fail at the explicit absent device without probing
        # any real authenticator.
        authorized = self.peer.client.with_suffix(".pub")
        previous = authorized.read_bytes()
        blob = sk.public(kind)
        path = sk.put(self.home / "identity-sk", sk.armor(sk.record(blob)))
        sk.keygen(self.home, "-p", "-a", "1", "-Z", "aes256-ctr", "-P", "",
                  "-N", "fixture", "-f", path)
        args = ["--auth", "sk", "--device", self.home / "absent", "-i", path, "box", "true"]
        self.no_prompt(args)
        try:
            authorized.write_bytes(sk.line(kind, blob))
            self.prompt(args, b"Identity passphrase:", b"fixture", b"", 255)
            self.no_prompt(["-oBatchMode=yes", *args])
        finally:
            authorized.write_bytes(previous)

    def agent(self):
        sock = self.home / "agent"
        env = dict(self.env, PATH=os.defpath, SSH_AUTH_SOCK=str(sock), SSH_ASKPASS_REQUIRE="never")
        with subprocess.Popen(["ssh-agent", "-D", "-a", sock], env=env, stdin=subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True) as agent:
            try:
                for _ in range(250):
                    if sock.is_socket():
                        break
                    time.sleep(.02)
                subprocess.run(["ssh-add", "-q", self.peer.client], env=env, check=True, timeout=5,
                               stdin=subprocess.DEVNULL)
                self.run("--agent", sock, "box", "printf signed", out=b"signed")
                self.run("--auth", "agent", "-i", self.peer.client.with_suffix(".pub"), "box", "cat",
                         env=dict(self.env, SSH_AUTH_SOCK=str(sock)), data=b"agent", out=b"agent")
                good = self.peer.client.with_suffix(".pub")
                other = self.home / "other.pub"
                self.run("--agent", sock, "-i", "missing.pub", "-i", good, "box", "true")
                for option in ("IdentityFile=none", f"IdentityFile={other}"):
                    failed = self.run("--agent", sock, "-o", option, "box", "true", code=255, err=None)
                    assert b"Login failed" in failed.stderr, failed.stderr
                original = self.config.read_text()
                try:
                    self.config.write_text(original + f"  IdentityFile {other}\n")
                    failed = self.run("--agent", sock, "box", "true", code=255, err=None)
                    assert b"Login failed" in failed.stderr, failed.stderr
                    self.config.write_text(original + f"  IdentityFile {other}\n  IdentityFile {good}\n")
                    self.run("--agent", sock, "box", "true")
                finally:
                    self.config.write_text(original)
            finally:
                stop(agent)

    def sharing(self):
        sock = self.ssh / "master"
        args = ("-S", sock)
        self.run(*args, "box", "true", code=255, err=None)
        with self.process("-TMN", *args, "box") as p:
            for _ in range(250):
                if sock.is_socket() or p.poll() is not None:
                    break
                time.sleep(.02)
            assert sock.is_socket(), p.poll()
            self.run(*args, "-TOcheck", "--auth", "agent", "box", err=b"Master running\n")
            self.run(*args, "-lwrong-user", "box", "true", code=255, err=None)
            self.run(*args, "--auth", "agent", "-i", "no-new-login", "box", "cat; printf side >&2; exit 19",
                     data=DATA, out=DATA, code=19, err=b"side")
            self.run(*args, "-O", "exit", "box")
            assert p.wait(8) == 0 and not p.stdout.read() and not p.stderr.read()
        assert not sock.exists()
        self.run(*args, "-O", "check", "box", code=255, err=None)

    def files(self):
        src, dst, copy = (self.home / name for name in ("source tree", "remote", "download"))
        (src / "sub").mkdir(parents=True)
        (src / "sub" / "data file").write_bytes(DATA)
        (src / "empty").mkdir()
        self.run("--put", "-Tr", "--pipeline", "16", "box", src, dst)
        assert (dst / "sub" / "data file").read_bytes() == DATA
        self.run("--get", "--recursive", "--pipeline", "3", "box", dst, copy)
        assert (copy / "empty").is_dir() and (copy / "sub" / "data file").read_bytes() == DATA
        remote = dst / "sub" / "data file"
        local = copy / "sub" / "data file"
        remote.write_bytes(DATA[:65537])
        self.run("--put", "--resume", "box", local, remote)
        assert remote.read_bytes() == DATA
        local.write_bytes(DATA[:17])
        self.run("--get", "--resume", "box", remote, local)
        assert local.read_bytes() == DATA
        local.write_bytes(b"bad")
        self.run("--get", "--resume", "box", remote, local, code=255, err=None)
        assert local.read_bytes() == b"bad"

    def forwards(self, listener):
        def port(p, name):
            assert select.select([p.stderr], [], [], 8)[0], p.poll()
            line = p.stderr.readline()
            assert line.startswith(name + b" listening on 127.0.0.1:"), (line, p.poll())
            return int(line.split(b":")[-1])

        target = listener.getsockname()[1]
        spec = f"0:127.0.0.1:{target}"
        with self.process("-TNL", spec, "-D0", "-R", spec, "box") as p:
            local, socks, remote = (port(p, name) for name in (b"Local", b"SOCKS5", b"Remote"))
            for which in (local, remote, socks, local):
                with tunnels.connect(which) as src:
                    if which == socks:
                        tunnels.negotiate(src)
                        src.sendall(tunnels.request(target))
                        tunnels.reply(src, 0)
                    with tunnels.accept(listener) as dest:
                        tunnels.exchange(src, dest, b"through ssh", b"back")
            p.terminate()
            assert p.wait(10) == 0, p.stderr.read()
            assert not p.stdout.read()
            self.count += 1
        with self.process("-L", spec, "box", "printf ready; cat; exit 13") as p:
            local = port(p, b"Local")
            assert select.select([p.stdout], [], [], 8)[0] and p.stdout.read(5) == b"ready"
            with tunnels.connect(local) as src, tunnels.accept(listener) as dest:
                tunnels.exchange(src, dest, b"active", b"hello")
            data, err = p.communicate(b"session", timeout=10)
            assert p.returncode == 13 and data == b"session" and not err, (p.returncode, data, err)
            self.count += 1

    def basic(self):
        f = self.peer
        direct = ("-F", "none", "-o", f"UserKnownHostsFile={f.known}", "-p", str(f.port),
                  "-i", f.client, f"{f.user}@{f.address}")
        self.raw_run(*direct, "printf", "hello", out=b"hello", env={"PATH": ""})
        self.run("--", "box", "printf", "%s", "old", "key", out=b"oldkey")
        self.run("box", "cat; printf side >&2; exit 17", data=DATA, out=DATA, err=b"side", code=17)
        p = self.run("-vT", "--", "box", "printf", "yes", out=b"yes", err=None)
        fp = subprocess.check_output(["ssh-keygen", "-lf", f.host.with_suffix(".pub")]).split()[1]
        assert fp in p.stderr and b"Ciphers tx " in p.stderr and b" rx " in p.stderr
        self.run("-t", "box", "test -t 1 && printf pty", out=b"pty")
        # A nonmatching identity is offered unsigned before the matching one.
        other = self.home / "other"
        key(other)
        self.run("-i", other, "-i", self.key, "box", "true")
        self.run("-i", other, "box", "true", code=255, err=None)
        self.run("-oBatchMode=yes", "--auth", "password", "box", "true", code=255, err=None)

    def jump(self, hop):
        f = self.peer
        self.config.write_text(config(f, "box") + config(hop, "gateway"))
        via = ("-oBatchMode=yes", "-J", f"{hop.user}@gateway:{hop.port}", "box")
        self.run(*via, "cat; exit 21", data=DATA, out=DATA, code=21)
        self.config.write_text(config(f, "box") + "  ProxyJump gateway\n" + config(hop, "gateway"))
        p = self.run("-v", "box", "printf nested", out=b"nested", err=None)
        assert p.stderr.count(b" ED25519 SHA256:") == 2 and b"Jump host " in p.stderr
        # A shared master opens one gateway connection for all commands.
        # SFTP uses a fresh one. Count both logins to catch a silent direct
        # connection even though this fixture's destination is reachable.
        log = hop.dir / "sshd.log"
        before = log.read_bytes().count(b"Accepted publickey for ")
        self.sharing()
        assert log.read_bytes().count(b"Accepted publickey for ") == before + 1
        source, target = self.home / "jump-source", self.home / "jump-copy"
        source.write_bytes(DATA)
        target.write_bytes(DATA[:65537])
        self.run("--get", "--resume", "--pipeline", "8", "box", source, target)
        assert target.read_bytes() == DATA
        assert log.read_bytes().count(b"Accepted publickey for ") == before + 2
        for peer, other in ((f, hop), (hop, f)):
            original = peer.known.read_bytes()
            trust(peer.known, peer.address, peer.port, other.host.with_suffix(".pub"))
            try:
                p = self.run(*via, "printf forbidden", code=255, err=None)
                assert b"host key changed" in p.stderr, p.stderr
            finally:
                peer.known.write_bytes(original)
        self.config.write_text(config(f, "box", False))

    def exercise(self, listener, hop, arm=False):
        # Isolate groups of deliberate failures so OpenSSH's accumulated
        # per-source penalties can't make a later rejection look successful.
        f = self.peer
        port = listener.getsockname()[1]
        with f.server(port, limit="128K", allow_remote=True):
            if arm:
                self.raw_run("-F", "none", f"-oUserKnownHostsFile={f.known}",
                             "-i", f.client, "-p", str(f.port), f"{f.user}@{f.address}",
                             "printf out; printf err >&2; exit 23", code=23, out=b"out", err=b"err")
            self.options()
            self.basic()
            self.prompts()
        for kind in (sk.ED, sk.EC):
            with f.server():
                self.security_key_prompts(kind)
        with f.server():
            self.agent()
        with f.server(port, limit="128K", allow_remote=True), hop.server(f.port, limit="128K"):
            self.sharing()
            self.files()
            self.forwards(listener)
            self.jump(hop)


def main(compiler):
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    # Each pipeline runs deliberate trust and authentication failures.
    # Keep OpenSSH's per-source penalty state local to a single run.
    with tempfile.TemporaryDirectory() as work:
        for pipeline in ("ir", "direct"):
            with temporary_peer() as f, temporary_peer() as hop, socket.create_server(("127.0.0.1", 0)) as listener:
                listener.settimeout(10)
                exe = Path(work) / pipeline
                subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/examples/client.flex",
                                "-o", exe], env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
                client = Client(exe, f)
                client.exercise(listener, hop)
                print(f"Passed {client.count} flexssh CLI checks ({pipeline})", flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
