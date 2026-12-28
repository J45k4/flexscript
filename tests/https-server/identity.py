"""Offline interop for identity.flex. Only this test process uses cryptography."""
import argparse
import base64
import datetime as dt
import os
from pathlib import Path
import resource
import struct
import subprocess
from tempfile import TemporaryDirectory

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization as ser
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, padding, rsa
from cryptography.x509.oid import NameOID, ObjectIdentifier


PEM, DER = ser.Encoding.PEM, ser.Encoding.DER
PKCS8, TRAD = ser.PrivateFormat.PKCS8, ser.PrivateFormat.TraditionalOpenSSL
MSG = b"\x20" * 64 + b"TLS 1.3, server CertificateVerify\0" + bytes(range(32))
HASHES = (hashes.SHA256(), hashes.SHA384(), hashes.SHA512())
ROOT = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Identity test root")])
LEAF = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "identity.test")])


def issue(key, signer, *, ca=False, extra=0):
    builder = (x509.CertificateBuilder().subject_name(ROOT if ca else LEAF)
               .issuer_name(ROOT).serial_number(1 if ca else 2).public_key(key.public_key())
               .not_valid_before(dt.datetime(2025, 1, 1, tzinfo=dt.timezone.utc))
               .not_valid_after(dt.datetime(2030, 1, 1, tzinfo=dt.timezone.utc))
               .add_extension(x509.BasicConstraints(ca, None), True))
    if not ca:
        builder = builder.add_extension(x509.SubjectAlternativeName([x509.DNSName("identity.test")]), False)
    if extra:
        builder = builder.add_extension(x509.UnrecognizedExtension(ObjectIdentifier("1.2.3.4"), bytes(extra)), False)
    return builder.sign(signer, None)


def private(key, encoding=DER, fmt=PKCS8):
    return key.private_bytes(encoding, fmt, ser.NoEncryption())


def armor(label, der):
    return (b"-----BEGIN " + label + b"-----\n" + base64.encodebytes(der)
            + b"-----END " + label + b"-----\n")


def change(data, offset, bit=1):
    out = bytearray(data)
    out[offset] ^= bit
    return bytes(out)


def verify(pub, scheme, sig, msg):
    if scheme == 0x0807:
        assert len(sig) == 64
        pub.verify(sig, msg)
    elif scheme == 0x0403:
        assert 8 <= len(sig) <= 72
        pub.verify(sig, msg, ec.ECDSA(HASHES[0]))
    else:
        assert len(sig) == (pub.key_size + 7) // 8
        if scheme in (0x0804, 0x0805, 0x0806):
            digest = HASHES[scheme - 0x0804]
            pad = padding.PSS(mgf=padding.MGF1(digest), salt_length=digest.digest_size)
        else:
            digest = HASHES[(scheme >> 8) - 4]
            pad = padding.PKCS1v15()
        pub.verify(sig, msg, pad, digest)


class Peer:
    def __init__(self, path, directory):
        self.exe = str(path.resolve())
        self.cert = directory / "cert"
        self.key = directory / "key"
        self.cases = 0

    def check(self, label, cert, key, kind=0, chain=(), scheme=0, *,
              cap=1024, msg=MSG, signed=True, files=False, paths=()):
        args = [self.exe]
        if files:
            self.cert.write_bytes(cert)
            self.key.write_bytes(key)
            self.key.chmod(0o600)
            paths = (self.cert, self.key)
        if paths:
            args.extend(paths)
            cert = key = b""
        header = struct.pack("<5I", len(cert), len(key), scheme, len(msg), cap)
        run = subprocess.run(args, input=header+cert+key+msg, capture_output=True,
                             env={"PATH": ""}, timeout=30)
        if run.returncode or len(run.stdout) < 12:
            raise AssertionError((label, run.returncode, run.stderr[:512]))
        data = run.stdout
        got, count, sn = struct.unpack_from("<3I", data)
        assert (got, count) == (kind, len(chain)), (label, got, count)
        at = 12
        for expected in chain:
            size, = struct.unpack_from("<I", data, at)
            at += 4
            assert expected.public_bytes(DER) == data[at:at+size], label
            at += size
        sig = data[at:]
        assert sn == len(sig) and sn <= cap, label
        assert bool(sn) == bool(kind and scheme and signed), (label, sn)
        if sn:
            verify(chain[0].public_key(), scheme, sig, msg)
        self.cases += 1
        return sig


def formats(peer, signer, root, kind, key, other, scheme, memory_only):
    check = peer.check
    leaf = issue(key, signer)
    der = leaf.public_bytes(DER)
    pem = leaf.public_bytes(PEM) + root.public_bytes(PEM)
    raw = private(key)
    prefix = f"kind {kind} "
    for fmt in ([PKCS8] if kind == 4 else [PKCS8, TRAD]):
        label = prefix + ("PKCS8" if fmt == PKCS8 else "traditional")
        check(label + " DER", der, private(key, DER, fmt), kind, [leaf], scheme, msg=b"")
        key_pem = private(key, PEM, fmt)
        check(label + " PEM", pem, key_pem, kind, [leaf, root], scheme)
        if not memory_only:
            check(label + " file PEM", pem, key_pem, kind, [leaf, root], scheme, files=True)
            check(label + " file DER", der, private(key, DER, fmt), kind, [leaf], scheme, files=True)
    check(prefix + " mixed", der, b"\r\n" + private(key, PEM).replace(b"\n", b" \r\n") + b"\t",
          kind, [leaf], scheme, msg=b"\0\xff" * 65537)
    check(prefix + " reversed", root.public_bytes(PEM) + pem, raw)
    check(prefix + " different key", der, private(other))
    check(prefix + " different leaf", issue(other, signer).public_bytes(DER), raw)
    check(prefix + " encrypted", der, key.private_bytes(PEM, PKCS8, ser.BestAvailableEncryption(b"fixture")))
    check(prefix + " truncated key", der, raw[:-1])
    check(prefix + " trailing key byte", der, raw+b"\0")
    check(prefix + " truncated cert", der[:-1], raw)
    check(prefix + " two DER", der+der, raw)
    check(prefix + " duplicate PEM key", pem, private(key, PEM)*2)
    check(prefix + " nonmatching label", pem, armor(b"RSA PRIVATE KEY", raw))
    check(prefix + " wrong footer", der, private(key, PEM).replace(b"END PRIVATE", b"END EC PRIVATE"))
    check(prefix + " malformed Base64", der, private(key, PEM).replace(b"\n", b"\n*", 1))
    check(prefix + " unknown scheme", der, raw, kind, [leaf], 0xffff, signed=False)
    check(prefix + " wrong scheme", der, raw, kind, [leaf], 0x0804 if kind != 1 else 0x0807, signed=False)
    check(prefix + " insufficient output", der, raw, kind, [leaf], scheme, cap=7, signed=False)
    check(prefix + " no output", der, raw, kind, [leaf], scheme, cap=0, signed=False)
    if not memory_only:
        check(prefix + " file different key", pem, private(other, PEM), files=True)
    return leaf


def curve_cases(peer, signer, ed, ec_key):
    check = peer.check
    der = issue(ed, signer).public_bytes(DER)
    seed = private(ed)
    check("Ed25519 wrong seed", der, change(seed, -1))
    check("Ed25519 wrong nested tag", der, change(seed, 14))
    check("Ed25519 wrong algorithm", der, change(seed, 11))
    check("Ed25519 wrong version", der, change(seed, 4))
    check("Ed25519 missing OCTET STRING", der, b"\x30\x2c"+seed[2:13]+b"\x20"+seed[16:])
    check("Ed25519 indefinite length", der, b"\x30\x80"+seed[2:]+b"\0\0")
    check("Ed25519 overlong DER length", der, b"\x30\x81"+seed[1:])
    check("Ed25519 malformed signature frame", change(der, -65), seed)
    check("Ed25519 unequal algorithm IDs", der.replace(b"\x06\x03\x2b\x65\x70", b"\x06\x03\x2b\x65\x71", 1), seed)
    check("Ed25519 wrong end marker", der, private(ed, PEM).replace(b"END", b"END\0"))
    der = issue(ec_key, signer).public_bytes(DER)
    sec = private(ec_key, DER, TRAD)
    oid = bytes.fromhex("a00a06082a8648ce3d030107")
    assert sec[39:51] == oid and sec[51:57] == bytes.fromhex("a14403420004")
    check("SEC1 point mismatch", der, change(sec, -1))
    check("SEC1 invalid point form", der, change(sec, 56))
    check("SEC1 unused bits", der, change(sec, 55))
    check("SEC1 unsupported curve", der, change(sec, 50))
    check("SEC1 missing parameters", der, b"\x30\x25"+sec[2:39])
    check("SEC1 zero scalar", der, sec[:7]+bytes(32)+sec[39:])
    check("SEC1 large scalar", der, sec[:7]+b"\xff"*32+sec[39:])
    check("SEC1 inconsistent scalar", der, change(sec, 38))
    check("EC PKCS8 inconsistent point", der, change(private(ec_key), -1))
    check("EC PKCS8 unsupported curve", der, change(private(ec_key), 26))
    p384 = ec.generate_private_key(ec.SECP384R1())
    check("unsupported P-384", issue(p384, signer).public_bytes(DER), private(p384))


def rsa_cases(peer, signer, key, odd):
    check = peer.check
    leaf = issue(key, signer)
    der = leaf.public_bytes(DER)
    raw = private(key, DER, TRAD)
    assert raw[:2] == b"\x30\x82"
    # Each INTEGER, including both CRT exponents, has independent checks.
    at = 4
    for field in ("version", "n", "e", "d", "p", "q", "dP", "dQ", "qInv"):
        assert raw[at] == 2
        width = raw[at+1]
        at += 2
        if width >= 128:
            count = width - 128
            width = int.from_bytes(raw[at:at+count], "big")
            at += count
        at += width
        check("RSA altered " + field, der, change(raw, at-1, 2))
    assert at == len(raw)
    # A sign guard followed by a byte with the high bit clear is redundant.
    assert raw[11] == 0 and raw[12] >= 128
    check("RSA nonminimal modulus", der, change(raw, 12, 128))
    weak = rsa.generate_private_key(public_exponent=65537, key_size=1024)
    check("RSA below minimum", issue(weak, signer).public_bytes(DER), private(weak))
    for i in range(3):
        for scheme in (0x0401 + 256*i, 0x0804 + i):
            name = f"RSA {scheme:04x}"
            sig = check(name, der, raw, 1, [leaf], scheme, cap=256)
            if scheme == 0x0804:
                again = check(name + " fresh salt", der, raw, 1, [leaf], scheme)
                assert sig != again
            check(name + " short output", der, raw, 1, [leaf], scheme, cap=255, signed=False)
    odd_leaf = issue(odd, signer)
    check("2049-bit RSA, exponent 3", odd_leaf.public_bytes(DER), private(odd), 1, [odd_leaf], 0x0806, cap=257)


def limits(peer, signer, root, ed, memory_only):
    check = peer.check
    leaf = issue(ed, signer)
    der = leaf.public_bytes(DER)
    pem = leaf.public_bytes(PEM)
    key = private(ed, PEM)
    chain = pem + root.public_bytes(PEM)*15
    check("16 certs", chain, key, 4, [leaf]+[root]*15, 0x0807)
    check("17 certs", chain+pem, key)
    check("bad later block", pem + pem[:-10], key)
    check("malformed later TBS", pem + armor(b"CERTIFICATE", bytes.fromhex("300a30010230010603020001")), key)
    check("empty chain", b"", key)
    check("empty key", der, b"")
    check("exact source limits", pem.ljust(524288), key.ljust(65536), 4, [leaf], 0x0807)
    check("oversize cert", pem.ljust(524289), key)
    check("oversize key", der, key.ljust(65537))
    # A real, signed certificate with a large, opaque extension reaches
    # the exact TLS 1.3 wire budget, then exceeds it by one byte.
    fill = 260000
    fill += 262131 - len(issue(ed, signer, extra=fill).public_bytes(DER))
    big = issue(ed, signer, extra=fill)
    assert len(big.public_bytes(DER)) == 262131
    check("exact wire budget", big.public_bytes(DER), key, 4, [big], 0x0807)
    check("oversize wire", issue(ed, signer, extra=fill+1).public_bytes(DER), key)
    check("oversize multi-wire", big.public_bytes(PEM)+pem, key)
    if memory_only:
        return
    check("file exact limits", pem.ljust(524288), key.ljust(65536), 4, [leaf], 0x0807, files=True)
    check("file oversize cert", pem.ljust(524289), key, files=True)
    check("file oversize key", pem, key.ljust(65537), files=True)
    check("file empty key", pem, b"", files=True)
    check("file empty chain", b"", key, files=True)
    check("file baseline", pem, key, 4, [leaf], 0x0807, files=True)
    folder = peer.key.parent
    fifo = folder / "pipe"
    os.mkfifo(fifo)
    link = folder / "active"
    link.symlink_to(peer.key)
    check("symlink", b"", b"", 4, [leaf], 0x0807, paths=(peer.cert, link))
    for bad in (folder / "missing", folder, fifo):
        check("invalid key file", b"", b"", paths=(peer.cert, bad))
        check("invalid cert file", b"", b"", paths=(bad, peer.key))

    def restrict():
        resource.setrlimit(resource.RLIMIT_NOFILE, (4, 4))
        resource.setrlimit(resource.RLIMIT_AS, (4 << 20, 4 << 20))

    bad = folder / "mismatch"
    bad.write_bytes(private(signer, PEM).ljust(65536))
    bad.chmod(0o600)
    peer.key.write_bytes(key.ljust(65536))
    subprocess.run([peer.exe, peer.cert, peer.key, bad], env={"PATH": ""}, check=True,
                   timeout=30, input=b"", capture_output=True, preexec_fn=restrict)
    peer.cases += 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("peers", nargs="+", type=Path)
    parser.add_argument("--memory-only", action="store_true", help="skip path opens for checked peers")
    parser.add_argument("--no-random", action="store_true", help="exercise checked peers denied randomness")
    args = parser.parse_args()
    signer = ed25519.Ed25519PrivateKey.generate()
    root = issue(signer, signer, ca=True)
    ed = ed25519.Ed25519PrivateKey.generate()
    p256 = ec.generate_private_key(ec.SECP256R1())
    rsa_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    other_rsa = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    odd = rsa.generate_private_key(public_exponent=3, key_size=2049)
    for path in args.peers:
        with TemporaryDirectory() as tmp:
            peer = Peer(path, Path(tmp))
            if args.no_random:
                leaf = issue(rsa_key, signer)
                for scheme in (0x0401, 0x0804):
                    peer.check("random denied", leaf.public_bytes(DER), private(rsa_key),
                               1, [leaf], scheme, signed=False)
            else:
                formats(peer, signer, root, 4, ed, signer, 0x0807, args.memory_only)
                formats(peer, signer, root, 2, p256, ec.generate_private_key(ec.SECP256R1()),
                        0x0403, args.memory_only)
                formats(peer, signer, root, 1, rsa_key, other_rsa, 0x0804, args.memory_only)
                curve_cases(peer, signer, ed, p256)
                rsa_cases(peer, signer, rsa_key, odd)
                limits(peer, signer, root, ed, args.memory_only)
            print(f"Passed {peer.cases} native TLS identity cases ({path.name})")


if __name__ == "__main__":
    main()
