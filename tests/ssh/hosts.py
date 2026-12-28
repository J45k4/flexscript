"""Offline OpenSSH and Python fixtures for both native host-file readers."""
import base64
import fnmatch
import hmac
import os
from pathlib import Path
import random
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
ED = b"ssh-ed25519"


def keygen(tmp, *args):
    subprocess.run(["ssh-keygen", "-q", *args], cwd=tmp, timeout=30, check=True,
                   stdin=subprocess.DEVNULL, capture_output=True,
                   env={"PATH": os.defpath, "HOME": str(tmp), "LC_ALL": "C",
                        "SSH_ASKPASS_REQUIRE": "never"})


def host_key(tmp, name, kind):
    bits = {"ed25519": [], "ecdsa": ["-b", "256"], "rsa": ["-b", "2048"]}[kind]
    keygen(tmp, "-t", kind, *bits, "-f", name, "-C", "disposable", "-N", "")
    return (tmp / (name + ".pub")).read_bytes()


def host_certificate(tmp, kind, issuer, *, principals="other.test,edge.test,2001:db8::1",
                     validity="-1h:+1h", host=True, extra=()):
    args = ["-s", "ca-" + issuer, "-I", "isolated", "-V", validity, "-z", "421"]
    if host:
        args += ["-h"]
    if principals:
        args += ["-n", principals]
    keygen(tmp, *args, *extra, kind + ".pub")
    return (tmp / (kind + "-cert.pub")).read_bytes()


def openssh(tmp):
    key = host_key(tmp, "host", "ed25519")
    other = host_key(tmp, "other", "ed25519")
    ecdsa = host_key(tmp, "ca", "ecdsa")
    known = tmp / "generated"
    known.write_bytes(b"example.test " + key + b"[example.test]:2323 " + key +
                      b"[2001:db8::1]:65535 " + key)
    keygen(tmp, "-H", "-f", known)
    if not all(line.startswith(b"|1|") for line in known.read_bytes().splitlines()):
        raise AssertionError("OpenSSH did not hash the fixture")
    return key, other, ecdsa, known


def padded(prefix, size):
    """Pad with empty lines and comments, all well within the line limit."""
    whole, remainder = divmod(size - len(prefix), 1024)
    return prefix + (b"#" * 1023 + b"\n") * whole + b"\n" * remainder


def test(peer, tmp, key, other, ecdsa, generated):
    blob = base64.b64decode(key.split()[1], validate=True)
    pub = blob[19:]
    if len(pub) != 32 or blob[:19] != b"\0\0\0\x0bssh-ed25519\0\0\0\x20":
        raise AssertionError("unexpected OpenSSH key format")
    fixture = tmp / "input"
    env = {"PATH": "", "HOME": str(tmp)}
    count = 0

    def check(file, ok, host=None, port=22):
        nonlocal count
        if isinstance(file, bytes):
            fixture.write_bytes(file)
            path = fixture
        else:
            path = file
        args = [peer, path]
        if host is not None:
            args.extend((host, str(port), pub.hex()))
        result = subprocess.run(args, cwd=tmp, env=env, timeout=5, stdin=subprocess.DEVNULL,
                                capture_output=True)
        expected = pub if ok and host is None else b""
        if result.returncode != int(not ok) or result.stdout != expected:
            raise AssertionError(f"{peer.name} case {count}, file={str(file)[:100]}, "
                                 f"{host=} {port=} {ok=} returned {result.returncode} {result.stdout!r}")
        count += 1

    # No implicit creation, no reading directories or blocking on FIFOs.
    fifo = tmp / ("pipe-" + peer.name)
    missing = tmp / "missing"
    os.mkfifo(fifo)
    for path in (fifo, tmp, missing, b"", b"# no key\n", b"\t\r\n"):
        check(path, False)
        check(path, False, "example.test")
    if missing.exists():
        raise AssertionError("created an unknown-host file")

    check(tmp / "host.pub", True)
    check(b" # lead\r\n\t" + key.strip().replace(b" ", b"\t") + b"\r\n# end", True)
    check(b" ".join(key.split()[:2]), True)
    check(padded(key, 65536), True)
    check(padded(key, 65537), False)
    for bad in (key + other, key + key, key + b"bad", b"restrict " + key,
                b"@revoked * " + key, ecdsa, b"example.test " + key, key + b"#\0",
                key.rstrip() + b"\r", key.replace(ED, b"ssh-rsa"), key.replace(ED, ED.upper())):
        check(bad, False)

    h = "example.test"
    good = b"example.test " + key
    for i in range(19):
        malformed = blob[:i] + bytes([blob[i] ^ 1]) + blob[i + 1:]
        record = ED + b" " + base64.b64encode(malformed)
        check(record, False)
        check(good + b"@revoked * " + record, False, h)
    for data in (blob[:-1], blob + b"\0", blob[:19] + bytes(32), blob[:19] + b"\1" + bytes(31)):
        check(ED + b" " + base64.b64encode(data), False)

    check(generated, True, h)
    check(generated, True, h.upper(), 2323)
    check(generated, True, "2001:db8::1", 65535)
    check(generated, False, "2001:db8::1", 22)
    check(generated, False, h, 2324)
    check(b"@cert-authority * " + ecdsa + b"example.test " + ecdsa + good, True, h)
    check(b"example.test " + other + good + b"@revoked * " + other, True, h)
    check(padded(good, 1048576), True, h)
    check(padded(good, 1048577), False, h)
    check(padded(good, 1048576 - len(key) - 11) + b"@revoked * " + key, False, h)
    for suffix in (b"@revoked", b"@revoked * ssh-ed25519 ABC", b"@revoked |2|unknown " + key,
                   b"@revoked *, " + key, b"@revoked *,!" + b"q" * 1024 + b" " + key,
                   b"#" * 16385, b"#\0\n", b"#\r@revoked * " + key):
        check(good + suffix, False, h)

    # SHA-1 message padding, including a new block at 56 mod 64, and
    # decimal port boundaries. Hash the exact canonical OpenSSH identity.
    rng = random.Random(4251)
    check(b"* " + key, False, "a" * 256)
    lengths = [1] + [n + i for n in range(56, 256, 64) for i in (-1, 0, 1, 7, 8, 9) if n + i <= 255]
    for length, port in ([(n, 22) for n in lengths] +
                         [(255, port) for port in (1, 9, 10, 99, 100, 999, 1000, 9999, 10000, 65535)]):
        name = "a" * length
        identity = name if port == 22 else f"[{name}]:{port}"
        salt = rng.randbytes(20)
        digest = hmac.digest(salt, identity.encode(), "sha1")
        prefix = b"|1|" + base64.b64encode(salt) + b"|"
        hashed = prefix + base64.b64encode(digest) + b" " + key
        check(hashed, True, name, port)
        check(hashed, False, "b" + name[1:], port)
        check(b"* " + key + b"@revoked " + hashed, False, name, port)
        check(b"* " + key + b"@revoked " + prefix + b"!" * 28 + b" " + key, False, name, port)

    # Independent shell-pattern semantics on an alphabet without [].
    for _ in range(128):
        name = "".join(rng.choices("ab.", k=rng.randrange(1, 15)))
        pats = ["".join(rng.choices("aB.?*", k=rng.randrange(1, 10))) for _ in range(3)]
        if rng.randrange(2):
            pats[0] = "*"
        matches = [fnmatch.fnmatchcase(name, pat.lower()) for pat in pats]
        field = f"{pats[0]},!{pats[1]},{pats[2]} "
        check(field.encode() + key, (matches[0] or matches[2]) and not matches[1], name)
    return count


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flex-hosts-") as directory:
        tmp = Path(directory)
        fixtures = openssh(tmp)
        for pipeline in ("ir", "direct"):
            peer = tmp / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/tests/hosts.flex",
                            "-o", peer], env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            if shutil.which("readelf"):
                headers = subprocess.check_output(["readelf", "-l", peer])
                if b"INTERP" in headers or b"DYNAMIC" in headers:
                    raise AssertionError("unexpected dynamic dependency")
            subprocess.run([peer], env={"HOME": directory, "PATH": ""}, timeout=10, check=True)
            count = test(peer, tmp, *fixtures)
            print(f"Passed {count} isolated host-file checks and native tests ({pipeline})")


if __name__ == "__main__":
    main()
