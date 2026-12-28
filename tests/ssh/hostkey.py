"""Offline host-key and certificate interop with disposable OpenSSH keys."""
import base64
import os
from pathlib import Path
import random
import struct
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "libs/ssh/tests/hostkey.flex"
ALGORITHMS = (b"", b"ssh-ed25519", b"ecdsa-sha2-nistp256", b"rsa-sha2-512", b"rsa-sha2-256")
START, END = 1735689600, 1924992000


def field(data):
    return struct.pack(">I", len(data)) + data


def take(data, offset=0):
    n, = struct.unpack_from(">I", data, offset)
    start = offset + 4
    if start + n > len(data):
        raise ValueError("short SSH field in fixture")
    return data[start:start + n], start + n


def public(path):
    words = path.read_bytes().split()
    blob = base64.b64decode(words[1], validate=True)
    if take(blob)[0] != words[0]:
        raise ValueError("mismatched OpenSSH public key label")
    return blob


def keygen(tmp, *args):
    env = {"HOME": str(tmp), "PATH": os.defpath, "LC_ALL": "C", "TZ": "UTC",
           "SSH_ASKPASS_REQUIRE": "never"}
    result = subprocess.run(["ssh-keygen", "-q", *args], env=env, cwd=tmp, timeout=60,
                            stdin=subprocess.DEVNULL, stderr=subprocess.PIPE)
    if result.returncode:
        raise RuntimeError(result.stderr.decode(errors="replace"))


def key(tmp, name, kind, bits=None):
    args = ["-b", str(bits)] if bits else []
    keygen(tmp, "-t", kind, "-f", name, "-C", "disposable", "-N", "", *args)
    return tmp / name


def issue(subject, ca, alg, *, user=False, principals="first.test,HOST.test,last.test",
          validity="20250101000000Z:20310101000000Z", option=None):
    args = [] if user else ["-h"]
    if principals:
        args += ["-n", principals]
    if alg in (3, 4):
        args += ["-t", ALGORITHMS[alg].decode()]
    if option:
        args += ["-O", option]
    keygen(subject.parent, "-s", ca, "-I", "hostkey fixture", "-z", "789",
           "-V", validity, *args, subject.with_suffix(".pub"))
    cert = public(subject.with_name(subject.name + "-cert.pub"))
    # Extract the exact signed prefix and its signature independently of
    # the native decoder. This gives test messages for all four signature
    # algorithms without importing a private key or reimplementing signing.
    issuer = field(public(ca.with_suffix(".pub")))
    end = cert.rindex(issuer) + len(issuer)
    signature, finish = take(cert, end)
    if finish != len(cert) or take(signature)[0] != ALGORITHMS[alg]:
        raise AssertionError("unexpected CA signature format")
    return cert, signature, cert[:end]


def changed(data, i=-1):
    a = bytearray(data)
    a[i] ^= 1
    return bytes(a)


def host_cases(tmp):
    subjects = {1: key(tmp, "ed", "ed25519"), 2: key(tmp, "ec", "ecdsa", 256),
                3: key(tmp, "rsa", "rsa", 3072)}
    authorities = {1: key(tmp, "ca-ed", "ed25519"), 2: key(tmp, "ca-ec", "ecdsa", 256),
                   3: key(tmp, "ca-rsa", "rsa", 2048)}
    authorities[4] = authorities[3]
    cases = []

    def add(label, alg, blob, sig, message, *, plain=0, user=0, valid=True, verified=True,
            host=b"host.test", now=START, ca=b"", subject=b""):
        data = (struct.pack(">Iq", alg, now) + field(host) + field(blob) +
                field(sig) + field(message))
        flags = bytes((valid, plain, user, verified))
        cases.append((label, data, flags + field(ca) + field(subject)))

    for kind, subject in subjects.items():
        pub = public(subject.with_suffix(".pub"))
        signed = {}
        for alg in ((3, 4) if kind == 3 else (kind,)):
            _, sig, message = issue(authorities[1], subject, alg)
            signed[alg] = sig, message
            add(f"plain {alg}", alg, pub, sig, message, plain=kind, subject=pub)
            _, offset = take(sig)
            raw, _ = take(sig, offset)
            wrong_alg = {1: 2, 2: 1, 3: 4, 4: 3}[alg]
            failures = [
                (wrong_alg, sig, message),
                (alg + 4, sig, message),
                (alg, sig, changed(message)),
                (alg, changed(sig), message),
                (alg, sig[:-1], message),
                (alg, sig + b"\0", message),
                (alg, field(b"ssh-rsa") + field(raw), message),
                (alg, field(ALGORITHMS[wrong_alg]) + field(raw), message),
                (alg, field(ALGORITHMS[alg]) + field(raw + b"\0"), message),
            ]
            if kind == 2:
                r, pos = take(raw)
                s, _ = take(raw, pos)
                for bad in [field(b"\0" + r) + field(s), field(r) + field(b"\0" + s),
                            field(r) + field(b""), field(b"\x80") + field(s),
                            field(r) + field(b"\x01" * 33), raw + b"\0"]:
                    failures.append((alg, field(ALGORITHMS[alg]) + field(bad), message))
            for i, (other, bad_sig, bad_message) in enumerate(failures):
                add(f"wrong signature {alg}/{i}", other, pub, bad_sig, bad_message,
                    plain=kind, subject=pub, verified=False)

        sig, message = signed[kind]
        bad_keys = [pub[:-1], pub + b"\0", changed(pub, 4), b"\xff" * 4 + pub[4:]]
        if kind == 1:
            bad_keys += [pub[:19] + bytes(32), pub[:19] + b"\x01" + bytes(31)]
        if kind == 2:
            bad_keys += [changed(pub, 29), changed(pub, 39), pub[:40] + bytes(64)]
        if kind == 3:
            name, pos = take(pub)
            exponent, pos = take(pub, pos)
            modulus, _ = take(pub, pos)
            for bad in (b"", b"\x01", b"\x04", b"\xff", b"\0" + exponent, b"\x01" * 5):
                bad_keys.append(field(name) + field(bad) + field(modulus))
            for bad in (b"", b"\0" + modulus, modulus[1:], changed(modulus),
                        b"\x7f" * 256, b"\x01" * 1025):
                bad_keys.append(field(name) + field(exponent) + field(bad))
            bad_keys.append(field(b"rsa-sha2-512") + field(exponent) + field(modulus))
        for i, bad in enumerate(bad_keys):
            add(f"bad key {kind}/{i}", kind, bad, sig, message, valid=False, verified=False)

        for ca_alg, ca_key in authorities.items():
            cert, ca_sig, prefix = issue(subject, ca_key, ca_alg)
            ca = public(ca_key.with_suffix(".pub"))
            for alg, (proof, data) in signed.items():
                add(f"host {alg} CA {ca_alg}", alg + 4, cert, proof, data, ca=ca, subject=pub)
            if ca_alg == 1:
                add(f"cert used as raw {kind}", kind, cert, sig, message, verified=False,
                    ca=ca, subject=pub)
                add(f"wrong possession {kind}", kind + 4, cert, changed(sig), message,
                    verified=False, ca=ca, subject=pub)
                user, _, _ = issue(subject, ca_key, ca_alg, user=True, option="force-command=true")
                add(f"user {kind}", kind + 4, user, sig, message, user=kind + 4,
                    valid=False, verified=False, subject=pub)
            if kind == 1:
                for i, bad in enumerate((changed(cert), changed(cert, 40), cert[:-1],
                                         cert + b"\0", prefix + field(ca_sig + b"\0"))):
                    add(f"damaged CA signature {ca_alg}/{i}", 5, bad, sig, message,
                        valid=False, verified=False)
                if ca_alg in (3, 4):
                    _, start = take(ca_sig)
                    for bad in [b"ssh-rsa", ALGORITHMS[7 - ca_alg]]:
                        swapped = prefix + field(field(bad) + ca_sig[start:])
                        add(f"CA hash mismatch {ca_alg}/{bad!r}", 5, swapped, sig, message,
                            valid=False, verified=False)

        if kind == 1:
            issuer = authorities[1]
            ca = public(issuer.with_suffix(".pub"))
            cert, _, _ = issue(subject, issuer, 1, option="extension:test@fixture.test=hello")
            for host, now, accept in [(b"FIRST.test", START, True), (b"last.test", END - 1, True),
                                      (b"host.test", START - 1, False), (b"host.test", END, False),
                                      (b"host.test", -1, False), (b"host.test.", START, False),
                                      (b"[host.test]:2222", START, False), (b"host", START, False),
                                      (b"elsewhere.test", START, False), (b"", START, False)]:
                add(f"policy {host!r} {now}", 5, cert, sig, message, host=host, now=now,
                    ca=ca if accept else b"", subject=pub)
            cert, _, _ = issue(subject, issuer, 1, validity="always:forever")
            add("unsigned forever", 5, cert, sig, message, now=(1 << 63) - 1, ca=ca, subject=pub)
            cert, _, _ = issue(subject, issuer, 1, principals="*.test")
            add("literal host principal", 5, cert, sig, message, subject=pub)
            for kwargs in [dict(principals=None), dict(option="critical:unknown@fixture.test=value")]:
                cert, _, _ = issue(subject, issuer, 1, **kwargs)
                add(f"host policy {kwargs}", 5, cert, sig, message, valid=False, verified=False)
    return cases


def rsa_cases():
    # Deterministic public-operation checks against Python integers, also
    # covering partial top digits, omitted leading zeroes, and s >= n.
    rng = random.Random(0x8332)
    for bits, e in [(2048, 3), (2049, 17), (2056, 257), (2063, 0x80000001),
                    (2073, 0xffffffff), (2080, 65537), (3072, 65537), (4095, 65537),
                    (4096, 65537), (6144, 65537), (8192, 65537)]:
        m = rng.getrandbits(bits) | (1 << (bits - 1)) | 1
        width = (bits + 7) // 8
        modulus = m.to_bytes(width, "big")
        for s in (0, 1, rng.randrange(m), m - 1, m):
            raw = s.to_bytes(max(1, (s.bit_length() + 7) // 8), "big")
            data = struct.pack(">I", e) + field(modulus) + field(raw)
            expected = pow(s, e, m).to_bytes(width, "big") if s < m else b""
            yield f"{bits} bits, e={e}, {len(raw)} bytes", data, expected
        for bad in (b"", bytes(width + 1)):
            yield "invalid signature length", struct.pack(">I", e) + field(modulus) + field(bad), b""


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flex-hostkey-", dir="/tmp") as name:
        tmp = Path(name)
        hosts = host_cases(tmp)
        arithmetic = list(rsa_cases())
        for pipeline in ("direct", "ir"):
            peer = tmp / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline, SOURCE, "-o", peer],
                           check=True, env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")})
            subprocess.run([peer], env={"PATH": ""}, cwd=tmp, check=True, timeout=15)
            for mode, cases in [("--inspect", hosts), ("--rsa", arithmetic)]:
                for i, (label, data, expected) in enumerate(cases):
                    result = subprocess.run([peer, mode], input=data, env={"PATH": ""}, cwd=tmp,
                                            stdout=subprocess.PIPE, check=True, timeout=15)
                    if result.stdout != expected:
                        raise AssertionError(f"{pipeline} {mode} #{i} {label}: "
                                             f"{result.stdout[:8].hex()} != {expected[:8].hex()}")
            print(f"Passed {len(hosts)} OpenSSH host-key and certificate cases and "
                  f"{len(arithmetic)} public RSA cases ({pipeline})")


if __name__ == "__main__":
    main()
