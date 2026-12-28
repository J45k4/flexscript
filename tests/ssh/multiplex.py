"""Live channel isolation, rekeys and keepalive exchanges with one OpenSSH peer."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from fixture import temporary_peer


def main(compiler):
    root = Path(__file__).resolve().parents[2]
    with tempfile.TemporaryDirectory() as work, temporary_peer() as peer, peer.server(limit="128K"):
        for pipeline in ("ir", "direct"):
            exe = Path(work) / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline, root / "tests/ssh/multiplex.flex",
                            "-o", exe], env={**os.environ, "FLEXSCRIPT_LIB": str(root / "libs")}, check=True)
            subprocess.run([exe, str(peer.port), peer.known, peer.user, peer.client], env={"PATH": ""},
                           stdin=subprocess.DEVNULL, check=True, timeout=35)
            print(f"Concurrent exec, directional windows, rekeys and OpenSSH keepalives passed ({pipeline})",
                  flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
