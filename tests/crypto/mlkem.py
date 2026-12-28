"""Compare native ML-KEM-768 with OpenSSL and optional NIST ACVP files."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
# id-alg-ml-kem-768, no algorithm parameters. The PKCS#8 private key
# contains only the expanded key so OpenSSL must import the native dk.
SPKI = bytes.fromhex("308204b2300b0609608648016503040402038204a100")
PKCS8 = bytes.fromhex("30820978020100300b06096086480165030404020482096404820960")


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def request(peer, op, data=b"", valid=True):
    proc = subprocess.run([peer], input=op + data, capture_output=True,
                          env={"PATH": ""}, timeout=15)
    if not valid:
        check(proc.returncode == 10 and not proc.stdout, f"{op!r} accepted invalid key")
        return
    size = {b"G": 3584, b"K": 3584, b"M": 1120, b"E": 1120, b"D": 32}[op]
    check(proc.returncode == 0, f"{op!r} exited with {proc.returncode}")
    check(len(proc.stdout) == size, f"{op!r} returned {len(proc.stdout)} bytes")
    return proc.stdout


def openssl(*args, data=b""):
    return subprocess.run(["openssl", *args], input=data, stdout=subprocess.PIPE,
                          check=True, timeout=15).stdout


def exchanges(peer, path):
    pub = path / "public.der"
    priv = path / "private.der"
    secret = path / "secret"

    def encap(*options):
        ct = openssl("pkeyutl", "-encap", "-pubin", "-inkey", pub,
                     "-keyform", "DER", "-secret", secret, *options)
        key = secret.read_bytes()
        check(len(ct) == 1088 and len(key) == 32, "unexpected OpenSSL output size")
        return ct, key

    def decap(ct):
        return openssl("pkeyutl", "-decap", "-inkey", priv, "-keyform", "DER", data=ct)

    # The deterministic seeds and messages are public test fixtures.
    for seed, msg in ((bytes(64), bytes(32)), (bytes(range(64)), bytes(range(32))),
                      (b"\xff" * 64, b"\xff" * 32)):
        der = openssl("genpkey", "-algorithm", "ML-KEM-768", "-outform", "DER",
                      "-pkeyopt", "hexseed:" + seed.hex())
        priv.write_bytes(der)
        public = openssl("pkey", "-inform", "DER", "-in", priv, "-pubout", "-outform", "DER")
        pub.write_bytes(public)
        keys = request(peer, b"G", seed)
        ek, dk = keys[:1184], keys[1184:]
        check(public == SPKI + ek, "OpenSSL public key differs")
        check(der.endswith(bytes.fromhex("04820960") + dk), "OpenSSL expanded key differs")
        ct, key = encap("-pkeyopt", "hexikme:" + msg.hex())
        check(request(peer, b"M", ek + msg) == ct + key, "deterministic encapsulation differs")
        check(request(peer, b"D", dk + ct) == key, "OpenSSL to native decapsulation differs")
        response = request(peer, b"E", ek)
        check(decap(response[:1088]) == response[1088:], "native to OpenSSL decapsulation differs")

    # Import the native randomly generated public and expanded private keys.
    keys = request(peer, b"K")
    ek, dk = keys[:1184], keys[1184:]
    pub.write_bytes(SPKI + ek)
    priv.write_bytes(PKCS8 + dk)
    ct, key = encap()
    check(request(peer, b"D", dk + ct) == key, "random OpenSSL to native exchange differs")
    response = request(peer, b"E", ek)
    check(decap(response[:1088]) == response[1088:], "random native to OpenSSL exchange differs")
    # Include every u-component boundary and the ends of the v encoding.
    modified = [bytes(1088), b"\xff" * 1088]
    for i in (0, 319, 320, 639, 640, 959, 960, 1087):
        modified.append(ct[:i] + bytes([ct[i] ^ 0x80]) + ct[i+1:])
    for changed in modified:
        expected = hashlib.shake_256(dk[-32:] + changed).digest(32)
        check(request(peer, b"D", dk + changed) == expected, "native implicit rejection differs")
        check(decap(changed) == expected, "OpenSSL implicit rejection differs")


def acvp(peer, files):
    counts = {}
    for file in files:
        vectors = json.loads(file.read_bytes())
        check(vectors["algorithm"] == "ML-KEM" and vectors["revision"] == "FIPS203",
              f"unexpected vector format in {file}")
        for group in vectors["testGroups"]:
            if group["parameterSet"] != "ML-KEM-768":
                continue
            op = group.get("function", vectors["mode"])
            for case in group["tests"]:
                def raw(*fields):
                    return b"".join(bytes.fromhex(case[name]) for name in fields)

                label = f"{op} ACVP tcId {case['tcId']}"
                if op == "keyGen":
                    check(request(peer, b"G", raw("d", "z")) == raw("ek", "dk"), label)
                elif op == "encapsulation":
                    check(request(peer, b"M", raw("ek", "m")) == raw("c", "k"), label)
                    check(request(peer, b"D", raw("dk", "c")) == raw("k"), label)
                elif op == "decapsulation":
                    # The expected key also covers the modified-ciphertext cases.
                    check(request(peer, b"D", raw("dk", "c")) == raw("k"), label)
                elif op == "encapsulationKeyCheck":
                    request(peer, b"E", raw("ek"), case["testPassed"])
                elif op == "decapsulationKeyCheck":
                    request(peer, b"D", raw("dk") + bytes(1088), case["testPassed"])
                else:
                    raise ValueError(f"unknown ACVP operation {op}")
                counts[op] = counts.get(op, 0) + 1
    check(counts == {"keyGen": 25, "encapsulation": 25, "decapsulation": 10,
                     "encapsulationKeyCheck": 10, "decapsulationKeyCheck": 10},
          f"unexpected ACVP test counts {counts}")
    return sum(counts.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("compiler", nargs="?", default=os.environ.get("FLEXSCRIPT", "flexscript"))
    parser.add_argument("--acvp", type=Path, nargs=2, metavar=("KEYGEN", "ENCAPDECAP"),
                        help="also check both NIST internalProjection.json files")
    args = parser.parse_args()
    env = dict(os.environ, FLEXSCRIPT_LIB=str(ROOT / "libs"))
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp)
        peer = path / "peer"
        for pipeline in ("ir", "direct"):
            subprocess.run([args.compiler, "--native-pipeline", pipeline,
                            Path(__file__).with_name("mlkem-peer.flex"), "-o", peer],
                           env=env, check=True)
            exchanges(peer, path)
            print(f"Passed ML-KEM-768 OpenSSL exchanges and implicit rejection ({pipeline})")
            if args.acvp:
                count = acvp(peer, args.acvp)
                print(f"Passed {count} NIST ML-KEM-768 cases ({pipeline})")


if __name__ == "__main__":
    main()
