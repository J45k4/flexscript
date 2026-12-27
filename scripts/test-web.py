#!/usr/bin/env python3
"""Build standalone examples and exercise the Linux SDK over loopback."""

import argparse
import contextlib
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
KEY = "A" * 43


class Server:
    def __init__(self, binary):
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            self.port = probe.getsockname()[1]
        self.host = f"127.0.0.1:{self.port}"
        self.process = subprocess.Popen(
            [binary, str(self.port)],
            cwd=binary.parent,
            env={**os.environ, "CLOCK_KEY": KEY, "TZ": "UTC"},
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        try:
            for _ in range(250):
                if self.process.poll() is not None:
                    raise RuntimeError(self.process.communicate())
                try:
                    with self.connection():
                        return
                except ConnectionRefusedError:
                    time.sleep(0.01)
            raise RuntimeError("Server startup timed out")
        except BaseException:
            self.stop()
            raise

    def stop(self):
        if self.process.poll() is None:
            self.process.terminate()
        self.process.communicate(timeout=5)

    def connection(self):
        return socket.create_connection(("127.0.0.1", self.port), timeout=5)

    def head(self, path, method="GET", headers=(), host=None):
        host = self.host if host is None else host
        fields = [f"{method} {path} HTTP/1.1", f"Host: {host}", *headers, "", ""]
        return "\r\n".join(fields).encode("ascii")

    @staticmethod
    def read(conn):
        data = bytearray()
        while chunk := conn.recv(65536):
            data.extend(chunk)
        head, body = bytes(data).split(b"\r\n\r\n", 1)
        lines = head.decode("latin1").split("\r\n")
        headers = {}
        for field in lines[1:]:
            name, value = field.split(":", 1)
            headers[name.lower()] = value.strip()
        return int(lines[0].split()[1]), headers, body

    def send(self, raw):
        with self.connection() as conn:
            conn.sendall(raw)
            return self.read(conn)

    def request(self, path, method="GET", data=b"", headers=(), host=None):
        head = self.head(path, method, [*headers, f"Content-Length: {len(data)}"], host)
        return self.send(head + data)


class Transport(unittest.TestCase):
    def state(self):
        code, _, data = transport.request("/state")
        self.assertEqual(code, 200)
        return json.loads(data)

    def wait_for(self, name, value):
        end = time.monotonic() + 1
        while time.monotonic() < end:
            if self.state()[name] == value:
                return
            time.sleep(0.005)
        self.assertEqual(self.state()[name], value)

    def test_fragmented_header_and_binary_body(self):
        payload = bytes(range(256)) * 150
        head = transport.head("/echo", "PUT", [f"Content-Length: {len(payload)}"])
        with transport.connection() as first:
            # Split the terminating CRLF and hold most of the body back.
            first.sendall(head[:-1])
            self.assertEqual(self.state()["reserved"], 0)
            first.sendall(head[-1:] + payload[:11])
            self.wait_for("reserved", len(payload) + len(head))
            self.assertEqual(transport.send(head)[0], 503)
            self.assertEqual(transport.request("/echo?field=still+working")[2], b"still working")
            first.sendall(payload[11:])
            code, headers, body = transport.read(first)
            self.assertEqual((code, int(headers["content-length"]), body), (200, len(payload), payload))
        self.wait_for("reserved", 0)

    def test_abandoned_body_and_timeout(self):
        head = transport.head("/echo", "POST", ["Content-Length: 32768"])
        with transport.connection() as conn:
            conn.sendall(head)
            self.wait_for("reserved", len(head) + 32768)
        self.wait_for("reserved", 0)
        with transport.connection() as conn:
            conn.sendall(head + b"partial")
            self.assertEqual(transport.read(conn)[0], 408)
        self.wait_for("reserved", 0)

    def test_framing(self):
        invalid = [
            b"GET / HTTP/1.1\r\n\r\n",
            b"GET / HTTP/1.1\r\nHost: bad\nHost: bad\r\n\r\n",
            b"GET / HTTP/1.1\r\nHost: bad\x00host\r\n\r\n",
            b"POST http://example.test/ HTTP/1.1\r\nHost: bad\r\n\r\n",
            transport.head("/echo#fragment"),
            transport.head("/echo", headers=["Host: dummy"]),
            transport.head("/echo", headers=[" folded"]),
            transport.head("/echo", headers=["Bad Header: x"]),
            transport.head("/echo", "POST", ["Content-Length: 0", "content-Length: 0"]),
            transport.head("/echo", "POST", ["Content-Length: 0", "Transfer-Encoding: chunked"]),
            transport.head("/echo", "POST", ["Content-Length: 9223372036854775808"]),
            transport.head("/echo", "POST", ["Content-Length: -1"]),
            transport.head("/echo", "POST", ["Content-Length: 0"]) + b"extra",
            transport.head("/echo", "GET", ["Content-Length: 1"]) + b"x",
        ]
        for raw in invalid:
            with self.subTest(case=raw[:90]):
                self.assertEqual(transport.send(raw)[0], 400)
        for name in ("Authorization", "Origin", "Cookie", "Content-Type", "X-Forwarded-For", "Sec-Fetch-Site"):
            with self.subTest(repeated=name):
                self.assertEqual(transport.request("/echo", headers=[name + ": a", name.lower() + ": b"])[0], 400)
        self.assertEqual(transport.send(transport.head("/echo", "PUT", ["Content-Length: 65537"]))[0], 413)
        self.assertEqual(transport.send(transport.head("/echo", headers=["Padding: " + "x" * 8192]))[0], 431)
        self.assertEqual(self.state()["reserved"], 0)

    def test_rest_host_and_origin(self):
        for verb in ("GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"):
            self.assertEqual(transport.request("/prefix/path", verb)[2], verb.encode())
        self.assertEqual(transport.request("/prefix", "GET")[0], 404)
        self.assertEqual(transport.request("/echo", "TRACE")[0], 405)
        self.assertEqual(transport.request("/echo", host="untrusted.test")[0], 403)
        self.assertEqual(transport.request("/echo", "PUT", headers=["Origin: https://other.test"])[0], 403)
        self.assertEqual(transport.request("/echo", "PATCH", headers=["Sec-Fetch-Site: cross-site"])[0], 403)
        self.assertEqual(transport.request("/echo", "POST", b"yes", ["Origin: https://demo.test"], "demo.test")[2], b"yes")
        head = transport.head("/echo", "POST", ["Origin: https://other.test", "Content-Length: 56000"])
        self.assertEqual(transport.send(head)[0], 403)
        self.assertEqual(self.state()["reserved"], 0)

    def test_forms_and_response_bodies(self):
        status, headers, data = transport.request("/echo?field=123", "HEAD")
        self.assertEqual((status, headers["content-length"], data), (200, "3", b""))
        status, headers, data = transport.request("/publish", "POST")
        self.assertEqual((status, data), (204, b""))
        self.assertNotIn("content-length", headers)
        self.assertEqual(transport.request("/form", "POST", b"field=a+b%2Bc%2F%C3%A4")[2], "a b+c/ä".encode())
        for data in (b"field=1&field=2", b"field=x&%66ield=y", b"field=%00", b"=123", b"field=%ED%A0%80", b"missing"):
            self.assertEqual(transport.request("/form", "POST", data)[0], 400)
        fields = b"&".join(f"f{i}=1".encode() for i in range(64))
        self.assertEqual(transport.request("/form", "POST", fields)[0], 200)
        self.assertEqual(transport.request("/form", "POST", fields + b"&extra=1")[0], 400)
        self.assertEqual(transport.request("/echo?field=ok")[2], b"ok")
        self.assertEqual(transport.request("/echo")[2], b"")

    def test_deferred_connections(self):
        before = self.state()["aborted"]
        with transport.connection() as held:
            held.sendall(transport.head("/defer", "POST", ["Content-Length: 33000"]) + b"d" * 33000)
            self.wait_for("pending", 1)
            self.assertEqual(self.state()["reserved"], 0)
            self.assertEqual(transport.request("/complete", "POST")[0], 204)
            self.assertEqual(transport.read(held)[2], b"done")
        self.wait_for("pending", 0)
        with transport.connection() as abandoned:
            abandoned.sendall(transport.head("/defer", "POST"))
            self.wait_for("pending", 1)
        self.wait_for("pending", 0)
        self.assertEqual(self.state()["aborted"], before + 1)

    def test_revision_events(self):
        with transport.connection() as stream, stream.makefile("rb") as reader:
            stream.sendall(transport.head("/events"))
            self.assertIn(b"200 OK", reader.readline())
            while True:
                field = reader.readline()
                self.assertTrue(field)
                if field == b"\r\n":
                    break
            self.assertEqual(self.state()["streams"], 1)
            seq = int(reader.readline().split()[1])
            self.assertEqual(reader.readline(), b"\n")
            self.assertEqual(transport.request("/publish", "POST")[0], 204)
            self.assertEqual(reader.readline(), f"data: {seq + 1}\n".encode())
        self.wait_for("streams", 0)


class Tools(unittest.TestCase):
    def test_guarded_routes(self):
        bearer = ["Authorization: Bearer " + KEY]
        self.assertEqual(example.request("/health")[0], 200)
        self.assertEqual(example.request("/clock")[0], 401)
        self.assertEqual(example.request("/clock", headers=["Authorization: Bearer " + "B" * 43])[0], 401)
        code, _, data = example.request("/clock?utc=true", headers=bearer)
        self.assertEqual(code, 200)
        self.assertTrue(json.loads(data)["utc"].endswith("Z"))
        self.assertEqual(example.request("/clock")[0], 401)
        self.assertEqual(example.request("/clock", headers=bearer + bearer)[0], 400)
        self.assertEqual(example.request("/clock", "POST", headers=bearer)[0], 405)
        self.assertEqual(example.request("/mcp")[0], 405)
        for path in ("/", "/missing", "/clock/", "/clock/private", "/cl%6fck", "/health/../clock"):
            self.assertEqual(example.request(path, headers=bearer)[0], 404, path)

    def rpc(self, method, params=None, headers=(), **changes):
        request = {"jsonrpc": "2.0", "id": 42, "method": method}
        if params is not None:
            request["params"] = params
        request.update(changes)
        code, _, data = example.request("/mcp", "POST", json.dumps(request).encode(), headers)
        self.assertIn(code, (200, 400))
        return json.loads(data)

    def test_discovery_and_call(self):
        init = self.rpc("initialize", {"protocolVersion": "2025-03-26"}, id="client-5")
        self.assertEqual(init["id"], "client-5")
        self.assertEqual(init["result"]["protocolVersion"], "2025-03-26")
        self.assertEqual(init["result"]["serverInfo"]["name"], "clock")
        self.assertEqual(self.rpc("initialize")["result"]["protocolVersion"], "2025-11-25")
        self.assertEqual(self.rpc("ping", id=0)["result"], {})
        catalog = self.rpc("tools/list")["result"]["tools"]
        self.assertEqual([tool["name"] for tool in catalog], ["elapsed", "clock"])
        args = {"from": "2024-02-29T00:00:00Z", "to": "2024-02-29T04:30:01+04:00"}
        params = {"name": "elapsed", "arguments": args}
        result = self.rpc("tools/call", params)["result"]
        self.assertEqual(result["structuredContent"], {"seconds": 1801})
        self.assertEqual(json.loads(result["content"][0]["text"]), result["structuredContent"])
        for bad in ({"extra": 1}, {"from": "2025-02-29T00:00:00Z"}, {"to": 0}):
            params["arguments"] = {**args, **bad}
            self.assertEqual(self.rpc("tools/call", params)["error"]["code"], -32602)
        self.assertEqual(self.rpc("tools/list")["result"]["tools"], catalog)

    def test_authorize_before_validation(self):
        params = {"name": "clock", "arguments": {"invalid": True}}
        body = json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": params}).encode()
        for header in ([], ["Authorization: Bearer " + "B" * 43]):
            code, headers, _ = example.request("/mcp", "POST", body, header)
            self.assertEqual(code, 403)
            self.assertIn("clock:read", headers["www-authenticate"])
        header = ["Authorization: Bearer " + KEY]
        self.assertEqual(self.rpc("tools/call", params, header)["error"]["code"], -32602)
        result = self.rpc("tools/call", {"name": "clock"}, header)["result"]
        self.assertTrue(result["structuredContent"]["utc"].endswith("Z"))

    def test_json_rpc_errors(self):
        self.assertEqual(self.rpc("absent")["error"]["code"], -32601)
        self.assertEqual(self.rpc("tools/call", {"name": "unknown"})["error"]["code"], -32602)
        for changes in ({"id": None}, {"id": True}, {"id": "z" * 1025}, {"params": []}, {"jsonrpc": "1.0"}):
            self.assertEqual(self.rpc("ping", **changes)["error"]["code"], -32600)
        for data in (b'{', b'{}\x00x', b'{"a":1,"a":2}', b'{"text":"\xff"}'):
            status, _, reply = example.request("/mcp", "POST", data)
            self.assertEqual(status, 400)
            self.assertEqual(json.loads(reply)["error"]["code"], -32700)
        status, _, reply = example.request("/mcp", "POST", b'{"jsonrpc":"2.0","method":"notifications/initialized"}')
        self.assertEqual((status, reply), (202, b""))


class SyncRecovery(unittest.TestCase):
    def test_standalone_notes(self):
        def notes(*args, expected=0):
            result = subprocess.run(
                [work / "notes", work / "notes.flexdb", *args], cwd=work, timeout=10,
                capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, expected, result.stderr)
            return result.stdout.strip()

        session = notes()
        client = "16690fd2-b589-4e8d-a5a2-f333d0542727"
        operation = "96025e8a-e531-4a60-b5b8-d715547c7c97"
        args = session, client, operation
        self.assertEqual(json.loads(notes(*args, "Example")), {"id": 1})
        self.assertEqual(notes(), session)
        self.assertEqual(json.loads(notes(*args, "Example")), {"id": 1})
        notes(*args, "Changed", expected=1)
        self.assertEqual(json.loads(notes(session, client, "96025e8a-e531-4a60-b5b8-d715547c7c98", "Next")), {"id": 2})

    def test_interrupted_transactions(self):
        for phase in ("reject", "before-stage", "before-commit", "after-commit", "reopen"):
            expected = 0 if phase in ("reject", "reopen") else 73
            result = subprocess.run(
                [work / "sync", work / "sync.flexdb", phase], cwd=work, timeout=10,
                capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, expected, (phase, result.stderr))

    def test_receipt_limits(self):
        for count, size in ((10000, 45), (128, 261888)):
            with self.subTest(count=count, size=size):
                subprocess.run(
                    [work / "capacity", work / f"full-{count}.flexdb", str(count), str(size)],
                    cwd=work, timeout=90, check=True,
                )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--compiler", type=Path, default=ROOT / "build/flexscript")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="flex-web-") as directory, contextlib.ExitStack() as stack:
        work = Path(directory)
        for name, source in (
            ("unit", "tests/web-services/unit.flex"),
            ("sync", "tests/web-services/sync.flex"),
            ("capacity", "tests/web-services/sync-capacity.flex"),
            ("notes", "examples/web-services/sync.flex"),
            ("server", "tests/web-services/server.flex"),
            ("example", "examples/web-services/tools.flex"),
        ):
            subprocess.run(
                [args.compiler.resolve(), ROOT / source, "-o", work / name],
                cwd=work, check=True, env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")},
            )
        subprocess.run([work / "unit"], cwd=work, check=True, env={**os.environ, "TZ": "UTC"})
        transport = Server(work / "server")
        stack.callback(transport.stop)
        example = Server(work / "example")
        stack.callback(example.stop)
        unittest.main(argv=["test-web"], verbosity=2)
