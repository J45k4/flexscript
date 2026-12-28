"""Exercise persistent HTTP/2 connections and independent HTTPS requests."""
import argparse
import json
from pathlib import Path
import resource
import subprocess
import tempfile

from peers import Authority, V12, V13

assert __debug__


def constrain():
    # Too few descriptors for a leak across requests. Bound memory in
    # the Flexscript process only, leaving the independent peer unaffected.
    resource.setrlimit(resource.RLIMIT_NOFILE, (8, 8))
    resource.setrlimit(resource.RLIMIT_AS, (32 << 20, 32 << 20))


def check(exe, ca, reuse=False):
    peer = Path(__file__).with_name("web-peer.cjs")
    server = subprocess.Popen(["node", str(peer), *ca.identity("rsa")], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True)
    try:
        port = int(server.stdout.readline())
        origin = f"https://localhost:{port}"
        if reuse:
            proc = subprocess.run([exe, ca.ca, ca.other, origin + "/a/b/start",
                                   origin + "/a/next?ok=2", origin + "/"],
                                  env={"PATH": ""}, capture_output=True, timeout=60, preexec_fn=constrain)
            assert not proc.returncode and not proc.stdout and not proc.stderr, (exe, proc)
        else:
            for version in (V12, V13):
                proc = subprocess.run([exe, ca.ca, origin, str(int(version))],
                                      env={"PATH": ""}, capture_output=True, timeout=16, preexec_fn=constrain)
                assert not proc.returncode and not proc.stdout and not proc.stderr, (exe, version, proc)
        server.stdin.write("finish\n")
        server.stdin.flush()
        records = json.loads(server.stdout.readline())
        assert server.wait(timeout=5) == 0
        if reuse:
            assert len(records) == 30
            for protocol in (1, 2):
                paths = [row[2] for row in records if row[0] == protocol]
                assert paths == ["/a/b/start", "/a/next?ok=1", "/a/next?ok=2"] + ["/"] * 12
            print(f"{Path(exe).name} passed 30 requests with 8 descriptors and 32 MiB", flush=True)
            return
        assert len(records) == 52
        for connection in (1, 2):
            subset = [row for row in records if row[3] == connection]
            assert len(subset) == 26 and all(row[0] == 2 for row in subset)
            assert sorted(row[4] for row in subset) == [1, 3, 5, 7] + list(range(11, 55, 2))
            assert sorted(row[2] for row in subset) == ["/"] * 22 + ["/hold", "/post", "/release", "/reset"]
        print(f"{Path(exe).name} passed 52 HTTP/2 requests on two TLS connections", flush=True)
    finally:
        if server.poll() is None:
            server.terminate()
            server.wait(timeout=5)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reuse", action="store_true")
    parser.add_argument("binary", nargs="+")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="flexscript-session-") as directory:
        authority = Authority(directory)
        for binary in args.binary:
            check(binary, authority, args.reuse)
