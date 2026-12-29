"""An independent CTAP2 authenticator speaking actual 64-byte HID reports."""
from hashlib import sha256
import hmac
import os
from pathlib import Path
import shlex
import socket
import struct
import subprocess
import sys
import tempfile

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec, utils
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

from hid import CID, CBOR, KEEPALIVE, frames, initialize
from reference import Credential, decode, ec_key, encode

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/ssh"))
from fixture import temporary_peer

if not __debug__:
    raise RuntimeError("Run FIDO integration tests without Python optimization")


def digest(data):
    return sha256(data).digest()


def receive(sock):
    packet = sock.recv(66)
    if not packet:
        return None
    assert len(packet) == 65 and packet[0] == 0
    cid, cmd, n = struct.unpack(">IBH", packet[1:8])
    assert (cid, cmd) == (CID, CBOR) and 1 <= n <= 7609
    data = packet[8:]
    seq = 0
    while len(data) < n:
        cont = sock.recv(66)
        assert len(cont) == 65 and cont[:6] == struct.pack(">BIB", 0, cid, seq)
        data += cont[6:]
        seq += 1
    assert not any(data[n:]), "non-zero HID padding"
    return data[:n]


class VirtualKey:
    def __init__(self, alg, mode="touch", version=2, fault=None, rp="app:test"):
        self.credential = Credential(alg)
        self.mode = mode
        self.version = version
        self.fault = fault
        self.rp = rp
        self.commands = []
        self.token = None
        self.ephemeral = None
        self.raw = None
        self.flags = 1 if mode == "touch" else 5
        self.counter = 1
        self.before_get = None

    def client_pin(self, req):
        assert self.mode == "pin" and req[1] == self.version
        if req[2] == 2:
            assert set(req) == {1, 2}
            self.ephemeral = ec.generate_private_key(ec.SECP256R1())
            return {1: ec_key(self.ephemeral, -25)}
        assert req[2] == (9 if self.version == 2 else 5)
        public = req[3]
        assert [public[i] for i in (1, 3, -1)] == [2, -25, 1]
        point = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), b"\x04" + public[-2] + public[-3])
        shared = self.ephemeral.exchange(ec.ECDH(), point)
        self.ephemeral = None
        self.permission = 0
        if self.version == 2:
            assert set(req) == {1, 2, 3, 6, 9, 10} and req[10] == self.rp and req[9] in (1, 2)
            self.permission = req[9]
            key = HKDF(algorithm=hashes.SHA256(), length=32, salt=bytes(32), info=b"CTAP2 AES key").derive(shared)
            iv, data = req[6][:16], req[6][16:]
        else:
            assert set(req) == {1, 2, 3, 6}
            key = digest(shared)
            iv, data = bytes(16), req[6]
        dec = Cipher(algorithms.AES(key), modes.CBC(iv)).decryptor()
        assert dec.update(data) + dec.finalize() == digest(b"417269")[:16]
        if self.fault == "invalid-pin":
            return b"\x31"
        self.token = os.urandom(16 * self.version)
        prefix = os.urandom(16) if self.version == 2 else b""
        enc = Cipher(algorithms.AES(key), modes.CBC(prefix or bytes(16))).encryptor()
        return {2: prefix + enc.update(self.token) + enc.finalize()}

    def check_options(self, req, op, client_hash):
        assert len(client_hash) == 32
        first = 8 if op == 1 else 6
        options = req.get(first - 1, {})
        assert options.get("uv", False) == (self.mode == "builtin")
        if op == 2:
            assert options.get("up") is True
        if self.mode == "pin":
            assert self.token and req[first + 1] == self.version and self.permission in (0, op)
            param = hmac.digest(self.token, client_hash, "sha256")[:16 * self.version]
            assert req[first] == param and "uv" not in options
            self.token = None
        else:
            assert first not in req and first + 1 not in req

    def make(self, req):
        self.check_options(req, 1, req[1])
        assert req[2]["id"] == self.rp
        if self.rp in ("app:test", "ssh:"):
            assert req[3]["id"] == b"account"
        else:
            assert len(req[3]["id"]) == 32
        assert req[4] == [{"type": "public-key", "alg": self.credential.alg}]
        if self.rp == "app:test":
            assert req[5] == [{"type": "public-key", "id": b"exclude"}]
        flags = self.flags | 64
        auth = self.credential.registration(self.rp, flags)
        if self.fault == "enrollment-rp":
            auth = self.credential.registration("other", flags)
        if self.fault == "none":
            return {1: "none", 2: auth, 3: {}}
        sig = self.credential.sign(auth + req[1])
        if self.fault == "self-sig":
            sig = sig[:-1] + bytes([sig[-1] ^ 1])
        return {1: "packed", 2: auth, 3: {"alg": self.credential.alg, "sig": sig}}

    def get(self, req):
        self.check_options(req, 2, req[2])
        if self.before_get:
            self.before_get()
        desc = {"type": "public-key", "id": self.credential.id}
        assert req[1] == self.rp and req[3] == [desc]
        if self.rp == "app:test":
            assert req[2] == digest(b"challenge")
        flags = {"missing-up": 4, "missing-uv": 1, "bad-backup": 13}.get(self.fault, self.flags)
        self.counter += 1
        count = 1 if self.fault == "old-counter" else self.counter
        auth = digest(b"other" if self.fault == "rp" else self.rp.encode()) + struct.pack(">BI", flags, count)
        if self.fault == "trailing":
            auth += b"\0"
        sig = self.credential.sign(auth + (bytes(32) if self.fault == "hash" else req[2]))
        if self.fault == "credential":
            desc["id"] = b"wrong"
        if self.fault == "sig":
            sig = sig[:-1] + bytes([sig[-1] ^ 1])
        response = {1: desc, 2: auth, 3: sig}
        if self.fault == "count":
            response[5] = 2
        if self.fault == "omit":
            del response[1]
        raw_sig = sig
        if self.credential.alg == -7 and self.fault != "sig":
            raw_sig = b"".join(v.to_bytes(32, "big") for v in utils.decode_dss_signature(sig))
        self.raw = raw_sig + auth[32:37] + bytes(3)
        return response

    def dispatch(self, wire):
        op = wire[0]
        self.commands.append(op)
        if op == 4:
            assert len(wire) == 1
            opts = {"clientPin": True, "uv": self.mode == "builtin", "pinUvAuthToken": self.version == 2,
                    "noMcGaPermissionsWithClientPin": self.fault == "restricted"}
            return {1: ["FIDO_2_1", "FIDO_2_0"], 3: bytes(16), 4: opts,
                    6: [self.version, 1] if self.version == 2 else [1], 12: self.fault == "change"}
        req = decode(wire[1:])
        if op == 6:
            return self.client_pin(req)
        if op == 1:
            return self.make(req)
        assert op == 2
        return self.get(req)

    def serve(self, sock):
        initialize(sock, noise=True)
        while True:
            wire = receive(sock)
            if wire is None:
                return
            result = self.dispatch(wire)
            reply = result if isinstance(result, bytes) else b"\0" + encode(result)
            for packet in frames(CID, KEEPALIVE, b"\x02"):
                sock.sendall(packet)
            for packet in frames(CID, CBOR, reply):
                sock.sendall(packet)

    def run(self, binary, op, *args, expected=0):
        host, client = socket.socketpair(type=socket.SOCK_SEQPACKET)
        with host, client:
            host.settimeout(10)
            cmd = [binary, str(client.fileno()), self.mode, "ed" if self.credential.alg == -8 else "ec", op, *args]
            with subprocess.Popen(cmd, pass_fds=(client.fileno(),), stdin=subprocess.DEVNULL,
                                  stderr=subprocess.PIPE, stdout=subprocess.PIPE, env={"PATH": ""}) as proc:
                client.close()
                try:
                    self.serve(host)
                    out, err = proc.communicate(timeout=10)
                except BaseException:
                    proc.kill()
                    print(op, self.fault, self.commands, proc.communicate(), file=sys.stderr)
                    raise
                assert proc.returncode == expected, (cmd, self.fault, self.commands, proc.returncode, err)
                return out


def enroll_assert(binary, alg):
    for mode, version in (("touch", 1), ("builtin", 2), ("pin", 1), ("pin", 2)):
        key = VirtualKey(alg, mode, version)
        out = key.run(binary, "assert", "rk")
        assert out == key.raw and key.commands == ([4, 6, 6, 1, 4, 6, 6, 2] if mode == "pin" else [1, 2])
    for fault in ("omit", "none", "count", "sig", "hash", "rp", "trailing", "missing-up", "missing-uv",
                  "credential", "old-counter", "bad-backup", "self-sig", "enrollment-rp", "invalid-pin"):
        mode = "pin" if fault == "invalid-pin" else "builtin"
        code = 0 if fault in ("omit", "none") else 10 if fault in ("self-sig", "enrollment-rp", "invalid-pin") else 20
        key = VirtualKey(alg, mode, fault=fault)
        out = key.run(binary, "assert", "no", expected=code)
        assert out == (b"" if code else key.raw)
        if fault == "invalid-pin":
            assert key.commands == [4, 6, 6], "unexpected PIN retry"
    for fault in ("change", "restricted"):
        key = VirtualKey(alg, "pin", fault=fault)
        assert not key.run(binary, "assert", "no", expected=10)
        assert key.commands == [4], "restricted authenticator received a PIN exchange"


def approvals(binary, alg):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        artifact = root / "release.bin"
        artifact.write_bytes(os.urandom(65539))
        for action in ("login", "release"):
            rp = "flex:" + action + ":prod"
            key = VirtualKey(alg, "builtin", rp=rp)
            path = root / action
            assert not key.run(binary, "enroll", rp, path)
            assert path.read_bytes() == key.credential.registration(rp)
            assert path.stat().st_mode & 0o777 == 0o600 and key.commands == [1, 2]
            key.run(binary, "enroll", rp, path, expected=40)
            assert key.commands == [1, 2], "existing identity enrollment reached device"
            args = ["alice"] if action == "login" else ["version-1", artifact]
            expected = b"alice" if action == "login" else sha256(artifact.read_bytes()).hexdigest().encode()
            assert key.run(binary, "approve", rp, path, *args) == expected + b"\n"
            key.fault = "sig"
            assert not key.run(binary, "approve", rp, path, *args, expected=42)
            key.fault = None
            before = len(key.commands)
            for other in (rp + ".other", "ssh:git", "flexos:grant"):
                assert not key.run(binary, "approve", other, path, *args, expected=42)
            link = root / (action + ".link")
            link.symlink_to(path)
            key.run(binary, "approve", rp, link, *args, expected=42)
            path.chmod(0o644)
            key.run(binary, "approve", rp, path, *args, expected=42)
            path.chmod(0o600)
            path.write_bytes(path.read_bytes()[:-1])
            key.run(binary, "approve", rp, path, *args, expected=42)
            assert len(key.commands) == before, "invalid record or RP reached key"
        # A valid-looking enrollment alone is insufficient. Verify possession.
        bad = VirtualKey(alg, "builtin", fault="sig", rp="flex:login:demo")
        keyfile = root / "rejected"
        bad.run(binary, "enroll", bad.rp, keyfile, expected=40)
        assert not keyfile.exists()


def openssh(binary, alg):
    with temporary_peer() as f:
        key = VirtualKey(alg, "pin", rp="ssh:")
        identity = f.dir / "sk"
        pub = key.run(binary, "create", identity)
        extracted = subprocess.check_output(["ssh-keygen", "-y", "-f", identity], stdin=subprocess.DEVNULL)
        assert pub.split() == extracted.split()
        f.client.with_suffix(".pub").write_bytes(b"verify-required " + pub)
        with f.server(force="printf signed"):
            out = key.run(binary, "ssh", identity, str(f.port), f.known, f.user)
            assert out == b"signed" and key.commands[-1] == 2


def native_git(binary, native, cli, key, root, identity, pub, git, env, tree, obj, body, changed):
    trusted = root / "trusted.pub"
    trusted.write_bytes(pub)

    def flex(*args, ok=True):
        run = subprocess.run([cli, "-C", root, *args], capture_output=True, env={**env, "PATH": ""},
                             stdin=subprocess.DEVNULL, timeout=10)
        assert run.returncode == (0 if ok else 128), (args, run)
        return run.stdout.strip().decode()

    def verify(rev, ok=True, uv=True):
        return flex("verify-commit", "--key", trusted, *(["--require-uv"] if uv else []), rev, ok=ok)

    def stock(*args, data=None):
        return subprocess.check_output(git + list(args), env=env, input=data, stderr=subprocess.PIPE).strip().decode()

    assert verify(obj) == obj
    verify(changed, ok=False)
    verify(tree, ok=False)
    start = body.index(b"gpgsig ")
    end = body.index(b"\n\n") + 1
    for modified in (body[:start] + body[start:end] + body[start:],
                     body[:start] + body[end:],
                     body.replace(b"-----BEGIN SSH", b"-----BEGIN BAD"),
                     body.replace(b"\n ", b"\n  ", 1)):
        invalid = stock("hash-object", "-t", "commit", "-w", "--stdin", data=modified)
        verify(invalid, ok=False)
    trusted.write_bytes(pub + pub)
    verify(obj, ok=False)
    other = VirtualKey(key.credential.alg, "touch", rp="ssh:git")
    other_path = root / "other"
    trusted.write_bytes(other.run(binary, "enroll", other.rp, other_path))
    verify(obj, ok=False)
    touched = other.run(native, "commit-tree", root, other_path, tree).strip().decode()
    assert verify(touched, uv=False) == touched
    verify(touched, ok=False)
    trusted.write_bytes(pub)
    stock("config", "user.name", "Test")
    stock("config", "user.email", "test@example.com")
    (root / "tracked").write_text("initial\n")
    stock("add", "tracked")
    for args in (["-S"], ["-S", "missing"], ["--sign-key=missing"], ["-Smissing"],
                 ["-S", "missing", "-S", "other"], ["--gpg-sign=unsupported"]):
        assert not flex("commit", "-m", "never unsigned", *args, ok=False)
        assert not flex("commit-tree", tree, "-m", "never unsigned", *args, ok=False)
    assert not (root / ".git" / stock("symbolic-ref", "HEAD")).exists()
    plumbing = key.run(native, "commit-tree", root, identity, tree).strip().decode()
    assert verify(plumbing) == plumbing
    stock("verify-commit", plumbing)
    message = "native signed\n\ngpgsig in the message stays untouched"
    created = key.run(native, "commit", root, identity, message).strip().decode()
    assert stock("rev-parse", "HEAD") == verify("HEAD") == created
    stock("verify-commit", created)
    assert stock("log", "-1", "--format=%B") == message
    (root / "tracked").write_text("staged\n")
    stock("add", "tracked")
    key.fault = "sig"
    assert not key.run(native, "commit", root, identity, "rejected", expected=7)
    assert stock("rev-parse", "HEAD") == created
    key.fault = None
    head_lock = root / ".git/HEAD.lock"
    branch_lock = root / ".git" / (stock("symbolic-ref", "HEAD") + ".lock")
    for lock in (head_lock, branch_lock):
        lock.write_bytes(b"other writer")
        assert not key.run(native, "commit", root, identity, "locked", expected=7)
        assert lock.read_bytes() == b"other writer"
        lock.unlink()
        assert not head_lock.exists() and not branch_lock.exists()
        assert stock("rev-parse", "HEAD") == created
    key.before_get = lambda: stock("update-ref", "HEAD", plumbing, created)
    assert not key.run(native, "commit", root, identity, "stale", expected=7)
    key.before_get = None
    assert stock("rev-parse", "HEAD") == plumbing
    advanced = key.run(native, "commit", root, identity, "second").strip().decode()
    assert stock("rev-parse", "HEAD^") == plumbing
    stock("verify-commit", advanced)
    stock("gc", "--quiet")
    assert verify("HEAD") == advanced
    stock("checkout", "--detach", "-q", advanced)
    (root / "tracked").write_text("detached\n")
    stock("add", "tracked")
    detached = key.run(native, "commit", root, identity, "detached").strip().decode()
    assert verify("HEAD") == detached and stock("rev-parse", "HEAD^") == advanced
    assert not head_lock.exists() and not branch_lock.exists()


def git_sign(binary, alg, native, cli, flexkey):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        key = VirtualKey(alg, "builtin", rp="ssh:git")
        identity = root / "git-key"
        pub = key.run(binary, "enroll", key.rp, identity)
        assert key.commands == [1, 2] and identity.stat().st_mode & 0o777 == 0o600
        assert pub == subprocess.check_output([flexkey, "public", identity], env={"PATH": ""})
        assert pub.split() == subprocess.check_output(["ssh-keygen", "-y", "-f", identity]).split()
        name = "test@example.com"
        allowed = root / "allowed"
        allowed.write_bytes(name.encode() + b' namespaces="git" ' + pub)
        env = {"HOME": tmp, "GIT_CONFIG_NOSYSTEM": "1", "PATH": "/usr/bin:/bin", "LC_ALL": "C"}
        git = ["git", "-C", tmp, "-c", "user.name=Test", "-c", "user.email=" + name,
               "-c", "gpg.format=ssh", "-c", "user.signingkey=" + str(identity),
               "-c", "gpg.ssh.allowedSignersFile=" + str(allowed)]
        subprocess.run(git + ["init", "-q"], env=env, check=True)
        tree = subprocess.check_output(git + ["mktree"], input=b"", env=env).decode().strip()
        # Git invokes the signing program itself. Only this test adapter
        # receives a socketpair in place of opening a USB device.
        host, client = socket.socketpair(type=socket.SOCK_SEQPACKET)
        with host, client:
            host.settimeout(12)
            adapter = root / "sign"
            args = [str(binary), str(client.fileno()), "builtin", "ed" if alg == -8 else "ec", "git", "-"]
            adapter.write_text("#!/bin/sh\nexec " + shlex.join(args) + ' "$@"\n')
            adapter.chmod(0o700)
            cmd = git + ["-c", "gpg.ssh.program=" + str(adapter), "commit-tree", "-S", tree, "-m", "signed"]
            with subprocess.Popen(cmd, pass_fds=(client.fileno(),), stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env) as proc:
                client.close()
                try:
                    key.serve(host)
                    out, err = proc.communicate(timeout=10)
                except BaseException:
                    proc.kill()
                    print("git", key.commands, proc.communicate(), file=sys.stderr)
                    raise
                assert proc.returncode == 0, (key.commands, err)
        obj = out.decode().strip()
        checked = subprocess.run(git + ["verify-commit", obj], capture_output=True, env=env)
        assert checked.returncode == 0 and name.encode() in checked.stderr, checked
        body = subprocess.check_output(git + ["cat-file", "commit", obj], env=env)
        assert b"gpgsig -----BEGIN SSH SIGNATURE-----" in body
        changed = subprocess.check_output(git + ["hash-object", "-t", "commit", "-w", "--stdin"],
                                          input=body.replace(b"signed\n", b"edited\n"), env=env)
        assert subprocess.run(git + ["verify-commit", changed.strip()], capture_output=True, env=env).returncode
        native_git(binary, native, cli, key, root, identity, pub, git, env, tree, obj, body, changed.strip().decode())
        # An existing output or another signature namespace must fail closed.
        msg = root / "message"
        msg.write_bytes(os.urandom(65539))
        existing = root / "message.sig"
        existing.write_bytes(b"keep")
        key.run(binary, "git", "-", "-Y", "sign", "-n", "git", "-f", identity, msg, expected=41)
        assert existing.read_bytes() == b"keep"
        before = len(key.commands)
        key.run(binary, "git", "-", "-Y", "sign", "-n", "file", "-f", identity, msg, expected=41)
        assert len(key.commands) == before


def main():
    os.environ["FLEXSCRIPT_LIB"] = str(ROOT / "libs")
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "peer"
        native = Path(tmp) / "native"
        cli = Path(tmp) / "flexgit"
        flexkey = Path(tmp) / "flexkey"
        for mode in ("direct", "ir"):
            subprocess.run([sys.argv[1], "--native-pipeline", mode, ROOT / "tests/fido/peer.flex",
                            "-o", binary], check=True)
            if os.getenv("INTEROP") == "1":
                for src, out in (("tests/fido/flexgit.flex", native), ("tools/flexgit.flex", cli),
                                 ("libs/fido/examples/keygen.flex", flexkey)):
                    subprocess.run([sys.argv[1], "--native-pipeline", mode, ROOT / src, "-o", out], check=True)
            for alg in (-7, -8):
                enroll_assert(binary, alg)
                approvals(binary, alg)
                if os.getenv("INTEROP") == "1":
                    openssh(binary, alg)
                    git_sign(binary, alg, native, cli, flexkey)
            extra = ", OpenSSH and Git" if os.getenv("INTEROP") == "1" else ""
            print(f"Virtual CTAP2, PIN 1/2, UV, touch, ES256, Ed25519 and approvals{extra} passed ({mode})")


if __name__ == "__main__":
    main()
