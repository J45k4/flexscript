#!/usr/bin/env python3
"""Reproduce the offline TLS_AES_256_GCM_SHA384 vectors in the native test.

Run without arguments to print the Flexscript fixture, or with --check to
compare it. Only this regeneration step needs Python cryptography. All keys
are public test material. No TLS implementation or network is consulted.
"""

import hashlib
import hmac
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDFExpand


ROOT = Path(__file__).resolve().parents[2]
SUITE = b"\x13\x02"
VERSION = b"\x03\x03"
SID = bytes(range(32, 64))
COOKIE = b"\x00\x17\xff\x90"
HRR = bytes.fromhex("cf21ad74e59a6111be1d8c021e65b891c2a211167abb8c5e079e09e2c8a8339c")
ZERO = bytes(48)
CLIENT = ec.derive_private_key(int.from_bytes(bytes(range(1, 33)), "big"), ec.SECP256R1())
SERVER = ec.derive_private_key(int.from_bytes(bytes(range(65, 97)), "big"), ec.SECP256R1())


def u16(value):
    return value.to_bytes(2, "big")


def vector(data, width=2):
    return len(data).to_bytes(width, "big") + data


def extension(kind, data):
    return u16(kind) + vector(data)


def handshake(kind, data):
    return bytes([kind]) + vector(data, 3)


def record(kind, data):
    return bytes([kind]) + VERSION + vector(data)


def point(key):
    public = key.public_key().public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
    )
    return u16(23) + vector(public)


def client_hello(cookie=b""):
    names = vector(b"\0" + vector(b"server.test"))
    algorithms = bytes.fromhex("0403050308070804080508060401050106010603")
    extensions = (
        extension(0, names)
        + extension(43, b"\x02\x03\x04")
        + extension(10, vector(u16(29) + u16(23)))
        + extension(13, vector(algorithms))
        + extension(16, vector(b"\x02h2\x08http/1.1"))
        + extension(51, vector(point(CLIENT)))
    )
    if cookie:
        extensions += extension(44, vector(cookie))
    prefix = VERSION + bytes(range(32)) + vector(SID, 1) + vector(SUITE) + b"\x01\x00"
    return handshake(1, prefix + vector(extensions))


def server_hello(retry):
    random = HRR if retry else bytes(range(96, 128))
    prefix = VERSION + random + vector(SID, 1) + SUITE + b"\0"
    share = extension(44, vector(COOKIE)) if retry else extension(51, point(SERVER))
    return handshake(2, prefix + vector(extension(43, u16(0x0304)) + share))


def digest(data):
    return hashlib.sha384(data).digest()


def extract(salt, key):
    return hmac.digest(salt, key, "sha384")


def expand(secret, label, context=b"", size=48):
    info = u16(size) + vector(b"tls13 " + label, 1) + vector(context, 1)
    return HKDFExpand(hashes.SHA384(), size, info).derive(secret)


def seal(secret, seq, kind, fragment, padding=0):
    key = expand(secret, b"key", size=32)
    iv = expand(secret, b"iv", size=12)
    nonce = (int.from_bytes(iv, "big") ^ seq).to_bytes(12, "big")
    plain = fragment + bytes([kind]) + bytes(padding)
    aad = b"\x17" + VERSION + u16(len(plain) + 16)
    return aad + AESGCM(key).encrypt(nonce, plain, aad)


def finished(secret, transcript):
    return handshake(20, extract(expand(secret, b"finished"), digest(transcript)))


def altered(data):
    return data[:-1] + bytes([data[-1] ^ 1])


def key_schedule(transcript):
    early = extract(ZERO, ZERO)
    ecdhe = SERVER.exchange(ec.ECDH(), CLIENT.public_key())
    hs = extract(expand(early, b"derived", digest(b"")), ecdhe)
    tx = expand(hs, b"c hs traffic", digest(transcript))
    rx = expand(hs, b"s hs traffic", digest(transcript))
    master = extract(expand(hs, b"derived", digest(b"")), ZERO)
    return tx, rx, master


def p521_identity():
    # Separate deterministic credentials for a P-521 CertificateVerify.
    # The issuer's Ed25519 key signs only disposable test certificates.
    issuer = ed25519.Ed25519PrivateKey.from_private_bytes(bytes(range(128, 160)))
    signing = ec.derive_private_key(int.from_bytes(bytes(range(1, 66)), "big"), ec.SECP521R1())
    ca_name = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, "P-521 fixture CA")])
    subject = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, "server.test")])

    def certificate(name, key, ca):
        body = (
            x509.CertificateBuilder().subject_name(name).issuer_name(ca_name)
            .public_key(key.public_key()).serial_number(1 if ca else 2)
            .not_valid_before(datetime(2025, 1, 1, tzinfo=timezone.utc))
            .not_valid_after(datetime(2035, 1, 1, tzinfo=timezone.utc))
            .add_extension(x509.BasicConstraints(ca, 0 if ca else None), critical=True)
            .add_extension(x509.KeyUsage(not ca, False, False, False, False, ca, ca, False, False),
                           critical=True)
            .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
            .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(issuer.public_key()),
                           critical=False)
        )
        if not ca:
            body = body.add_extension(x509.SubjectAlternativeName([x509.DNSName("server.test")]),
                                      critical=False)
            body = body.add_extension(x509.ExtendedKeyUsage([x509.ExtendedKeyUsageOID.SERVER_AUTH]),
                                      critical=False)
        return body.sign(issuer, None).public_bytes(serialization.Encoding.DER)

    return certificate(ca_name, issuer, True), certificate(subject, signing, False), signing


def p521_vectors():
    authority, leaf, signing = p521_identity()
    yield "p521_root", authority
    hello = server_hello(False)
    transcript = client_hello() + hello
    tx, rx, _ = key_schedule(transcript)
    ee = handshake(8, vector(extension(16, vector(b"\x08http/1.1"))))
    cert = handshake(11, b"\0" + vector(vector(leaf, 3) + vector(b""), 3))
    transcript += ee + cert
    signed = b" " * 64 + b"TLS 1.3, server CertificateVerify\0" + digest(transcript)
    signature = signing.sign(signed, ec.ECDSA(hashes.SHA512(), deterministic_signing=True))
    cv = handshake(15, u16(0x0603) + vector(signature))
    transcript += cv
    fin = finished(rx, transcript)
    yield "p521_flight", record(22, hello) + seal(rx, 0, 22, ee + cert + cv + fin, 2)
    yield "p521_finished", seal(tx, 0, 22, finished(tx, transcript + fin))


def vectors():
    # Read only the public leaf from the shared, disposable test credentials.
    fixture = (ROOT / "libs/crypto/tests/fixtures/tls13.flex").read_text()
    leaf = bytes.fromhex(re.search(r'fn trace_ed\(p\).*?crypto_unhex\("([a-f0-9]+)"', fixture, re.S)[1])
    issuer = x509.load_der_x509_certificate(leaf).issuer.public_bytes()
    signing = ed25519.Ed25519PrivateKey.from_private_bytes(bytes(range(1, 33)))

    retry = server_hello(True)
    yield "retry", record(22, retry)
    second = client_hello(COOKIE)
    transcript = handshake(254, digest(client_hello())) + retry + second
    yield "retry_hash", digest(transcript)
    hello = server_hello(False)
    yield "hello", record(22, hello[:2]) + record(22, hello[2:]) + record(20, b"\x01")
    transcript += hello
    tx, rx, master = key_schedule(transcript)
    yield "handshake_keys", tx + rx

    ee = handshake(8, vector(
        extension(0, b"") + extension(16, vector(b"\x02h2")) + extension(10, vector(u16(23)))
    ))
    request = handshake(13, b"\0" + vector(
        extension(13, vector(bytes.fromhex("080405030807")))
        + extension(47, vector(vector(issuer)))
        + extension(48, vector(b""))
        + extension(0xaaaa, b"unknown")
    ))
    cert = handshake(11, b"\0" + vector(vector(leaf, 3) + vector(b""), 3))
    auth = ee + request + cert
    transcript += auth
    yield "certificates", (
        seal(rx, 0, 22, auth[:3], 8)
        + seal(rx, 1, 22, auth[3:53])
        + seal(rx, 2, 22, auth[53:], 3)
    )
    signed = b" " * 64 + b"TLS 1.3, server CertificateVerify\0" + digest(transcript)
    cv = handshake(15, u16(0x0807) + vector(signing.sign(signed)))
    transcript += cv
    fin = finished(rx, transcript)
    # These are genuine, authenticated records with bad handshake contents.
    yield "bad_signature", seal(rx, 3, 22, altered(cv))
    yield "bad_finished", seal(rx, 3, 22, cv + altered(fin))
    yield "verified", seal(rx, 3, 22, cv + fin)
    transcript += fin
    empty = handshake(11, bytes(4))
    yield "client_finished", seal(tx, 0, 22, empty + finished(tx, transcript + empty))

    tx = expand(master, b"c ap traffic", digest(transcript))
    rx = expand(master, b"s ap traffic", digest(transcript))
    ticket = handshake(4, bytes.fromhex("0000003c01020304") + vector(b"N", 1)
                       + vector(b"ticket") + vector(extension(42, bytes(4))))
    yield "update", (seal(rx, 0, 22, ticket[:1]) +
                     seal(rx, 1, 22, ticket[1:] + handshake(24, b"\x01")))
    yield "response", seal(tx, 0, 22, handshake(24, b"\x00"))
    tx = expand(tx, b"traffic upd")
    rx = expand(rx, b"traffic upd")
    yield "application", seal(rx, 0, 23, b"native\0tls", 37)
    yield "echo", seal(tx, 0, 23, b"native\0tls")
    yield "peer_close", seal(rx, 1, 21, b"\x01\x00")
    yield "local_close", seal(tx, 1, 21, b"\x01\x00")
    yield from p521_vectors()


def render():
    lines = ["// Begin offline vectors from tests/https/v13-reference.py"]
    for name, data in vectors():
        lines += [f"fn v13_kat_{name}(p) {{",
                  f'    return crypto_unhex("{data.hex()}",{2*len(data)},p,{len(data)});',
                  "}"]
    return "\n".join(lines + ["// End offline vectors", ""])


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        if render() not in (ROOT / "libs/tls/tests/v13.flex").read_text():
            raise SystemExit("TLS 1.3 vectors differ from the reference")
        print("TLS 1.3 reference vectors match")
    elif len(sys.argv) == 1:
        print(render(), end="")
    else:
        raise SystemExit("usage: v13-reference.py [--check]")
