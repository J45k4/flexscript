"""Authenticated HTTPS with Node's HTTP/2 and HTTP/1.1 server."""
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from peers import Authority

assert __debug__
BINARY = bytes((i * 43 + 133) & 255 for i in range(260123))


def check(exe, ca):
    peer = Path(__file__).with_name("web-peer.cjs")
    server = subprocess.Popen(["node", str(peer), *ca.identity("rsa")], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True)
    total = 0
    try:
        port = int(server.stdout.readline())
        origin = f"https://localhost:{port}"

        def run(path, *args, protocol=2, tls=3, code=0, body=b"ok", stdin=b"", trust=ca.bundle):
            nonlocal total
            cmd = [exe, "--verbose", "--ca", trust, *args, origin + path]
            proc = subprocess.run(cmd, env={"PATH": ""}, input=stdin, capture_output=True, timeout=12)
            out, err = proc.stdout, proc.stderr
            case = (exe, path, str(args)[:120], proc.returncode, len(out), err[:250])
            assert proc.returncode == code, case
            if code in (0, 22):
                pattern = rf"TLS 1\.{tls} 0x[0-9a-f]{{4}} HTTP/{'2' if protocol == 2 else '1.1'} [0-9]{{3}}\n"
                assert re.fullmatch(pattern, err.decode()), case
            else:
                assert err, case
            if body is None:
                assert b'200\n' in out and b'x-peer: native-test\n' in out.lower(), case
                assert b'content-length: 260123\n' in out.lower(), case
            else:
                assert out == body, (case, out[:50])
            total += 1

        run("/")
        for proto, switch in ((2, "--http2"), (1, "--http1")):
            for tls in (2, 3):
                version = "--tls1" + str(tls)
                run("/binary", switch, version, protocol=proto, tls=tls, body=BINARY)
                run("/post", switch, version, "--post", "--header", "X-Test:  hello ",
                    protocol=proto, tls=tls, stdin=BINARY, body=BINARY)
            run("/post", switch, "--post", "--header", "X-Test: hello", protocol=proto, body=b"")
            run("/binary", switch, "--head", protocol=proto, body=None)
            run("/info", switch, protocol=proto, body=BINARY)
            run("/empty", switch, "--max-bytes", "0", protocol=proto, body=b"")
            run("/a/b/start", switch, protocol=proto, body=b"redirected", trust=ca.der)
            run("/missing", switch, protocol=proto, code=22, body=b"missing")
            for path, opts in (
                ("/loop", ["--redirects", "2"]), ("/unsafe", []), ("/encoding", []),
                ("/binary", ["--max-bytes", "260122"]),
                ("/credentials", ["--header", "Authorization: test-only"]),
                ("/credentials", ["--header", "Cookie: test-only"]),
                ("/credentials", ["--post", "--redirects", "2"]),
                ("/cross", ["--header", "X-Private: test-only"]),
            ):
                run(path, switch, *opts, protocol=proto, code=1, body=b"")
        run("/headers", "--http2", "--header", "X-Long: " + "z" * 24000)
        run("/reset", "--http2", code=1, body=b"")
        run("/untrusted", code=1, body=b"", trust=ca.other)
        server.stdin.write("finish\n")
        server.stdin.flush()
        records = json.loads(server.stdout.readline())
        server.wait(timeout=5)
        assert server.returncode == 0
        paths = [entry[2] for entry in records]
        assert paths.count("/loop") == 6 and paths.count("/reset") == 1, paths
        assert "/untrusted" not in paths and "/crossed" not in paths, paths
        assert all("#" not in path for path in paths)
        print(f"{Path(exe).name} passed {total} HTTPS checks over {len(records)} HTTP/1.1 and HTTP/2 requests", flush=True)
    finally:
        if server.poll() is None:
            server.terminate()
            server.wait(timeout=5)


if __name__ == "__main__":
    assert len(sys.argv) > 1
    with tempfile.TemporaryDirectory(prefix="flexscript-web-") as directory:
        authority = Authority(directory)
        for binary in sys.argv[1:]:
            check(binary, authority)
