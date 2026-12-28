#!/usr/bin/env python3
"""Test native trust loading with offline fixtures and the installed CA file."""
import argparse
import base64
import os
from pathlib import Path
import re
import resource
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
MIB = 1024 * 1024
BEGIN = b"-----BEGIN CERTIFICATE-----"
END = b"-----END CERTIFICATE-----"
BUNDLES = (
    "/etc/ssl/certs/ca-certificates.crt",
    "/etc/pki/tls/certs/ca-bundle.crt",
    "/etc/ssl/ca-bundle.pem",
    "/etc/pki/tls/cacert.pem",
    "/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem",
    "/etc/ca-certificates/extracted/tls-ca-bundle.pem",
    "/etc/ssl/certs/ca-bundle.crt",
    "/etc/ssl/cert.pem",
)


def pem(der):
    return BEGIN + b"\n" + base64.encodebytes(der) + END + b"\n"


def decode(path):
    raw = path.read_bytes()
    if raw.startswith(b"0"):
        return [raw]
    blocks = re.findall(BEGIN + b"(.*?)" + END, raw, re.DOTALL)
    assert blocks and len(blocks) == raw.count(BEGIN) == raw.count(END)
    return [base64.b64decode(b"".join(block.split()), validate=True) for block in blocks]


def installed():
    for name in BUNDLES:
        path = Path(name)
        if path.exists():
            return path, decode(path)
    path = Path("/etc/ssl/certs")
    files = [p for p in path.glob("*") if re.fullmatch(r"[a-fA-F0-9]{8}\.[0-9]+", p.name)]
    return path, [cert for entry in files for cert in decode(entry)]


def envelope(n):
    # Opaque payloads exercise DER framing and capacity independently of
    # X.509 validation. Long forms deliberately cross each length threshold.
    def tlv(tag, body):
        size = len(body)
        if size < 128:
            length = bytes([size])
        else:
            width = (size.bit_length() + 7) // 8
            length = bytes([128 + width]) + size.to_bytes(width, "big")
        return bytes([tag]) + length + body

    return tlv(48, tlv(48, b"x" * n) + tlv(48, b"\x06\x01\x2a") + tlv(3, b"\0a"))


class Fixture:
    def __init__(self, binary, root):
        self.binary = binary
        self.root = root
        self.env = dict(PATH="", SSL_CERT_FILE=str(root / "override.pem"), SSL_CERT_DIR=str(root))

    def run(self, *args, status=0, limits=None, data=b""):
        def restrict():
            files, memory = limits
            resource.setrlimit(resource.RLIMIT_NOFILE, (files, files))
            resource.setrlimit(resource.RLIMIT_AS, (memory * MIB, memory * MIB))

        result = subprocess.run(
            [self.binary, *args], env=self.env, cwd=self.root, timeout=30,
            input=data, capture_output=True, preexec_fn=restrict if limits else None,
        )
        if result.returncode != status or result.stderr or (status and result.stdout):
            raise AssertionError((str(args)[:256], status, result.returncode,
                                  result.stderr[:256], len(result.stdout)))
        return result.stdout

    def check(self, expected, *args, unordered=False):
        if not expected:
            self.run(*args, status=1)
            return
        buf = self.run(*args)
        got = []
        at = 0
        while at < len(buf):
            n = int.from_bytes(buf[at:at + 8], "little")
            at += 8
            assert 0 < n <= MIB and at + n <= len(buf)
            got.append(buf[at:at + n])
            at += n
        if unordered:
            got, expected = sorted(got), sorted(expected)
        assert got == expected, (args, len(got), len(expected))

    def exercise(self, system, roots):
        a, b = envelope(4), envelope(5)
        first, second = pem(a), pem(b)
        digits = base64.b64encode(a)
        # A conflicting explicit store in the environment must be ignored.
        override = self.root / "override.pem"
        override.write_bytes(first)
        self.check(roots, unordered=system.is_dir())
        if roots and system.is_file():
            self.check(roots, system)
        self.check([a], override)
        self.check([a], override, "0")
        self.check([], "")
        self.check([], "missing-ca.pem")
        self.check([], "a" * 4096)
        for n in range(7):
            assert not self.run("-", data=b"abcdef"[:n], status=int(n != 4))
        source = self.root / "custom.data"
        for raw, expected in (
            (a, [a]), (b, [b]), (first, [a]),
            (b"# source\r\n" + first + b" # two\n" + second.rstrip(), [a, b]),
            (second.replace(b"\n", b"\r\n") + first.replace(b"\n", b"\r"), [b, a]),
            (BEGIN + b"\n" + digits[:7] + b" \t" + digits[7:] + b"\n" + END, [a]),
            (first + first, [a, a]),
        ):
            source.write_bytes(raw)
            self.check(expected, source)
        for raw in (
            b"", b"# no anchors\n", b"garbage", b"0\x00", b"0\x80junk\0\0",
            b"0\x81" + a[1:], a[:-1], a + b"\n", a + b, a[:-2] + b"\x01x",
            BEGIN + b"\n" + END, BEGIN + b"\nAAAA\n" + END, END + b"\n" + first,
            first.replace(b"CERTIFICATE", b"TRUSTED CERTIFICATE"),
            first + second[:-8], first + b"\0", first + b"trailing text",
            first + second.replace(END, BEGIN), first + second.replace(BEGIN, b""),
            first + second.replace(b"\n", b"\n# inside\n", 1),
            first + second.replace(b"\n", b"\n!", 1),
            first + second.replace(b"\n", b"\n=", 1),
            first + b"# bad\0comment", b"#\0hidden\n" + first,
        ):
            source.write_bytes(raw)
            self.check([], source)

        for length in (116, 117, 127, 128, 255, 256, 65535, 65536, MIB - 19, MIB - 18):
            der = envelope(length)
            for raw in (der, pem(der)):
                source.write_bytes(raw)
                self.check([der] if len(der) <= MIB else [], source)
        assert len(envelope(MIB - 19)) == MIB
        source.write_bytes(first * 2048)
        self.check([a] * 2048, source)
        source.write_bytes(first * 2049)
        self.check([], source)
        source.write_bytes(b"#" + b"x" * (8 * MIB - len(first) - 2) + b"\n" + first)
        self.check([a], source)
        with source.open("ab") as stream:
            stream.write(b"\n")
        self.check([], source)

        # File, symlink, hashed names and multiple certificates. Non-CA
        # files and nested directories are ignored. Selected errors abort.
        directory = self.root / "dir"
        directory.mkdir()
        self.check([], directory)
        (directory / "ignore.txt").write_bytes(b"other")
        (directory / ".hidden.pem").write_bytes(b"bad")
        (directory / "deadbeef.r0").write_bytes(b"CRL")
        (directory / "nested").mkdir()
        (directory / "nested" / "bad.pem").write_bytes(b"bad")
        (directory / "test.der").write_bytes(b)
        (directory / "local.CRT").write_bytes(first + second)
        (directory / "1234abcd.0").symlink_to(override)
        (directory / "deadbeef.12").write_bytes(second)
        self.check([a, a, b, b, b], directory, unordered=True)
        self.check([a, b], directory, "hashed", unordered=True)
        (directory / "bad.pem").symlink_to("missing")
        self.check([], directory)
        self.check([a, b], directory, "hashed", unordered=True)
        broken = self.root / "broken"
        broken.mkdir()
        (broken / "broken.cer").write_bytes(first + b"wrong")
        self.check([], broken)
        pipe = self.root / "pipe.pem"
        os.mkfifo(pipe)
        self.check([], pipe)
        (broken / "blocked.crt").symlink_to(pipe)
        self.check([], broken)
        if os.geteuid() != 0:
            denied = self.root / "denied.crt"
            denied.write_bytes(first)
            denied.chmod(0)
            self.check([], denied)
            denied.chmod(0o600)

        # Cumulative bytes and entries have independent ceilings. A long
        # sequence of ignored names must also obey the directory scan cap.
        large = self.root / "large"
        large.mkdir()
        half = large / "one.crt"
        half.write_bytes(b"#" + b"x" * (4 * MIB - len(first) - 2) + b"\n" + first)
        (large / "two.crt").symlink_to(half)
        self.check([a, a], large)
        (large / "three.crt").write_bytes(second)
        self.check([], large)
        many = self.root / "many"
        many.mkdir()
        (many / "valid.pem").write_bytes(first)
        for i in range(8189):  # plus ., .. and valid.pem
            (many / str(i)).touch()
        self.check([a], many)
        (many / "extra").touch()
        self.check([], many)

        # fd 3 for the file/dir, fd 4 for one child. The failed child open
        # and failed mapping must also leave room for the next small load.
        source.write_bytes(first + b"#" + b"x" * MIB + b"\n" + BEGIN)
        valid = self.root / "valid"
        valid.mkdir()
        (valid / "one.crt").write_bytes(first)
        for good, bad, limits in (
            (override, source, (4, 16)), (valid, broken, (5, 16)),
            (override, valid, (4, 16)), (override, valid, (5, 6)),
        ):
            assert not self.run(good, "repeat", bad, limits=limits)


def build(compiler, pipeline, source, binary, safety="raw"):
    env = dict(os.environ, FLEXSCRIPT_LIB=str(ROOT / "libs"))
    subprocess.run([compiler, "--native-pipeline", pipeline, "--native-safety", safety,
                    ROOT / source, "-o", binary], env=env, check=True)
    if shutil.which("readelf"):
        segments = subprocess.check_output(["readelf", "-l", binary])
        assert b"INTERP" not in segments and b"DYNAMIC" not in segments


def main():
    if not __debug__:
        raise SystemExit("Trust fixture checks require Python assertions")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("compiler", nargs="?", default=os.environ.get(
        "FLEXSCRIPT", "flexscript"))
    compiler = parser.parse_args().compiler
    system, roots = installed()
    print(f"Installed CA source {system} ({len(roots)} entries)")
    for pipeline in ("direct", "ir"):
        with tempfile.TemporaryDirectory(prefix="flexscript-trust-") as tmp:
            root = Path(tmp)
            for safety in ("raw", "checked"):
                unit = root / ("unit-" + safety)
                build(compiler, pipeline, "libs/tls/tests/trust.flex", unit, safety)
                subprocess.run([unit], check=True, env={"PATH": ""}, timeout=30)
            binary = root / "trust"
            build(compiler, pipeline, "tests/https/trust.flex", binary)
            Fixture(binary, root).exercise(system, roots)
            print(f"Trust memory, files, directories, discovery and resource limits passed ({pipeline})")


if __name__ == "__main__":
    main()
