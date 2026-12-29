#!/usr/bin/env python3
"""Reproduce the offline fixtures for libs/fido/tests/pin.flex.

Requires Python cryptography only for regeneration. The scalars, IVs,
tokens and PIN below are public test data. Never use them on a device.
"""
import hashlib
import hmac

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF


def public_key(private):
    return private.public_key().public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
    )[1:]


def encrypt(protocol, key, plaintext, iv):
    prefix = iv if protocol == 2 else b""
    cipher = Cipher(algorithms.AES(key), modes.CBC(prefix or bytes(16))).encryptor()
    return prefix + cipher.update(plaintext) + cipher.finalize()


def requests(public, hashes_by_protocol):
    # Exact canonical CTAP bytes, independent of the Flexscript CBOR codec.
    cose = bytes.fromhex("a501020338182001215820") + public[:32] + b"\x22\x58\x20" + public[32:]
    for mask in (1, 2, 3, 5, 6, 7):
        protocol = 1 if mask in (1, 5) else 2
        encrypted = hashes_by_protocol[protocol]
        for permission in (1, 2):
            yield bytes([0xA2, 1, protocol, 2, 2])
            if mask in (5, 6, 7):
                header = bytes([0xA6, 1, protocol, 2, 9, 3])
                fields = bytes([9, permission, 10, 0x6B]) + b"example.org"
            else:
                header = bytes([0xA4, 1, protocol, 2, 5, 3])
                fields = b""
            yield header + cose + (b"\x06\x50" if protocol == 1 else b"\x06\x58\x20") + encrypted + fields


def main():
    scalar = bytes(range(1, 33))
    client = ec.derive_private_key(int.from_bytes(scalar, "big"), ec.SECP256R1())
    device = ec.derive_private_key(int.from_bytes(scalar[::-1], "big"), ec.SECP256R1())
    z = client.exchange(ec.ECDH(), device.public_key())
    pin = "密碼á7".encode()
    client_hash = bytes(range(32))
    print("peer", public_key(device).hex())
    print("shared x", z.hex())
    encrypted = {}
    for protocol in (1, 2):
        key = hashlib.sha256(z).digest() if protocol == 1 else HKDF(
            hashes.SHA256(), 32, bytes(32), b"CTAP2 AES key"
        ).derive(z)
        encrypted[protocol] = encrypt(
            protocol, key, hashlib.sha256(pin).digest()[:16], bytes(range(16))
        )
        print("AES key", protocol, key.hex())
        print("pinHashEnc", protocol, encrypted[protocol].hex())
        for size in ((16, 32) if protocol == 1 else (32,)):
            token = bytes(range(0x80, 0x80 + size))
            wire = encrypt(protocol, key, token, bytes(range(0xA0, 0xB0)))
            mac = hmac.digest(token, client_hash, "sha256")[:16 * protocol]
            print("encrypted token", protocol, size, wire.hex())
            # Protocol 1 sends only 16 bytes. Compare the entire output
            # buffer so the test also checks the cleared second half.
            print("out32", protocol, size, mac.ljust(32, b"\0").hex())
    corpus = b"".join(requests(public_key(client), encrypted))
    print("request byte count", len(corpus))
    print("request digest", hashlib.sha256(corpus).hexdigest())


if __name__ == "__main__":
    main()
