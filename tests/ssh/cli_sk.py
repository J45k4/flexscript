"""Cross-check flexssh's public offers and FIDO signing against OpenSSH."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from fixture import temporary_peer

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/fido"))
from virtual import VirtualKey


def check(enroll, client, alg, mode):
    with temporary_peer() as peer:
        token = VirtualKey(alg, mode, rp="ssh:")
        identity = peer.dir / "identity"
        pub = token.run(enroll, "create", identity)
        peer.client.with_suffix(".pub").write_bytes((b"" if mode == "touch" else b"verify-required ") + pub)
        with peer.server(force="printf signed"):
            args = ("ssh", identity, str(peer.port), peer.known, peer.user)
            assert token.run(client, *args) == b"signed" and token.commands[-1] == 2
            # A local assertion failure must never fall back to another login.
            token.fault = "missing-up" if mode == "touch" else "missing-uv"
            assert token.run(client, *args, expected=12) == b"" and token.commands[-1] == 2


def main(compiler):
    if not __debug__:
        raise RuntimeError("Run FIDO tests with assertions enabled")
    with tempfile.TemporaryDirectory() as work:
        enroll, client = Path(work) / "enroll", Path(work) / "client"
        for pipeline in ("ir", "direct"):
            for name, binary in (("fido/peer.flex", enroll), ("ssh/cli-sk.flex", client)):
                subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "tests" / name, "-o", binary],
                               env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            for alg in (-7, -8):
                for mode in ("touch", "pin", "builtin"):
                    check(enroll, client, alg, mode)
            print(f"Passed 12 flexssh virtual security-key and OpenSSH checks ({pipeline})", flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
