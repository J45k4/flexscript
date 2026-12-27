"""Offline loader interop with disposable, explicitly named ssh-keygen files."""
import base64
import os
from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]


def generate(tmp, env, name, password, *options, comment="fixture", kind="ed25519"):
    path = tmp / name
    subprocess.run(["ssh-keygen", "-q", "-t", kind, "-N", password, "-C", comment,
                    "-f", path, *options], cwd=tmp, env=env, stdin=subprocess.DEVNULL,
                   check=True, timeout=30)
    path.chmod(0o600)
    if kind != "ed25519":
        return path, b""
    words = path.with_suffix(".pub").read_bytes().split()
    blob = base64.b64decode(words[1], validate=True)
    if words[0] != b"ssh-ed25519" or len(blob) != 51 or blob[:19] != b"\0\0\0\x0bssh-ed25519\0\0\0\x20":
        raise AssertionError("unexpected ssh-keygen public key")
    return path, blob[19:]


def check(peer, path, password=b"", expected=b""):
    # The executable checks the output canaries on both success and failure.
    # A successful load emits only the public key derived from the seed.
    result = subprocess.run([peer, path], input=password, env={"PATH": ""}, cwd=peer.parent,
                            stdout=subprocess.PIPE, timeout=20, check=True)
    if result.stdout != expected:
        raise AssertionError(f"{peer.name} loader result for {path.name}, expected {len(expected)} bytes")


def permissions(peer, tmp, path, public):
    for mode in (0o400, 0o600):
        path.chmod(mode)
        check(peer, path, expected=public)
    for mode in (0o000, 0o200, 0o604, 0o640, 0o660, 0o666, 0o700, 0o1600):
        path.chmod(mode)
        check(peer, path)
    path.chmod(0o600)
    check(peer, tmp)
    check(peer, tmp / "missing")
    check(peer, tmp / "fifo")
    check(peer, tmp / "symlink")
    link = tmp / "hardlink"
    link.hardlink_to(path)
    try:
        check(peer, link)
        check(peer, path)
    finally:
        link.unlink()
    check(peer, path, expected=public)
    bad = tmp / "malformed"
    body = path.read_bytes()
    for data in (b"", body[:-1], body + b"\n", body * 2, b" " + body, body + bytes(65537 - len(body))):
        bad.write_bytes(data)
        bad.chmod(0o600)
        check(peer, bad)


def size_limit(peer, tmp, plain, public):
    # Make the private field 49000 bytes with a long, aligned comment.
    # The same valid binary record then fits exactly, or exceeds the file
    # size bound by one, depending only on the Base64 line width.
    raw = base64.b64decode(b"".join(plain.read_bytes().splitlines()[1:-1]), validate=True)
    comment = b"x" * (49000 - 131)
    body = base64.b64encode(raw[:94] + (49000).to_bytes(4, "big") + raw[98:225]
                            + len(comment).to_bytes(4, "big") + comment)
    path = tmp / "long-comment"
    for width, n in ((32732, 65536), (21824, 65537)):
        lines = [body[i:i + width] for i in range(0, len(body), width)]
        armor = b"\n".join([b"-----BEGIN OPENSSH PRIVATE KEY-----", *lines,
                            b"-----END OPENSSH PRIVATE KEY-----", b""])
        if len(armor) != n:
            raise AssertionError("incorrect boundary fixture length")
        path.write_bytes(armor)
        path.chmod(0o600)
        check(peer, path, expected=public if n == 65536 else b"")


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flex-keys-", dir="/tmp") as name:
        tmp = Path(name)
        env = {"HOME": name, "PATH": os.defpath, "LC_ALL": "C", "SSH_ASKPASS_REQUIRE": "never"}
        plain, public = generate(tmp, env, "plain", "")
        (tmp / "symlink").symlink_to(plain)
        os.mkfifo(tmp / "fifo", 0o600)
        default, default_public = generate(tmp, env, "default", "example password")
        long_password = "A" * 140 + " end"
        long_key, long_public = generate(tmp, env, "long", long_password, "-a", "3", "-Z", "aes256-ctr")
        unsupported, _ = generate(tmp, env, "wrong-cipher", "example password", "-a", "1", "-Z", "aes128-ctr")
        ecdsa, _ = generate(tmp, env, "wrong-type", "", kind="ecdsa")
        # Cycle through all padding lengths, including the block-aligned case.
        padded = [generate(tmp, env, f"padding-{i}", "test", "-a", "1", "-Z", "aes256-ctr",
                           comment="z" * i) for i in range(16)]
        for pipeline in ("ir", "direct"):
            peer = tmp / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/tests/keys.flex",
                            "-o", peer], env={**env, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            permissions(peer, tmp, plain, public)
            size_limit(peer, tmp, plain, public)
            check(peer, default, b"example password", default_public)
            check(peer, default, b"incorrect")
            check(peer, default)
            check(peer, long_key, long_password.encode(), long_public)
            check(peer, long_key, long_password[:-1].encode())
            check(peer, long_key, long_password.encode() + b"\0")
            check(peer, unsupported, b"example password")
            check(peer, ecdsa)
            for path, pub in padded:
                check(peer, path, b"test", pub)
            print(f"Passed isolated OpenSSH key loading and file policy tests ({pipeline})")


if __name__ == "__main__":
    main()
