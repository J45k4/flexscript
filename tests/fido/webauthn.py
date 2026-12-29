"""Cross-check WebAuthn inputs with independently generated credentials."""
from base64 import urlsafe_b64encode
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from reference import Credential, encode

ROOT = Path(__file__).resolve().parents[2]
RP = "example.org"
ORIGIN = "https://login.example.org"


def b64(data):
    return urlsafe_b64encode(data).rstrip(b"=").decode()


def exercise(binary, c):
    def message(action, challenge, client):
        obj = {"type": "webauthn." + action, "challenge": challenge, "origin": ORIGIN, "crossOrigin": False}
        obj.update(client)
        raw = json.dumps(obj, indent=1).encode()
        response = {"clientDataJSON": b64(raw)}
        return {"type": "public-key", "id": b64(c.id), "rawId": b64(c.id), "response": response}, raw

    def check(code, *, uv=1, flags=5, reg_flags=69, counter=2, previous=1, client=None,
              fmt="none", stmt=None, extra=b"", reg_extra=b"", wrong_id=False, cose=None,
              handle=b64(b"account"), change=False, wrong_rp=False, duplicate=False):
        reg, _ = message("create", "registration", {})
        data = c.registration(RP, reg_flags, previous, cose) + reg_extra
        # The browser may serialize the outer map in a different order.
        obj = (b"\xa3" + encode("authData") + encode(data) + encode("fmt") + encode(fmt)
               + encode("attStmt") + encode({} if stmt is None else stmt))
        if duplicate:
            obj = b"\xa4" + obj[1:] + encode("fmt") + encode("none")
        reg["response"]["attestationObject"] = b64(obj)
        login, raw = message("get", "authentication", client or {})
        rp = "another.org" if wrong_rp else RP
        data = sha256(rp.encode()).digest() + bytes([flags]) + counter.to_bytes(4, "big") + extra
        sig = c.sign(data + sha256(raw).digest())
        if change:
            sig = sig[:-1] + bytes([sig[-1] ^ 1])
        if wrong_id:
            login["id"] = login["rawId"] = b64(b"other")
        login["response"].update(authenticatorData=b64(data), signature=b64(sig), userHandle=handle)
        p = subprocess.run([binary, json.dumps(reg), json.dumps(login), str(uv)], env={"PATH": ""},
                           capture_output=True, timeout=10)
        assert p.returncode == code and (code or p.stdout == str(counter).encode()), (
            c.alg, code, p.returncode, p.stdout, p.stderr, flags, reg_flags, client, fmt)

    check(0)
    check(0, counter=0, previous=0, handle=None)
    check(0, counter=0xffffffff, previous=0xfffffffe)
    check(0, uv=0, flags=1, reg_flags=65)
    check(0, flags=133, extra=encode({"test": True}), reg_flags=197, reg_extra=encode({}))
    check(0, flags=29, reg_flags=77)
    check(2, reg_flags=65)
    check(2, reg_flags=5)
    check(2, duplicate=True)
    check(2, stmt={"sig": b"unexpected"})
    check(2, fmt="packed")
    check(2, reg_extra=b"\x00")
    check(2, cose=encode({**c.cose, 3: -999}))
    check(2, cose=encode({**c.cose, -4: bytes(32)}))
    check(2, cose=encode({**c.cose, -2: bytes(32)}))
    unordered = bytes([0xa0 + len(c.cose)]) + b"".join(
        encode(k) + encode(v) for k, v in reversed(list(c.cose.items())))
    check(2, cose=unordered)
    for f in (0, 1, 4, 7, 13, 21, 37, 69, 133):
        check(3, flags=f)
    check(3, handle="eA")
    check(3, handle=123)
    check(3, wrong_id=True)
    check(3, wrong_rp=True)
    check(3, change=True)
    check(3, counter=1)
    check(3, counter=0)
    check(3, extra=b"\x00")
    for bad in ({"type": "webauthn.create"}, {"origin": ORIGIN + ".evil"}, {"challenge": "other"},
                {"crossOrigin": True}, {"crossOrigin": 0}, {"topOrigin": "https://other.example.org"}):
        check(3, client=bad)


def main():
    os.environ["FLEXSCRIPT_LIB"] = str(ROOT / "libs")
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "webauthn"
        for mode in ("direct", "ir"):
            subprocess.run([sys.argv[1], "--native-pipeline", mode, ROOT / "tests/fido/webauthn.flex",
                            "-o", binary], check=True)
            for alg in (-7, -8, -257):
                exercise(binary, Credential(alg))
            print(f"Native WebAuthn ES256, Ed25519, RS256 and rejection cases passed ({mode})")


if __name__ == "__main__":
    main()
