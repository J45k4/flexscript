"""Check actual SSH key exchange and delayed compression across rekeys."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from cli import Client, ROOT
from fixture import temporary_peer, trust
from interop import NATIVE, line, stop


CLASSIC = "curve25519-sha256"
HYBRID = "mlkem768x25519-sha256"
ZLIB = "zlib@openssh.com"
# Retain a large incompressible region so even a compressed stream must rekey.
DATA = (b"profile test\x00" * 4096 + hashlib.shake_256(b"fixture").digest(135091)
        + bytes(range(256)) * 300 + b"\x00end\xff")


def selections(log, name, compression):
    for marker, choice in ((b"kex: algorithm: ", name.encode()),
                           (b" compression: ", compression.encode())):
        seen = [entry.split(marker, 1)[1].split()[0] for entry in log.splitlines()
                if marker in entry and b"kex:" in entry]
        assert len(seen) >= 2 and set(seen) == {choice}, (marker, seen, log[-1200:])
    for message in (b"SSH2_MSG_NEWKEYS sent", b"SSH2_MSG_NEWKEYS received"):
        assert log.count(message) >= 2, (message, log[-1200:])


def client_test(exe, available):
    with temporary_peer() as f:
        c = Client(exe, f)
        server_list = ",".join(available)
        with f.server(limit="32K", force="/bin/cat",
                      options=(f"KexAlgorithms {server_list}", "LogLevel DEBUG2", "Compression yes")):
            log = f.dir / "sshd.log"
            orders = [(name, name) for name in available]
            if HYBRID in available:
                orders += [(server_list, CLASSIC), (None, HYBRID)]
            for requested, name in orders:
                for compressed in (False, True):
                    flags = ["-C"] if compressed else []
                    if requested:
                        flags += [f"-oKexAlgorithms={requested}"]
                    offset = log.stat().st_size
                    p = c.run("-vT", *flags, "box", "cat", data=DATA, out=DATA, err=None)
                    setting = b"yes" if compressed else b"no"
                    assert b"Key exchange " + name.encode() + b"\n" in p.stderr, p.stderr
                    assert b"Compression tx " + setting + b" rx " + setting + b"\n" in p.stderr
                    selections(log.read_bytes()[offset:], name, ZLIB if compressed else "none")
        with f.server(options=(f"KexAlgorithms {CLASSIC}", "Compression no")):
            p = c.run("-vC", "box", "printf classic", out=b"classic", err=None)
            assert b"Key exchange " + CLASSIC.encode() in p.stderr and b"Compression tx no rx no" in p.stderr
            p = c.run("-oKexAlgorithms=" + HYBRID, "box", "printf forbidden", code=255, err=None)
            assert b"key exchange failed" in p.stderr, p.stderr
            assert (f.dir / "sshd.log").read_bytes().count(b"Accepted publickey for ") == 1


def server_test(exe, client, available):
    with temporary_peer() as f:
        for name in (CLASSIC, HYBRID):
            for native in (True, False):
                if not native and name not in available:
                    continue
                args = [exe, "0", f.host, f.user, f.client.with_suffix(".pub")]
                with subprocess.Popen(args, env=NATIVE, stdin=subprocess.DEVNULL,
                                      stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
                    try:
                        port = int(line(proc.stdout))
                        trust(f.known, f.address, port, f.host.with_suffix(".pub"))
                        options = ["-C", "-T", "-p", str(port), "-oBatchMode=yes", "-oStrictHostKeyChecking=yes",
                                   f"-oKexAlgorithms={name}", f"-oUserKnownHostsFile={f.known}",
                                   "-i", f.client, f"{f.user}@{f.address}", "echo"]
                        if native:
                            args = [client, "-Fnone", "-v", *options]
                            env = {"HOME": str(f.dir), "USER": f.user, "PATH": ""}
                        else:
                            args = ["ssh", "-vv", "-F", "/dev/null", "-oGlobalKnownHostsFile=/dev/null",
                                    "-oRekeyLimit=32K", "-oIdentityAgent=none", "-oIdentitiesOnly=yes", *options]
                            env = {"PATH": os.defpath, "LANG": "C"}
                        p = subprocess.run(args, input=DATA, env=env, capture_output=True, timeout=30)
                        assert not p.returncode and p.stdout == DATA, (p.returncode, len(p.stdout), p.stderr[-1200:])
                        assert not proc.wait(10) and not proc.stderr.read()
                        if native:
                            assert b"Key exchange " + name.encode() in p.stderr, p.stderr
                            assert b"Compression tx yes rx yes" in p.stderr, p.stderr
                        else:
                            selections(p.stderr, name, ZLIB)
                    finally:
                        stop(proc)


def peer_algorithms():
    available = [CLASSIC]
    if HYBRID in subprocess.check_output(["ssh", "-Q", "kex"], text=True).splitlines():
        available.append(HYBRID)
    else:
        print("OpenSSH lacks ML-KEM hybrid support, testing hybrid with two native peers")
    return available


def main(compiler):
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    available = peer_algorithms()
    with tempfile.TemporaryDirectory() as work:
        for pipeline in ("ir", "direct"):
            client, server = Path(work) / "flexssh", Path(work) / "server"
            for source, target in (("client", client), ("echo-server", server)):
                subprocess.run([compiler, "--native-pipeline", pipeline,
                                ROOT / "libs/ssh/examples" / (source + ".flex"), "-o", target],
                               env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            client_test(client, available)
            server_test(server, client, available)
            print(f"Passed SSH KEX, compression and rekey checks in both roles ({pipeline})", flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
