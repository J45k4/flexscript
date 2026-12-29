"""Disposable OpenSSH file, certificate, agent and MFA interoperability."""
import base64
from contextlib import contextmanager, ExitStack
import hashlib
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time

from cli import Client
from fixture import temporary_peer
from interop import stop
import mfa


ROOT = Path(__file__).resolve().parents[2]
OPENSSH = {"PATH": "/usr/sbin:/usr/bin:/bin", "LANG": "C", "SSH_ASKPASS_REQUIRE": "never"}
KINDS = {"ed25519": 1, "ecdsa": 2, "rsa": 3}
NAMES = (b"", b"ssh-ed25519", b"ecdsa-sha2-nistp256", b"rsa-sha2-512", b"rsa-sha2-256")
MESSAGE = b"OpenSSH identity interop"
PASSWORD = b"fixture passphrase"
DATA = b"native identity\0test\xff\n"


def keygen(*args):
    subprocess.run(["ssh-keygen", "-q", *args], env=OPENSSH, stdin=subprocess.DEVNULL,
                   stdout=subprocess.DEVNULL, check=True, timeout=40)


def generate(path, kind, bits=None):
    args = ["-t", kind, "-N", "", "-C", "temporary", "-f", path]
    if bits:
        args += ["-b", str(bits)]
    keygen(*args)
    return path


def protected(path):
    target = path.with_name(path.name + "-locked")
    target.write_bytes(path.read_bytes())
    target.chmod(0o600)
    keygen("-p", "-P", "", "-N", PASSWORD.decode(), "-Z", "aes256-ctr", "-a", "2", "-f", target)
    return target


def certificate(path, ca, user, *, host=False):
    keygen("-s", ca, "-I", "disposable", "-n", user, *(["-h"] if host else []),
           path.with_suffix(".pub"))
    return path.with_name(path.name + "-cert.pub")


def public(path):
    return base64.b64decode(path.read_bytes().split()[1], validate=True)


def field(data, off=0):
    size = int.from_bytes(data[off:off+4], "big")
    end = off + 4 + size
    assert 0 <= off < end <= len(data)
    return data[off+4:end], end


def armored(raw):
    return (b"-----BEGIN OPENSSH PRIVATE KEY-----\n" + base64.encodebytes(raw)
            + b"-----END OPENSSH PRIVATE KEY-----\n")


def native_signature(exe, path, which, password=b"", *, valid=True):
    result = subprocess.run([exe, str(which), path], input=password, env={"PATH": ""},
                            capture_output=True, timeout=30, check=True)
    assert not result.stderr
    if not valid:
        assert not result.stdout, (path.name, which, "unexpected signature")
        return None
    name, end = field(result.stdout)
    sig, end = field(result.stdout, end)
    assert name == NAMES[which] and end == len(result.stdout) and sig
    return sig


def check_rsa(path, which, signature):
    # Independent RFC 8017 public operation on the complete fixed-width
    # output. Check all FF bytes, the explicit NULL, DER and digest.
    blob = public(path.with_suffix(".pub"))
    alg, at = field(blob)
    e, at = field(blob, at)
    modulus, at = field(blob, at)
    assert alg == b"ssh-rsa" and at == len(blob)
    n = int.from_bytes(modulus, "big")
    size = (n.bit_length() + 7) // 8
    assert len(signature) == size and int.from_bytes(signature, "big") < n
    em = pow(int.from_bytes(signature, "big"), int.from_bytes(e, "big"), n).to_bytes(size, "big")
    if which == 3:
        tail = bytes.fromhex("3051300d060960864801650304020305000440") + hashlib.sha512(MESSAGE).digest()
    else:
        tail = bytes.fromhex("3031300d060960864801650304020105000420") + hashlib.sha256(MESSAGE).digest()
    assert em == b"\0\1" + b"\xff" * (size - len(tail) - 3) + b"\0" + tail


def mutations(exe, path, which):
    raw = base64.b64decode(b"".join(path.read_bytes().splitlines()[1:-1]), validate=True)
    pub, at = field(raw, 39)
    priv, end = field(raw, at)
    assert end == len(raw) and priv[:4] == priv[4:8]
    parts = []
    pos = 8
    for _ in range(8 if which == 3 else 5):
        data, pos = field(priv, pos)
        parts.append(data)
    assert parts[-1] == b"temporary"
    bad = path.parent / "mutated"

    def reject(record):
        bad.write_bytes(armored(record))
        bad.chmod(0o600)
        native_signature(exe, bad, which, valid=False)

    reject(raw[:-1])
    reject(raw + b"\0")
    reject(raw[:35] + mfa.word(2) + raw[39:])
    reject(raw[:39] + mfa.field(pub[:-1] + bytes([pub[-1] ^ 1])) + raw[at:])
    reject(raw[:at] + mfa.field(b"\xff" + priv[1:4] + b"\0" + priv[5:]))
    # Alter every private component, including qInv and both factors.
    # Restore a correct section length and fresh padding for each case.
    for i, original in enumerate(parts):
        middle = len(original) // 2
        replacements = [original[:middle] + bytes([original[middle] ^ 1]) + original[middle+1:]]
        if i == len(parts) - 1:
            replacements = [b"bad\0comment"]
        elif i == 3 or (which == 3 and i > 0):
            replacements += [b"", b"\0", b"\x80", b"\0" + original]
        for value in replacements:
            fields = [*parts[:i], value, *parts[i+1:]]
            private = priv[:8] + b"".join(map(mfa.field, fields))
            private += bytes(range(1, (-len(private)) % 8 + 1))
            reject(raw[:at] + mfa.field(private))
    for mode in (0o644, 0o640, 0o660, 0o700):
        path.chmod(mode)
        native_signature(exe, path, which, valid=False)
    path.chmod(0o400)
    native_signature(exe, path, which)
    path.chmod(0o600)
    link = path.parent / ("link-" + path.name)
    link.symlink_to(path)
    native_signature(exe, link, which, valid=False)
    hard = path.parent / ("hard-" + path.name)
    hard.hardlink_to(path)
    try:
        native_signature(exe, path, which, valid=False)
    finally:
        hard.unlink()


def files(exe, directory):
    keys, locked = {}, {}
    for kind, which in KINDS.items():
        path = keys[kind] = generate(directory / kind, kind, 2048 if kind == "rsa" else None)
        locked[kind] = protected(path)
        for choice in ([3, 4] if kind == "rsa" else [which]):
            sig = native_signature(exe, path, choice)
            assert sig == native_signature(exe, locked[kind], choice, PASSWORD)
            if kind == "rsa":
                check_rsa(path, choice, sig)
        native_signature(exe, locked[kind], which, b"wrong", valid=False)
        native_signature(exe, locked[kind], which, valid=False)
        native_signature(exe, path, 1 + which % 3, valid=False)
        if kind != "ed25519":
            mutations(exe, path, which)
    for bits in (2056, 3072, 4096):
        extra = generate(directory / f"rsa-{bits}", "rsa", bits)
        check_rsa(extra, 3, native_signature(exe, extra, 3))
    for kind, bits in (("rsa", 1024), ("ecdsa", 384)):
        other = generate(directory / f"{kind}-{bits}", kind, bits)
        native_signature(exe, other, KINDS[kind], valid=False)
    return keys, locked


@contextmanager
def agent(directory, key, *, cert_only=False):
    sock = directory / "agent.sock"
    env = dict(OPENSSH, SSH_AUTH_SOCK=str(sock))
    with subprocess.Popen(["ssh-agent", "-D", "-a", sock], env=env, stdin=subprocess.DEVNULL,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as proc:
        try:
            for _ in range(250):
                if sock.is_socket() or proc.poll() is not None:
                    break
                time.sleep(.02)
            assert sock.is_socket()
            subprocess.run(["ssh-add", "-q", key], env=env, stdin=subprocess.DEVNULL,
                           check=True, timeout=5)
            if cert_only:
                # Remove the ordinary entry and verify what remains in
                # this disposable foreground agent before testing login.
                subprocess.run(["ssh-add", "-q", "-k", "-d", key], env=env,
                               stdin=subprocess.DEVNULL, check=True, timeout=5)
                listing = subprocess.check_output(["ssh-add", "-L"], env=env,
                                                  stdin=subprocess.DEVNULL, timeout=5)
                cert = key.with_name(key.name + "-cert.pub")
                assert len(listing.splitlines()) == 1 and listing.split()[:2] == cert.read_bytes().split()[:2]
            yield sock
        finally:
            stop(proc)
            sock.unlink(missing_ok=True)


def login(client, *args):
    client.run(*args, "box", "cat", data=DATA, out=DATA)


def denied(client, *args):
    result = client.run(*args, "box", "cat", data=PASSWORD + b"\n", code=255, err=None)
    assert b"Login failed" in result.stderr and PASSWORD not in result.stderr


def positional(client, key, encrypted):
    # The compatibility interface supplies an encrypted key passphrase
    # on fd 3. Read one line there, leaving the command input on stdin.
    peer = client.peer
    target = [peer.address, str(peer.port), peer.known, peer.user]
    client.raw_run(*target, "key", key, "exec", "cat", data=DATA, out=DATA)
    args = ["/bin/sh", "-c", 'exec "$@" 3<&0', "test", *client.command,
            *target, "protected", encrypted, "exec", "cat"]
    result = subprocess.run(args, env=client.env, cwd=client.home, start_new_session=True,
                            input=PASSWORD + b"\n" + DATA, capture_output=True, timeout=30)
    assert result.returncode == 0 and result.stdout == DATA and not result.stderr
    client.count += 1


def exercise(client, keys, locked):
    peer = client.peer
    allowed = peer.client.with_suffix(".pub")
    for kind, key in keys.items():
        encrypted = locked[kind]
        pub = key.with_suffix(".pub")
        allowed.write_bytes(pub.read_bytes())
        with peer.server(force="/bin/cat"):
            positional(client, key, encrypted)
            login(client, "-i", peer.dir / "absent", "-i", key)
            login(client, "--auth", "key-mfa", "-i", key)
            login(client, "-oBatchMode=yes", "-i", encrypted, "-i", key)
            client.no_prompt(["-oBatchMode=yes", "-i", encrypted, "box", "cat"])
            client.prompt(["-i", encrypted, "box", "cat"], b"Identity passphrase: ",
                          PASSWORD, b"redirected\n")
            client.prompt(["-i", encrypted, "-i", key, "box", "cat"], b"Identity passphrase: ",
                          b"wrong-secret", b"", 255)
        # Use a different kind for the CA to test both signature fields.
        ca = keys[{"ed25519": "rsa", "rsa": "ecdsa", "ecdsa": "ed25519"}[kind]]
        cert = certificate(key, ca, peer.user)
        option = f"-oCertificateFile={cert}"
        other = generate(peer.dir / ("other-" + kind), kind, 2048 if kind == "rsa" else None)
        mismatch = f"-oCertificateFile={certificate(other, ca, peer.user)}"
        renewed = peer.dir / ("renewed-" + kind)
        renewed.with_suffix(".pub").write_bytes(pub.read_bytes())
        replacement = f"-oCertificateFile={certificate(renewed, ca, peer.user)}"
        authority = b"cert-authority " + ca.with_suffix(".pub").read_bytes()
        allowed.write_bytes(authority)
        with peer.server(force="/bin/cat"):
            login(client, "-i", key)
            client.prompt(["-i", encrypted, option, "box", "cat"], b"Identity passphrase: ",
                          PASSWORD, b"redirected\n")
            denied(client, "-i", key, "-oCertificateFile=none")
            # A different listed identity cannot borrow this certificate.
            client.no_prompt(["-i", locked[next(k for k in keys if k != kind)], option, "box", "cat"])
        # Keep independent negative groups in their own test daemons so
        # OpenSSH's default per-source penalties never affect a later case.
        with peer.server(force="/bin/cat"):
            login(client, "-i", key, mismatch, option)
            # The wrong subject is otherwise a valid user certificate
            # signed by the very same CA for the correct user and key type.
            client.no_prompt(["-i", encrypted, mismatch, "box", "cat"])
            denied(client, "-i", key, mismatch)
        with agent(peer.dir, key, cert_only=True) as sock, peer.server(force="/bin/cat"):
            login(client, "--agent", sock)
            login(client, "--agent", sock, mismatch, option)
            login(client, "--agent", sock, "-i", cert)
            denied(client, "--agent", sock, "-oCertificateFile=none")
            # A second valid certificate for the same key is distinct.
            denied(client, "--agent", sock, replacement)
        with agent(peer.dir, key) as sock, peer.server(force="/bin/cat"):
            login(client, "--agent", sock)
            login(client, "--agent", sock, "-i", pub)
            login(client, "--agent", sock, "-i", cert)
            login(client, "--agent", sock, "-i", pub, option)
            login(client, "--agent", sock, "-i", pub, replacement)
            denied(client, "--agent", sock, "-oCertificateFile=none")
            denied(client, "--agent", sock, "-i", pub, mismatch)
            allowed.write_bytes(pub.read_bytes())
            login(client, "--agent", sock, "-oCertificateFile=none", "-i", pub)
            denied(client, "--agent", sock, "-oIdentityFile=none")
        # The certificate has to be signed, well-framed and of user type.
        allowed.write_bytes(authority)
        original = cert.read_bytes()
        blob = public(cert)
        bad = blob[:-1] + bytes([blob[-1] ^ 1])
        alias = cert.with_name("link-" + cert.name)
        alias.symlink_to(cert)
        with peer.server(force="/bin/cat"):
            cert.chmod(0o666)
            denied(client, "-i", key)
            cert.chmod(0o644)
            denied(client, "-i", key, f"-oCertificateFile={alias}")
        cert.write_bytes(original.split()[0] + b" " + base64.b64encode(bad) + b"\n")
        with peer.server(force="/bin/cat"):
            denied(client, "-i", key)
            certificate(key, ca, peer.user, host=True)
            denied(client, "-i", key)
            cert.write_bytes(original + original)
            denied(client, "-i", key)
            cert.write_bytes(original)
            login(client, "-i", key)
    # Default discovery tries only safe files. Exercise both added names
    # while the original Ed25519 default exists and is refused.
    for kind in ("ecdsa", "rsa"):
        key = keys[kind]
        default = client.ssh / ("id_" + kind)
        default.write_bytes(key.read_bytes())
        default.chmod(0o600)
        default.with_suffix(".pub").write_bytes(key.with_suffix(".pub").read_bytes())
        allowed.write_bytes(key.with_suffix(".pub").read_bytes())
        with peer.server(force="/bin/cat"), agent(peer.dir, key) as sock:
            login(client, "-oBatchMode=yes")
            login(client, "--agent", sock, "-oIdentitiesOnly=yes")
            default.chmod(0o644)
            denied(client, "--agent", sock, "-oIdentitiesOnly=yes")
            denied(client, "-oBatchMode=yes")


def sha256_only(client, key, ca, cert, sock=None):
    # Force the negative SHA-512 offer before accepting SHA-256.
    peer = client.peer
    name = "rsa-sha2-256" + ("-cert-v01@openssh.com" if cert else "")
    allow = peer.client.with_suffix(".pub")
    options = []
    if cert:
        allow.write_bytes(b"cert-authority " + ca.with_suffix(".pub").read_bytes())
    else:
        allow.write_bytes(key.with_suffix(".pub").read_bytes())
        options.append("-oCertificateFile=none")
    if sock:
        options += ["--agent", sock]
        key = key.with_suffix(".pub")
    with peer.server(force="/bin/cat", options=(f"PubkeyAcceptedAlgorithms {name}", "LogLevel DEBUG2")):
        login(client, *options, "-i", key)
        messages = (peer.dir / "sshd.log").read_bytes()
        assert b"Accepted publickey" in messages and name.encode() in messages
        assert b"rsa-sha2-512" in messages


@contextmanager
def session(program, peer_program, key, mode, *extra):
    with ExitStack() as stack:
        a, b = socket.socketpair()
        with a, b:
            server = stack.enter_context(mfa.process([peer_program, "peer", str(a.fileno())],
                                                     inherited=(a.fileno(),)))
            client = stack.enter_context(mfa.process(
                [program, str(b.fileno()), str(mode), key, *extra], inherited=(b.fileno(),)))
        peer = mfa.Peer(server)
        peer.expect(b"\x05" + mfa.SERVICE)
        peer.send(b"\x06" + mfa.SERVICE)
        yield peer, client
        peer.close()


def decisions(program, peer_program, keys, locked):
    # The peer controls auth replies but never sees any private fields.
    prefix = mfa.REQUEST + mfa.field(b"publickey")
    for kind in ("ecdsa", "rsa", "ed25519"):
        key = keys[kind]
        name = NAMES[KINDS[kind]]
        offer = mfa.field(name) + mfa.field(public(key.with_suffix(".pub")))
        # Config file, config MFA, raw file, raw MFA and raw MFA with
        # application-owned descriptors. Only raw Ed25519 signs directly.
        for mode in range(5):
            with session(program, peer_program, key if mode < 2 else locked[kind], mode) as (peer, client):
                if mode < 2 or kind != "ed25519":
                    peer.expect(prefix + b"\0" + offer)
                    peer.send(mfa.BANNER)
                    peer.send(b"\x3c" + offer)
                signed = peer.receive()
                expected = prefix + b"\1" + offer
                assert signed.startswith(expected)
                signature, end = field(signed, len(expected))
                assert end == len(signed) and field(signature)[0] == name
                peer.send(mfa.PARTIAL)
                if mode in (1, 3, 4):
                    peer.expect(mfa.INTERACTIVE)
                    peer.send(mfa.challenge())
                    peer.expect(mfa.response())
                    peer.send(mfa.SUCCESS)
                    mfa.finish(client, True, output=b"prompts 0\n" if mode == 4 else b"")
                else:
                    mfa.reject(peer, client)
        for malformed in (mfa.SUCCESS, mfa.PARTIAL, b"\x3c" + offer + b"\0",
                          b"\x3c" + offer[:-1] + bytes([offer[-1] ^ 1]),
                          b"\x33" + mfa.field(b"password") + b"\0",
                          b"\x33" + mfa.field(b"publickey") + b"\2"):
            with session(program, peer_program, key, 0) as (peer, client):
                peer.expect(prefix + b"\0" + offer)
                peer.send(malformed)
                mfa.reject(peer, client)
        # A successful query must sign the exact snapshot, even after
        # the file disappears. A rejected signature cannot prompt or retry.
        with session(program, peer_program, key, 1) as (peer, client):
            peer.expect(prefix + b"\0" + offer)
            saved = key.rename(key.with_name(key.name + "-held"))
            try:
                peer.send(b"\x3c" + offer)
                assert peer.receive().startswith(prefix + b"\1" + offer)
                peer.send(b"\x33" + mfa.field(b"publickey,keyboard-interactive") + b"\0")
                mfa.reject(peer, client)
            finally:
                saved.rename(key)


def agent_rejection(program, peer_program, keys):
    # A scripted local agent returns a well-formed signature of a
    # different message. No bytes of it should reach the SSH peer.
    prefix = mfa.REQUEST + mfa.field(b"publickey")
    for kind, which in KINDS.items():
        key = keys[kind]
        pub = key.with_suffix(".pub")
        blob = public(pub)
        sock = key.with_name(kind + ".sock")
        with socket.socket(socket.AF_UNIX) as listener:
            listener.bind(str(sock))
            listener.listen(1)
            listener.settimeout(4)
            for choice in ([3, 4] if which == 3 else [which]):
                wrong = mfa.field(NAMES[choice]) + mfa.field(native_signature(program, key, choice))
                offer = mfa.field(NAMES[choice]) + mfa.field(blob)
                flags = {3: 4, 4: 2}.get(choice, 0)
                with session(program, peer_program, pub, 5, sock) as (peer, client):
                    if choice == 4:
                        peer.expect(prefix + b"\0" + mfa.field(NAMES[3]) + mfa.field(blob))
                        peer.send(b"\x33" + mfa.field(b"publickey") + b"\0")
                    peer.expect(prefix + b"\0" + offer)
                    peer.send(b"\x3c" + offer)
                    with listener.accept()[0] as conn:
                        fd = conn.fileno()
                        n = int.from_bytes(mfa.read_exact(fd, 4), "big")
                        assert 13 <= n <= 262144
                        request = mfa.read_exact(fd, n)
                        # The allowlist must not trigger enumeration.
                        assert request[0] == 13
                        requested, at = field(request, 1)
                        msg, at = field(request, at)
                        assert requested == blob and request[at:] == mfa.word(flags)
                        assert msg[:4] == mfa.word(32) and msg[36:] == prefix + b"\1" + offer
                        conn.sendall(mfa.field(b"\x0e" + mfa.field(wrong)))
                    mfa.reject(peer, client)


def main(compiler):
    if not __debug__ or os.getuid() == 0:
        raise RuntimeError("Run as an unprivileged user with assertions enabled")
    with tempfile.TemporaryDirectory(prefix="flex-identity-") as work:
        for pipeline in ("ir", "direct"):
            tmp = Path(work)
            client_exe, test, peer = [tmp / f"{name}-{pipeline}" for name in ("client", "test", "peer")]
            for target, source in ((client_exe, "examples/client"), (test, "tests/identity"), (peer, "tests/mfa")):
                subprocess.run([compiler, "--native-pipeline", pipeline,
                                ROOT / "libs/ssh" / (source + ".flex"), "-o", target],
                               env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            subprocess.run([test], env={"PATH": ""}, check=True, timeout=15)
            with temporary_peer() as fixture:
                client = Client(client_exe, fixture)
                keys, locked = files(test, fixture.dir)
                decisions(test, peer, keys, locked)
                agent_rejection(test, peer, keys)
                exercise(client, keys, locked)
                with agent(fixture.dir, keys["rsa"]) as sock:
                    for cert in (False, True):
                        for socket_path in (None, sock):
                            sha256_only(client, keys["rsa"], keys["ecdsa"], cert, socket_path)
                print(f"Passed SSH identity file, agent, certificate and MFA checks "
                      f"including {client.count} OpenSSH cases ({pipeline})", flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
