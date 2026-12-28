"""Independent test-only CBOR and WebAuthn fixtures, never linked by clients."""
from hashlib import sha256
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, padding, rsa


def prefix(kind, count):
    if count < 24:
        return bytes([kind * 32 + count])
    size = next(n for n in (1, 2, 4, 8) if count < 1 << (n * 8))
    return bytes([kind * 32 + 23 + size.bit_length()]) + count.to_bytes(size, "big")


def encode(value):
    if value is False or value is True:
        return bytes([244 + value])
    if isinstance(value, int):
        return prefix(0, value) if value >= 0 else prefix(1, ~value)
    if isinstance(value, bytes):
        return prefix(2, len(value)) + value
    if isinstance(value, str):
        data = value.encode()
        return prefix(3, len(data)) + data
    if isinstance(value, list):
        return prefix(4, len(value)) + b"".join(map(encode, value))
    if isinstance(value, dict):
        pairs = sorted((encode(k), encode(v)) for k, v in value.items())
        return prefix(5, len(pairs)) + b"".join(k + v for k, v in pairs)
    raise TypeError(value)


def item(buf):
    kind, n = divmod(buf.pop(0), 32)
    if kind == 7:
        assert n in (20, 21)
        return n == 21
    if n >= 24:
        assert n <= 27
        size = 1 << (n - 24)
        n = int.from_bytes(buf[:size], "big")
        del buf[:size]
    if kind <= 1:
        return n if not kind else ~n
    if kind <= 3:
        assert n <= len(buf)
        raw = bytes(buf[:n])
        del buf[:n]
        return raw if kind == 2 else raw.decode()
    if kind == 4:
        return [item(buf) for _ in range(n)]
    assert kind == 5
    return {item(buf): item(buf) for _ in range(n)}


def decode(wire):
    buf = bytearray(wire)
    value = item(buf)
    assert not buf and encode(value) == wire, "unexpected CBOR encoding"
    return value


def ec_key(private, alg):
    point = private.public_key().public_numbers()
    return {1: 2, 3: alg, -1: 1, -2: point.x.to_bytes(32, "big"), -3: point.y.to_bytes(32, "big")}


class Credential:
    def __init__(self, alg):
        self.alg = alg
        self.id = bytes(range(96))
        if alg == -8:
            self.key = ed25519.Ed25519PrivateKey.generate()
            public = self.key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
            self.cose = {1: 1, 3: alg, -1: 6, -2: public}
        elif alg == -7:
            self.key = ec.generate_private_key(ec.SECP256R1())
            self.cose = ec_key(self.key, alg)
        else:
            assert alg == -257
            self.key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
            modulus = self.key.public_key().public_numbers().n.to_bytes(256, "big")
            self.cose = {1: 3, 3: alg, -1: modulus, -2: b"\x01\x00\x01"}

    def sign(self, data):
        if self.alg == -8:
            return self.key.sign(data)
        if self.alg == -7:
            return self.key.sign(data, ec.ECDSA(hashes.SHA256()))
        return self.key.sign(data, padding.PKCS1v15(), hashes.SHA256())

    def registration(self, rp, flags=69, counter=1, key=None):
        return (sha256(rp.encode()).digest() + bytes([flags]) + counter.to_bytes(4, "big")
                + bytes(16) + len(self.id).to_bytes(2, "big") + self.id
                + (encode(self.cose) if key is None else key))
