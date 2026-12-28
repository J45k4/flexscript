"""An independent CTAP2 authenticator speaking actual 64-byte HID reports."""
from hashlib import sha256
import hmac
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys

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
