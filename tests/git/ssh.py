"""Disposable Git / OpenSSH interop. Only the fixture can run stock Git."""
import errno
import fcntl
import os
from pathlib import Path
import pty
import random
import select
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import termios
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/ssh"))
from agent import temporary_agent
from algorithms import CLASSIC, ZLIB, peer_algorithms, selections
from fixture import key, temporary_peer, trust
from hosts import host_key


def run(args, cwd, env, *, fails=False):
    p = subprocess.run(args, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                       capture_output=True, timeout=60)
    if p.returncode != (128 if fails else 0):
        raise AssertionError((args, p.returncode, p.stdout[:500], p.stderr[:2000]))
    return p.stderr if fails else p.stdout


class Repo:
    def __init__(self, binary, peer):
        self.binary = binary
        self.f = peer
        self.home = peer.dir / "home"
        self.ssh = self.home / ".ssh"
        self.ssh.mkdir(mode=0o700, parents=True)
        self.config = self.ssh / "config"
        self.known = self.ssh / "known_hosts"
        self.identity = self.ssh / "id_ed25519"
        self.identity.write_bytes(peer.client.read_bytes())
        self.identity.chmod(0o600)
        self.known.write_bytes(peer.known.read_bytes())
        self.config.write_text(f"Host target\n  HostName {peer.address}\n  Port {peer.port}\n"
                               f"  User {peer.user}\nHost *\n  BatchMode yes\n  ConnectTimeout 8\n")
        self.config.chmod(0o600)
        self.env = {"PATH": "", "HOME": str(self.home), "USER": "from-config",
                    "FLEXGIT_SSH_CONFIG": str(self.config),
                    "GIT_SSH": "/missing", "GIT_SSH_COMMAND": "/missing",
                    "GIT_AUTHOR_NAME": "Native Git", "GIT_AUTHOR_EMAIL": "test@example.invalid"}
        self.real = dict(self.env, PATH=os.defpath, GIT_CONFIG_NOSYSTEM="1", GIT_NO_LAZY_FETCH="1",
                         GIT_COMMITTER_NAME="Fixture", GIT_COMMITTER_EMAIL="fixture@example.invalid")
        self.seed = peer.dir / "seed"
        self.remote = peer.dir / "a'b! #tag; $(literal) \"quoted\".git"
        self.local = peer.dir / "clone"
        host = f"[{peer.address}]" if ":" in peer.address else peer.address
        self.uri = f"ssh://{peer.user}@{host}:{peer.port}{quote(str(self.remote))}"
        self.scp = f"target:{self.remote.name}"
        self.git(peer.dir, "init", "-q", "-b", "main", self.seed)
        self.commit("one")
        self.git(self.seed, "branch", "master")
        self.commit("two")
        self.git(self.seed, "tag", "-a", "sample", "-m", "annotated")
        self.git(peer.dir, "clone", "-q", "--bare", self.seed, self.remote)
        self.git(self.remote, "config", "uploadpack.allowFilter", "true")
        self.git(self.remote, "config", "uploadpack.allowAnySHA1InWant", "true")

    def git(self, cwd, *args):
        return run(["git", *args], cwd, self.real)

    def fg(self, *args, cwd=None, fails=False, env=None):
        return run([self.binary, *args], cwd or self.f.dir, env or self.env, fails=fails)

    def commit(self, msg):
        (self.seed / "file").write_text(msg + "\n")
        self.git(self.seed, "add", ".")
        self.git(self.seed, "commit", "-qm", msg)

    def command(self):
        # A stock restricted server independently parses the command.
        # Any relative path resolves within the disposable home.
        root = shlex.quote(str(self.f.dir))
        shell = shlex.quote(shutil.which("git-shell"))
        return (f"cd {root} && exec /usr/bin/env -i HOME={root} PATH={os.defpath} "
                f'GIT_CONFIG_NOSYSTEM=1 {shell} -c "$SSH_ORIGINAL_COMMAND"')

    def discovery(self):
        expected = self.git(self.f.dir, "ls-remote", self.remote)
        assert self.fg("ls-remote", self.uri) == expected
        assert self.fg("ls-remote", self.scp) == expected
        assert self.fg("ls-remote", f"{self.f.user}@target:{self.remote}") == expected
        empty = self.f.dir / "empty.git"
        self.git(self.f.dir, "init", "-q", "--bare", empty)
        assert not self.fg("ls-remote", "target:empty.git")
        saved = self.known.read_bytes()
        self.known.write_bytes(b"")
        assert b"host key verification" in self.fg("ls-remote", self.uri, fails=True)
        assert self.known.read_bytes() == b""
        trust(self.known, self.f.address, self.f.port, self.f.client.with_suffix(".pub"))
        assert b"host key verification" in self.fg("ls-remote", self.scp, fails=True)
        self.known.write_bytes(saved + b"@revoked " + saved)
        assert b"host key verification" in self.fg("ls-remote", self.scp, fails=True)
        self.known.write_bytes(saved)
        self.identity.chmod(0o644)
        assert b"authentication" in self.fg("ls-remote", self.scp, fails=True)
        self.identity.chmod(0o600)

    def credentials(self):
        expected = self.git(self.f.dir, "ls-remote", self.remote)
        # URL user and port override file defaults. A minimal client
        # environment can derive its local username from the effective UID.
        minimal = {"HOME": str(self.home), "PATH": "", "FLEXGIT_SSH_CONFIG": "none",
                   "FLEXGIT_SSH_IDENTITY": str(self.f.client),
                   "FLEXGIT_SSH_KNOWN_HOSTS": str(self.f.known)}
        assert self.fg("ls-remote", self.uri, env=minimal) == expected
        for name, value in (("CONFIG", "relative"), ("KNOWN_HOSTS", "known_hosts"),
                            ("IDENTITY", "key"), ("AUTH", "invalid")):
            self.fg("ls-remote", self.uri, env={**minimal, "FLEXGIT_SSH_" + name: value},
                    fails=True)
        wrong = self.ssh / "wrong"
        key(wrong)
        saved = self.config.read_text()
        self.config.write_text("Host target\n  Port 1\n  User wrong\n" + saved)
        override = self.uri.replace("@" + self.f.address, "@target")
        assert self.fg("ls-remote", override) == expected
        self.config.write_text(saved + f"  IdentityFile {wrong}\n  IdentityFile {self.identity}\n"
                               "  Compression yes\n  StrictHostKeyChecking ask\n")
        assert self.fg("ls-remote", self.scp) == expected
        self.config.write_text(saved + f"  IdentityFile {wrong}\n")
        assert b"authentication" in self.fg("ls-remote", self.scp, fails=True)
        # Only the disposable agent can authenticate here. Neither a socket
        # in the environment nor one in the config opts the user in.
        with temporary_agent(self.f.dir, {"PATH": os.defpath, "HOME": str(self.home)}) as (sock, _):
            run(["ssh-add", "-q", self.f.client], self.home,
                {"PATH": os.defpath, "HOME": str(self.home), "SSH_AUTH_SOCK": str(sock)})
            env = dict(self.env, SSH_AUTH_SOCK=str(sock))
            auth = dict(env, FLEXGIT_SSH_AUTH="agent")
            allow = saved + f"  IdentitiesOnly yes\n  IdentityFile {self.f.client}.pub\n"
            self.config.write_text(allow + f"  IdentityAgent {sock}\n")
            self.fg("ls-remote", self.scp, env=env, fails=True)
            assert self.fg("ls-remote", self.scp, env=auth) == expected
            self.config.write_text(allow + "  IdentityAgent none\n")
            self.fg("ls-remote", self.scp, env=auth, fails=True)
            self.config.write_text(saved + f"  IdentitiesOnly yes\n  IdentityFile {wrong}.pub\n")
            self.fg("ls-remote", self.scp, env=auth, fails=True)
            self.config.write_text(saved + "  IdentityAgent SSH_AUTH_SOCK\n")
            assert self.fg("ls-remote", self.scp, env=auth) == expected
        self.config.write_text(saved)

    def encrypted(self):
        locked = self.ssh / "locked"
        locked.write_bytes(self.identity.read_bytes())
        locked.chmod(0o600)
        answer = b"disposable test key"
        run(["ssh-keygen", "-q", "-p", "-P", "", "-N", answer.decode(),
             "-Z", "aes256-ctr", "-a", "2", "-f", locked], self.home, self.real)
        env = dict(self.env, FLEXGIT_SSH_IDENTITY=str(locked))
        saved = self.config.read_text()
        assert b"authentication" in self.fg("ls-remote", self.scp, env=env, fails=True)
        self.config.write_text(saved.replace("BatchMode yes", "BatchMode no"))
        master, slave = pty.openpty()

        def terminal():
            os.setsid()
            fcntl.ioctl(slave, termios.TIOCSCTTY, 0)

        try:
            initial = termios.tcgetattr(slave)
            with subprocess.Popen([self.binary, "ls-remote", self.scp], env=env, cwd=self.home,
                                  preexec_fn=terminal, pass_fds=(slave,), stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
                try:
                    prompt = b""
                    while b"Identity passphrase: " not in prompt:
                        assert select.select([master], [], [], 5)[0], (prompt, proc.poll())
                        prompt += os.read(master, 2048)
                    assert not termios.tcgetattr(slave)[3] & termios.ECHO
                    os.write(master, answer + b"\n")
                    out, err = proc.communicate(timeout=15)
                    assert proc.returncode == 0 and not err
                    assert out == self.git(self.f.dir, "ls-remote", self.remote)
                    assert termios.tcgetattr(slave) == initial
                finally:
                    if proc.poll() is None:
                        proc.kill()
        finally:
            self.config.write_text(saved)
            os.close(slave)
            os.close(master)

    def jump(self):
        expected = self.git(self.f.dir, "ls-remote", self.remote)
        saved = self.config.read_text()
        with temporary_peer() as hop, hop.server(forward_port=self.f.port):
            policy = (f"Host target\n  ProxyJump gateway\nHost gateway\n"
                      f"  HostName {hop.address}\n  Port {hop.port}\n  User {hop.user}\n"
                      f"  IdentityFile {hop.client}\n  UserKnownHostsFile {hop.known}\n")
            self.config.write_text(policy + saved)
            assert self.fg("ls-remote", self.scp) == expected
            for peer, known in ((hop, hop.known), (self.f, self.known)):
                previous = known.read_bytes()
                trust(known, peer.address, peer.port, peer.client.with_suffix(".pub"))
                assert b"host key verification" in self.fg("ls-remote", self.scp, fails=True)
                known.write_bytes(previous)
            # Invalid jumps must fail before attempting a direct connection.
            self.config.write_text(policy.replace("ProxyJump gateway", "ProxyJump target") + saved)
            self.fg("ls-remote", self.scp, fails=True)
        self.config.write_text(saved)

    def selection(self):
        root = self.f.dir
        # A nonempty directory is never a clone destination.
        original = (self.seed / "file").read_bytes()
        assert b"destination" in self.fg("clone", self.scp, self.seed, fails=True)
        assert (self.seed / "file").read_bytes() == original
        assert b"couldn't find" in self.fg("clone", "-b", "absent", self.uri, "absent", fails=True)
        self.fg("clone", "target:empty.git")
        assert not self.git(root / "empty", "for-each-ref")
        self.git(root, "clone", "-q", "--bare", self.seed, "source.git")
        clones = root / "bare-clones"
        clones.mkdir()
        self.fg("clone", "--bare", "target:source.git", cwd=clones)
        bare = clones / "source.git"
        assert self.git(bare, "symbolic-ref", "HEAD") == b"refs/heads/main\n"
        assert self.git(bare, "rev-parse", "master") == self.git(self.seed, "rev-parse", "master")
        self.git(bare, "fsck", "--full", "--strict")
        # A shallow source reports separate boundary packets after its refs.
        source = root / "short.git"
        self.git(root, "clone", "-q", "--bare", "--depth=1", self.seed.as_uri(), source)
        assert self.fg("ls-remote", "target:short.git") == self.git(root, "ls-remote", source)
        self.fg("clone", "target:short.git")
        assert self.git(root / "short", "rev-list", "--count", "HEAD") == b"1\n"
        self.git(root / "short", "fsck", "--full", "--strict")
        assert b"filter" in self.fg("clone", "--filter=blob:none", "target:source.git",
                                    root / "unfiltered", fails=True)
        single = root / "single"
        single.mkdir()
        self.fg("clone", "--single-branch", self.scp, single)
        assert self.git(single, "symbolic-ref", "HEAD") == b"refs/heads/main\n"
        assert self.git(single, "symbolic-ref", "refs/remotes/origin/HEAD") == b"refs/remotes/origin/main\n"
        assert self.git(single, "config", "remote.origin.fetch") == b"+refs/heads/main:refs/remotes/origin/main\n"
        assert not self.git(single, "branch", "-r", "--list", "origin/master")
        self.fg("fetch", cwd=single)
        assert not self.git(single, "branch", "-r", "--list", "origin/master")
        self.fg("fetch", "origin", "master", cwd=single)
        master = self.git(self.seed, "rev-parse", "master")
        assert self.git(single, "rev-parse", "origin/master") == master
        assert (single / ".git/FETCH_HEAD").read_bytes().split(b"\t", 1)[0] == master.strip()
        self.fg("fetch", "origin", master.strip().decode() + ":refs/remotes/raw/one", cwd=single)
        assert self.git(single, "rev-parse", "raw/one") == master
        for bad in ("main:refs/heads/../oops", "main:main", "main:bad.lock"):
            self.fg("fetch", "origin", bad, cwd=single, fails=True)
        # A local branch may fast-forward, but losing history requires
        # an explicit force. Even force cannot install a blob as a branch.
        self.fg("fetch", "origin", "master:topic", cwd=single)
        self.fg("fetch", "origin", "main:topic", cwd=single)
        main = self.git(single, "rev-parse", "main")
        assert self.git(single, "rev-parse", "topic") == main
        assert b"non-fast-forward" in self.fg("fetch", "origin", "master:topic", cwd=single, fails=True)
        assert self.git(single, "rev-parse", "topic") == main
        self.fg("fetch", "origin", "+master:topic", cwd=single)
        blob = self.git(single, "rev-parse", "main:file").strip().decode()
        assert b"non-commit" in self.fg("fetch", "origin", f"+{blob}:topic", cwd=single, fails=True)
        assert self.git(single, "rev-parse", "topic") == master
        self.git(single, "tag", "sample", "topic")
        self.fg("fetch", "origin", "sample", cwd=single)
        assert self.git(single, "rev-parse", "sample") == master
        self.fg("fetch", "origin", "sample:refs/tags/sample", cwd=single, fails=True)
        self.fg("fetch", "origin", "+sample:refs/tags/sample", cwd=single)
        assert self.git(single, "rev-parse", "sample") == self.git(self.seed, "rev-parse", "sample")
        self.git(single, "fsck", "--full", "--strict")
        self.fg("clone", "--single-branch", "-b", "master", self.uri, "older")
        assert (root / "older/file").read_bytes() == b"one\n"
        self.fg("clone", "--single-branch", "-b", "sample", self.scp, "tagged")
        tagged = root / "tagged"
        assert self.git(tagged, "rev-parse", "HEAD") == self.git(self.seed, "rev-parse", "sample^{}")
        assert not (tagged / ".git/HEAD").read_text().startswith("ref:")
        assert (tagged / "file").read_bytes() == b"two\n"
        self.git(tagged, "fsck", "--full", "--strict")

    def fetch(self):
        self.fg("clone", self.scp, self.local)
        assert self.git(self.local, "symbolic-ref", "HEAD") == b"refs/heads/main\n"
        assert self.git(self.local, "config", "remote.origin.url").decode().strip() == self.scp
        assert self.git(self.local, "rev-parse", "sample") == self.git(self.seed, "rev-parse", "sample")
        assert (self.local / "file").read_text() == "two\n"
        self.fg("fetch", cwd=self.local)
        assert self.fg("ls-remote", "origin", cwd=self.local) == self.git(self.f.dir, "ls-remote", self.remote)
        self.git(self.local, "fsck", "--full", "--strict")
        assert b"couldn't find" in self.fg("fetch", "origin", "absent", cwd=self.local, fails=True)

        # A local-only tip following a common have makes stock upload-pack
        # send an intermediate "ACK <oid> ready" in detailed mode.
        tree = self.git(self.local, "rev-parse", "HEAD^{tree}").strip().decode()
        local = self.git(self.local, "commit-tree", tree, "-p", "HEAD", "-m", "private").strip().decode()
        self.git(self.local, "branch", "private", local)
        # Cross multiple channel windows and force rekeys on incompressible data.
        data = random.Random(123).randbytes(2 * 1024 * 1024 + 17)
        (self.seed / "binary").write_bytes(data)
        self.commit("three")
        self.git(self.seed, "push", "-q", self.remote, "main")
        # A remote old ID absent locally cannot be treated as a new ref.
        assert b"non-fast-forward" in self.fg("push", "origin", "HEAD", cwd=self.local, fails=True)
        self.fg("fetch", "origin", "main:refs/remotes/mirror/main", cwd=self.local)
        tip = self.git(self.seed, "rev-parse", "main")
        assert self.git(self.local, "rev-parse", "mirror/main") == tip
        assert self.git(self.local, "rev-parse", "origin/main") == tip
        assert len((self.local / ".git/FETCH_HEAD").read_bytes().splitlines()) == 1
        assert self.git(self.local, "rev-parse", "HEAD") != tip
        self.fg("pull", cwd=self.local)
        assert (self.local / "binary").read_bytes() == data
        self.commit("four")
        self.git(self.seed, "push", "-q", self.remote, "main")
        self.fg("pull", self.uri, "main", cwd=self.local)
        assert (self.local / "file").read_text() == "four\n"
        self.git(self.local, "fsck", "--full", "--strict")
        assert not list((self.local / ".git/objects/pack").glob("tmp_*"))

    def partial(self):
        shallow = self.f.dir / "shallow"
        self.fg("clone", "--no-checkout", "--depth=1", self.uri, shallow)
        assert self.git(shallow, "rev-list", "--count", "HEAD") == b"1\n"
        assert self.git(shallow, "rev-parse", "HEAD") == self.git(self.seed, "rev-parse", "main")
        self.fg("fetch", "--deepen", "1", cwd=shallow)
        assert self.git(shallow, "rev-list", "--count", "HEAD") == b"2\n"
        self.fg("fetch", "--unshallow", cwd=shallow)
        assert not (shallow / ".git/shallow").exists()
        self.git(shallow, "fsck", "--full", "--strict")
        lazy = self.f.dir / "partial"
        self.fg("clone", "--no-checkout", "--filter=blob:none", self.scp, lazy)
        packs = lazy / ".git/objects/pack"
        assert any(packs.glob("*.promisor"))
        assert sum(p.stat().st_size for p in packs.glob("*.pack")) < 50000
        assert self.fg("cat-file", "-p", "HEAD:file", cwd=lazy) == (self.seed / "file").read_bytes()
        assert self.fg("cat-file", "-p", "HEAD:binary", cwd=lazy) == (self.seed / "binary").read_bytes()
        self.git(lazy, "fsck", "--full", "--strict")

    def push(self):
        data = random.Random(456).randbytes(3 * 1024 * 1024 + 97)
        (self.local / "sent").write_bytes(data)
        self.fg("add", "sent", cwd=self.local)
        self.fg("commit", "-m", "from Flexscript", cwd=self.local)
        tip = self.git(self.local, "rev-parse", "HEAD")
        self.fg("push", "origin", "HEAD", cwd=self.local)
        assert self.git(self.remote, "rev-parse", "main") == tip
        assert self.git(self.remote, "show", "main:sent") == data
        assert self.git(self.local, "rev-parse", "origin/main") == tip
        assert b"up-to-date" in self.fg("push", self.uri, "HEAD:main", cwd=self.local)
        self.fg("push", "origin", "HEAD:review", cwd=self.local)
        assert self.git(self.local, "rev-parse", "origin/review") == tip
        self.fg("push", "--delete", "origin", "HEAD:review", cwd=self.local, fails=True)
        for option in ("--dry-run", "--force-with-lease"):
            assert b"unsupported push option" in self.fg("push", option, "origin", "HEAD:pending",
                                                        cwd=self.local, fails=True)
        assert not self.git(self.remote, "branch", "--list", "pending")
        assert b"non-fast-forward" in self.fg("push", "origin", "HEAD~1:review",
                                              cwd=self.local, fails=True)
        assert self.git(self.remote, "rev-parse", "review") == tip
        self.fg("push", "--force", self.uri, "HEAD~1:review", cwd=self.local)
        assert self.git(self.remote, "rev-parse", "review") == self.git(self.seed, "rev-parse", "HEAD")
        self.fg("push", "--delete", "origin", "review", cwd=self.local)
        assert not self.git(self.remote, "branch", "--list", "review")
        assert not self.git(self.local, "branch", "-r", "--list", "origin/review")
        self.fg("push", "--delete", "origin", "review", cwd=self.local, fails=True)
        assert b"one refspec" in self.fg("push", "origin", "HEAD:a", "HEAD:b", cwd=self.local, fails=True)
        for bad in ("absent:main", "HEAD:bad.lock", "HEAD:../bad", "HEAD:two\nlines"):
            self.fg("push", "origin", bad, cwd=self.local, fails=True)
        # A nonzero hook produces a valid 'ng' reply even though the
        # receive-pack process itself can still exit with status zero.
        hook = self.remote / "hooks/pre-receive"
        hook.write_text("#!/bin/sh\nexit 1\n")
        hook.chmod(0o700)
        assert b"rejected" in self.fg("push", "origin", "HEAD:denied", cwd=self.local, fails=True)
        assert not self.git(self.remote, "branch", "--list", "denied")
        assert not self.git(self.local, "branch", "-r", "--list", "origin/denied")
        hook.unlink()
        empty = self.f.dir / "empty.git"
        self.fg("push", "target:empty.git", "HEAD:main", cwd=self.local)
        assert self.git(empty, "rev-parse", "main") == tip
        for repo in (self.local, self.remote, empty):
            self.git(repo, "fsck", "--full", "--strict")

    def scripted(self):
        root = self.f.dir
        oid = self.git(self.seed, "rev-parse", "master").strip()
        (root / "oid").write_bytes(oid)
        pack = subprocess.run(["git", "pack-objects", "--stdout", "--revs"], cwd=self.seed,
                              env=self.real, input=oid + b"\n", capture_output=True,
                              check=True, timeout=10).stdout
        (root / "small.pack").write_bytes(pack)
        peer = Path(__file__).with_name("ssh_peer.py").resolve()
        force = "exec " + shlex.join([sys.executable, "-I", str(peer), str(root)])
        with self.f.server(force=force):
            p = subprocess.run([self.binary, "ls-remote", "target:fragment"], env=self.env,
                               cwd=root, stdin=subprocess.DEVNULL, capture_output=True,
                               timeout=15, check=True)
            assert p.stdout == oid + b"\tHEAD\n" + oid + b"\trefs/heads/main\n"
            assert len(p.stderr) == 8192 and p.stderr.startswith(b"progress?[2J\n")
            for case in ("invalid", "short", "delimiter", "empty", "nonhex", "err", "bad-name",
                         "bad-oid", "bad-caps", "bad-head", "bad-format", "duplicate-refs",
                         "bad-boundary", "trailing", "signalled", "exit"):
                msg = self.fg("ls-remote", "target:" + case, fails=True)
                assert b"\x1b" not in msg
                if case == "exit":
                    assert b"status 17" in msg
                if case == "signalled":
                    assert b"exit status" in msg
            for case in ("bad-ack", "short-pack", "bad-checksum", "pack-exit",
                         "band-exit", "band-error", "band-invalid", "band-no-flush"):
                dst = root / ("clone-" + case)
                msg = self.fg("clone", "target:" + case, dst, fails=True)
                if case.endswith("-exit"):
                    assert b"status 19" in msg
                assert not self.git(dst, "for-each-ref")
                assert not list((dst / ".git/objects/pack").iterdir())
                assert not (dst / "file").exists()
            for case in ("raw", "band-good"):
                dst = root / ("clone-" + case)
                self.fg("clone", "target:" + case, dst)
                assert self.git(dst, "rev-parse", "main").strip() == oid
                self.git(dst, "fsck", "--full", "--strict")
            self.git(self.seed, "remote", "add", "synthetic", "target:missing")
            for case in ("no-status", "failed-unpack", "missing", "mismatch", "prefix",
                         "rejected", "duplicate", "no-flush", "extra", "exit"):
                self.git(self.seed, "remote", "set-url", "synthetic", "target:" + case)
                msg = self.fg("push", "synthetic", "master:test", cwd=self.seed, fails=True)
                if case == "exit":
                    assert b"status 23" in msg
                assert not self.git(self.seed, "branch", "-r", "--list", "synthetic/test")
            # Both directions exceed one window before the peer reads
            # stdin. A sender waiting only for send credit would deadlock.
            msg = self.fg("push", "target:busy", "HEAD:test", cwd=self.local, fails=True)
            assert msg.startswith(b"busy?\n") and b"rejected" in msg and len(msg) < 8300


def rekeyed_route(binary):
    # Clone and push the same incompressible object across two transports.
    # The gateway must retain its own classical, uncompressed policy while
    # the destination uses P-256, delayed compression and the newest KEX.
    method = peer_algorithms()[-1]
    with temporary_peer() as peer, temporary_peer() as hop:
        r = Repo(binary, peer)
        peer.host = peer.dir / "p256"
        host_key(peer.dir, peer.host.name, "ecdsa")
        trust(r.known, peer.address, peer.port, peer.host.with_suffix(".pub"))
        r.config.write_text(
            f"Host target\n  ProxyJump gateway\n  KexAlgorithms {method}\n"
            "  HostKeyAlgorithms ecdsa-sha2-nistp256\n  Compression yes\n"
            f"Host gateway\n  HostName {hop.address}\n  Port {hop.port}\n  User {hop.user}\n"
            f"  IdentityFile {hop.client}\n  UserKnownHostsFile {hop.known}\n"
            f"  KexAlgorithms {CLASSIC}\n  Compression no\n" + r.config.read_text())
        data = random.Random(789).randbytes(256 * 1024 + 19)
        (r.seed / "binary").write_bytes(data)
        r.commit("routed binary")
        options = ("LogLevel DEBUG2", "Compression yes")
        with peer.server(force=r.command(), limit="64K", options=options), \
                hop.server(peer.port, limit="64K", options=options):
            logs = [endpoint.dir / "sshd.log" for endpoint in (peer, hop)]
            for operation in ("clone", "push"):
                offsets = [log.stat().st_size for log in logs]
                if operation == "clone":
                    r.fg("clone", "target:seed", r.local)
                    assert (r.local / "binary").read_bytes() == data
                else:
                    r.fg("push", r.scp, "HEAD:transfer", cwd=r.local)
                    assert r.git(r.remote, "show", "refs/heads/transfer:binary") == data
                dest, gateway = [log.read_bytes()[start:] for log, start in zip(logs, offsets)]
                assert dest.count(b"Accepted publickey for ") == gateway.count(b"Accepted publickey for ") == 1
                selections(dest, method, ZLIB)
                selections(gateway, CLASSIC, "none")
        r.git(r.remote, "fsck", "--full", "--strict")


def certificates(binary):
    # Neither the raw client nor the raw host key is authorized here.
    with temporary_peer() as peer:
        r = Repo(binary, peer)
        host_ca = peer.dir / "host-ca"
        user_ca = peer.dir / "user-ca"
        key(host_ca)
        key(user_ca)
        run(["ssh-keygen", "-q", "-s", host_ca, "-h", "-n", peer.address, "-I", "test",
             peer.host.with_suffix(".pub")], peer.dir, r.real)
        allowed = peer.client.with_suffix(".pub")
        run(["ssh-keygen", "-q", "-s", user_ca, "-n", peer.user, "-I", "test", allowed],
            peer.dir, r.real)
        allowed.write_bytes(b"cert-authority " + user_ca.with_suffix(".pub").read_bytes())
        cert = peer.dir / "client-cert.pub"
        expected = r.git(peer.dir, "ls-remote", r.remote)
        algorithm = "HostKeyAlgorithms ssh-ed25519-cert-v01@openssh.com"
        config = r.config.read_text() + f"  {algorithm}\n"
        r.config.write_text(config + f"  CertificateFile {cert}\n")
        name = f"[{peer.address}]:{peer.port} ".encode()
        authority = name + host_ca.with_suffix(".pub").read_bytes()
        r.known.write_bytes(b"@cert-authority " + authority)
        with peer.server(force=r.command(), host_certificate=peer.dir / "host-cert.pub",
                         options=(algorithm,)):
            assert r.fg("ls-remote", r.scp) == expected
            r.config.write_text(config)
            (r.ssh / "id_ed25519-cert.pub").write_bytes(cert.read_bytes())
            assert r.fg("ls-remote", r.scp) == expected
            r.config.write_text(config + "  CertificateFile none\n")
            assert b"authentication" in r.fg("ls-remote", r.scp, fails=True)
            r.config.write_text(config)
            r.known.write_bytes(b"@cert-authority " + authority + b"@revoked " + authority)
            assert b"host key verification" in r.fg("ls-remote", r.scp, fails=True)


def ipv6(binary):
    try:
        with socket.socket(socket.AF_INET6) as sock:
            sock.bind(("::1", 0))
    except OSError as exc:
        if exc.errno not in (errno.EADDRNOTAVAIL, errno.EAFNOSUPPORT):
            raise
        print("IPv6 loopback unavailable, skipping live IPv6 check")
        return
    with temporary_peer(ipv6=True) as peer:
        r = Repo(binary, peer)
        expected = r.git(peer.dir, "ls-remote", r.remote)
        r.config.write_text(f"Host *\n  Port {peer.port}\n  User {peer.user}\n  BatchMode yes\n")
        with peer.server(force=r.command()):
            assert r.fg("ls-remote", r.uri) == expected
            assert r.fg("ls-remote", f"[::1]:{r.remote.name}") == expected


def exercise(binary):
    with temporary_peer() as peer:
        r = Repo(binary, peer)
        # Isolate intentional pre-authentication disconnects from subsequent
        # sessions. Recent OpenSSH versions accumulate source penalties.
        with peer.server(force=r.command()):
            r.discovery()
        with peer.server(force=r.command()):
            r.credentials()
        with peer.server(force=r.command()):
            r.encrypted()
        with peer.server(force=r.command()):
            r.jump()
        with peer.server(force=r.command(), limit="256K"):
            r.selection()
            r.fetch()
            r.partial()
            r.push()
        r.scripted()
    rekeyed_route(binary)
    certificates(binary)
    ipv6(binary)
    print(f"Git over SSH passed ({binary.name})", flush=True)


def main():
    if not __debug__:
        raise RuntimeError("Run these tests with assertions enabled")
    if len(sys.argv) > 1 and sys.argv[1] == "--binary":
        for name in sys.argv[2:]:
            exercise(Path(name).resolve())
        return
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flexgit-ssh-") as temp:
        for pipeline in ("direct", "ir"):
            binary = Path(temp) / f"flexgit-{pipeline}"
            unit = Path(temp) / f"unit-{pipeline}"
            for src, out in (("tests/git/ssh.flex", unit), ("tools/flexgit.flex", binary)):
                subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / src,
                                "-o", out], check=True, cwd=ROOT,
                               env=dict(os.environ, FLEXSCRIPT_LIB=str(ROOT / "libs")))
            subprocess.run([unit], check=True, cwd=temp, env={"PATH": ""})
            exercise(binary)


if __name__ == "__main__":
    main()
