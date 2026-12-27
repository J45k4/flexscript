"""Reproduce the native AEAD test digests with an independent provider.

Only regenerating fixtures uses Python cryptography. CI and the native test
need neither this script nor the provider.
"""
import hashlib
import struct

from cryptography.hazmat.primitives.ciphers.aead import AESGCM, ChaCha20Poly1305


def lengths():
    yield from range(256)
    yield from (256 + i * 457 % 1024 for i in range(256, 480))
    for power in range(6, 17):
        for delta in (-1, 0, 1):
            n = 2 ** power + delta
            if n <= 65536:
                yield n


def digest(mode, cipher, key_size):
    result = hashlib.sha256()
    for i, size in enumerate(lengths()):
        ad_size = 8192 if i == 511 else i * 163 % 257
        data = hashlib.shake_128(struct.pack("<II", mode, i)).digest(
            key_size + 12 + ad_size + size
        )
        key, nonce, rest = data[:key_size], data[key_size:key_size + 12], data[key_size + 12:]
        result.update(cipher(key).encrypt(nonce, rest[ad_size:], rest[:ad_size]))
    return result.hexdigest()


if __name__ == "__main__":
    for mode, (cipher, size) in enumerate(((AESGCM, 16), (AESGCM, 32), (ChaCha20Poly1305, 32))):
        print(cipher.__name__, size, digest(mode, cipher, size))
