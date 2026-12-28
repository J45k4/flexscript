"""Compare generic SSH host trust against isolated ssh-keygen fixtures."""
import base64
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from enroll import hashed
from hosts import host_certificate, host_key, padded


ROOT = Path(__file__).resolve().parents[2]
KINDS = ("ed25519", "ecdsa", "rsa")
NAME = b"[edge.test]:2222"
CA = b"@cert-authority "
REVOKE = b"@revoked "


def decode(key):
    return base64.b64decode(key.split()[1], validate=True)


def row(field, key):
    return field + b" " + key.rstrip() + b"\n"


def large_certificates(tmp):
    # Ed25519 signs to a fixed length. A noncritical extension lets us
    # place valid certificates exactly at and one byte past the wire cap.
    def signed(n):
        extra = ("-O", "extension:padding@fixture.test=" + "x" * n)
        return decode(host_certificate(tmp, "ed25519", "ed25519", extra=extra))

    overhead = len(signed(1)) - 1
    values = [signed(size - overhead) for size in (32768, 32769)]
    if [len(blob) for blob in values] != [32768, 32769]:
        raise AssertionError("unexpected certificate size")
    return values


class Cases:
    def __init__(self, tmp, peer):
        self.tmp = tmp
        self.peer = peer
        self.count = 0

    def check(self, data, blob, ok, host="EdGe.TeSt", port=2222):
        path = self.tmp / "known"
        raw = self.tmp / "public-blob"
        path.write_bytes(data)
        raw.write_bytes(blob)
        proc = subprocess.run([self.peer, path, host, str(port), raw], cwd=self.tmp, timeout=10,
                              env={"HOME": str(self.tmp), "PATH": ""}, stdin=subprocess.DEVNULL,
                              capture_output=True)
        if proc.returncode != int(not ok) or proc.stdout or proc.stderr:
            raise AssertionError((self.peer.name, self.count, host, port, ok, proc.returncode,
                                  data[:120], blob[:48], proc.stdout, proc.stderr))
        if path.read_bytes() != data or raw.read_bytes() != blob:
            raise AssertionError("read-only check modified the supplied files")
        self.count += 1

    def plain(self, key, other):
        blob = decode(key)
        good = row(NAME, key)
        for field in (NAME, hashed(NAME), b"[*.test]:2222,![dev.test]:2222", b"elsewhere,*"):
            trust = row(field, key)
            revoked = row(REVOKE + field, key)
            self.check(trust, blob, True)
            self.check(row(CA + field, key), blob, False)
            self.check(trust + revoked, blob, False)
            self.check(revoked + trust, blob, False)
            self.check(trust + row(REVOKE + field, other), blob, True)
        self.check(row(b"*,!" + NAME, key), blob, False)
        self.check(good, blob, False, port=22)
        self.check(good, blob, False, host="other.test")
        self.check(good, decode(other), False)
        self.check(row(b"EDGE.TEST", key), blob, True, port=22)
        self.check(padded(good, 1048576), blob, True)
        self.check(padded(good, 1048577), blob, False)
        for bad in (blob[:3], blob[:-1], blob + b"\0", bytes(32769)):
            self.check(good, bad, False)
        for bad in (blob[:-1], blob + b"\0"):
            malformed = key.split()[0] + b" " + base64.b64encode(bad)
            self.check(good + row(REVOKE + b"*", malformed), blob, False)
        self.check(good + row(b"*", b"ssh-other " + key.split()[1]), blob, False)

    def certified(self, cert, key, issuer, other):
        blob = decode(cert)
        good = row(CA + NAME, issuer)
        for field in (NAME, hashed(NAME), b"[*.test]:2222,![dev.test]:2222"):
            self.check(row(CA + field, issuer), blob, True)
        for match in (issuer, key, cert):
            revoked = row(REVOKE + hashed(NAME), match)
            self.check(good + revoked, blob, False)
            self.check(revoked + good, blob, False)
            self.check(good + row(REVOKE + b"*,!" + NAME, match), blob, True)
        self.check(good + row(REVOKE + b"*", other), blob, True)
        self.check(row(CA + b"*,!" + NAME, issuer), blob, False)
        self.check(row(CA + b"*", other) + row(b"*", issuer), blob, False)
        self.check(row(b"*", key) + row(b"*", cert), blob, False)
        self.check(good, decode(key), False)
        self.check(good, decode(issuer), False)
        self.check(good, blob, False, port=22)
        self.check(row(CA + b"*", issuer), blob, False, host="wrong.test")
        self.check(row(CA + b"edge.test", issuer), blob, True, port=22)
        self.check(row(CA + hashed(b"[2001:db8::1]:65535"), issuer), blob, True,
                   host="2001:DB8::1", port=65535)
        self.check(good + b"@revoked *\n", blob, False)
        self.check(good + row(REVOKE + b"|1|bad|bad", issuer), blob, False)
        for bad in (blob[:-1], blob + b"\0", blob[:-1] + bytes([blob[-1] ^ 1])):
            self.check(good, bad, False)


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flex-host-trust-") as directory:
        tmp = Path(directory)
        keys = {kind: host_key(tmp, kind, kind) for kind in KINDS}
        cas = {kind: host_key(tmp, "ca-" + kind, kind) for kind in KINDS}
        others = {kind: host_key(tmp, "other-" + kind, kind) for kind in KINDS}
        certs = {(kind, ca): host_certificate(tmp, kind, ca) for kind in KINDS for ca in KINDS}
        sha256 = host_certificate(tmp, "ed25519", "rsa", extra=("-t", "rsa-sha2-256"))
        full, oversized = large_certificates(tmp)
        invalid = [host_certificate(tmp, "ed25519", "ed25519", **options) for options in
                   ({"validity": "-2h:-1h"}, {"validity": "+1h:+2h"}, {"host": False},
                    {"principals": "*.test"}, {"principals": ""},
                    {"extra": ("-O", "critical:unsupported=1")})]
        for pipeline in ("ir", "direct"):
            peer = tmp / pipeline
            # A checked process without clock access must still accept a
            # matching ordinary key and reject even an unexpired certificate.
            for flags, args in ((["--native-safety", "checked"], ["--no-clock"]),
                                (["--native-safety", "checked", "--native-allow", "clock"], []),
                                ([], [])):
                subprocess.run([compiler, "--native-pipeline", pipeline, *flags,
                                ROOT / "libs/ssh/tests/host-trust.flex", "-o", peer],
                               env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
                subprocess.run([peer, *args], env={"HOME": directory, "PATH": ""}, timeout=10, check=True)
            cases = Cases(tmp, peer)
            for kind in KINDS:
                cases.plain(keys[kind], cas[kind])
                for ca in KINDS:
                    cases.certified(certs[kind, ca], keys[kind], cas[ca], others[ca])
            cases.check(row(CA + NAME, cas["rsa"]), decode(sha256), True)
            authority = row(CA + NAME, cas["ed25519"])
            cases.check(authority, full, True)
            cases.check(authority + row(REVOKE + NAME, keys["ed25519"]), full, False)
            cases.check(authority, oversized, False)
            for bad in invalid:
                cases.check(row(CA + b"*", cas["ed25519"]), decode(bad), False)
            print(f"Passed {cases.count} host key and CA checks on disk and in memory ({pipeline})")


if __name__ == "__main__":
    main()
