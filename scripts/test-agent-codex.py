#!/usr/bin/env python3
"""Exercise the native agent/codex transports with private TLS peers only."""
import base64
import hashlib
import json
import os
from pathlib import Path
import socket
import ssl
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMPILER = Path(os.environ.get("FLEX_COMPILER", ROOT / "build/flex")).resolve()
PATH = "/backend-api/codex/responses"
GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
SOURCE = ROOT / "tests/tooling/agent-codex.flex"


def encoded(value):
    return json.dumps(value, separators=(",", ":")).encode()


def reply(body=b"", status=200, media="application/json", headers=b""):
    return (f"HTTP/1.1 {status} Fixture\r\nContent-Type: {media}\r\n"
            f"Content-Length: {len(body)}\r\n".encode() + headers + b"\r\n" + body)


def frame(message, op=1, final=True):
    size = len(message)
    prefix = bytes([op | (128 if final else 0)])
    if size < 126:
        prefix += bytes([size])
    elif size < 65536:
        prefix += struct.pack("!BH", 126, size)
    else:
        prefix += struct.pack("!BQ", 127, size)
    return prefix + message


def receive(stream, opcode=1):
    head = stream.read(2)
    assert len(head) == 2 and head[0] == 128 | opcode and head[1] & 128, head
    n = head[1] & 127
    if n == 126:
        n = int.from_bytes(stream.read(2), "big")
    elif n == 127:
        n = int.from_bytes(stream.read(8), "big")
    assert n <= 8388608
    mask = stream.read(4)
    data = stream.read(n)
    assert len(data) == n
    return bytes(b ^ mask[i % 4] for i, b in enumerate(data))


def created(rid):
    return encoded({"type": "response.created", "response": {"id": rid}})


def completed(rid, tool=False, compact=False):
    if compact:
        output = [{"type": "compaction", "encrypted_content": "new-checkpoint"}]
    elif tool:
        output = [{"type": "reasoning", "encrypted_content": "opaque", "summary": []},
                  {"type": "function_call", "name": "lookup", "call_id": "call-1",
                   "arguments": "{}", "status": "completed"}]
    else:
        output = [{"type": "message", "role": "assistant", "phase": "final_answer",
                   "content": [{"type": "output_text", "text": "Finished 🐱"}]}]
    return {"type": "response.completed",
            "response": {"id": rid, "status": "completed", "output": output,
                         "usage": {"total_tokens": 42, "metadata": 0.125}}}


def events(scenario, turn):
    rid = f"resp-{turn}"
    start = [created(rid)]
    if scenario == "late" and turn:
        return [created("resp-0"), encoded(completed("resp-0"))]
    if not turn:
        if scenario == "missing":
            return [encoded(completed(rid))]
        if scenario == "duplicate":
            return start * 2
        if scenario == "mismatch":
            return start + [encoded(completed("other", tool=True))]
        if scenario == "wrong_ref":
            return start + [b'{"type":"response.output_text.delta","response_id":"other","delta":"bad"}']
        if scenario == "bad":
            return start + [b'{"type":"response.completed","response":{},"response":{}}']
        if scenario == "oversized":
            return start + [b'{"type":"unknown","x":"' + b"x" * 2097152 + b'"}']
        if scenario == "nul":
            return start + [encoded(completed(rid)) + b"\x00untrusted"]
        if scenario == "invalid_utf8":
            return start + [b'{"type":"response.output_text.delta","delta":"\xff"}']
        if scenario == "context":
            return start + [b'{"type":"response.failed","response":{"error":{"code":"context_length_exceeded"}}}']
        if scenario == "rate_event":
            return [b'{"type":"error","status":429,"error":{"message":"fixture-token"}}']
        if scenario == "partial":
            return start + [b'{"type":"response.incomplete"}']
        if scenario == "unoffered":
            event = completed(rid, tool=True)
            event["response"]["output"][1]["name"] = "unauthorized"
            return start + [encoded(event)]
        if scenario in ("tools", "cancel", "stale"):
            start += [
                b'{"type":"response.reasoning_text.delta","delta":"private"}',
                b'{"type":"response.function_call_arguments.delta","delta":"partial"}',
                b'{"type":"response.reasoning_summary_text.delta","delta":"Checking"}',
            ]
            if scenario != "tools":
                return start
            start += [
                '{"type":"response.output_text.delta","delta":"猫"}'.encode(),
                b'{"type":"response.refusal.delta","delta":"no"}',
            ]
    return start + [encoded(completed(rid, tool=not turn and scenario in ("tools", "rotate", "dirty", "late"),
                                      compact=bool(turn) and scenario == "context"))]


def check_request(body, ws, scenario, turn):
    assert body.get("type") == ("response.create" if ws else None)
    assert body["stream"] is True and body["store"] is False
    assert body["parallel_tool_calls"] is False and "previous_response_id" not in body
    assert body["model"] == "fixture-model" and body["instructions"] == "Test instructions"
    assert body["include"] == ["reasoning.encrypted_content"]
    assert body["tools"][0]["name"] == "lookup" and body["tool_choice"] == "auto"
    assert body["reasoning"]["summary"] == "auto"
    prompt = "0123456789abcdef" * 5000 if scenario == "large" else "go"
    assert body["input"][0] == {"role": "user", "content": [{"type": "input_text", "text": prompt}]}
    if not turn:
        assert body["reasoning"]["effort"] == "low"
    elif scenario == "renew":
        assert len(body["input"]) == 1
    elif scenario == "context":
        assert body["input"][-1] == {"type": "compaction_trigger"}
    else:
        assert body["input"][1]["encrypted_content"] == "opaque"
        assert body["input"][2]["call_id"] == "call-1"
        assert body["input"][3] == {"type": "function_call_output", "call_id": "call-1", "output": "tool result"}
    for secret in (b"fixture-token", b"fixture-account", b"new-token", b"request-1", b"room-1"):
        assert secret not in encoded(body)


def websocket_peer(conn, stream, headers, scenario, turn):
    assert headers["openai-beta"] == "responses_websockets=2026-02-06"
    assert headers["upgrade"].lower() == "websocket" and headers["connection"].lower() == "upgrade"
    assert headers["sec-websocket-version"] == "13"
    key = headers["sec-websocket-key"].encode()
    assert len(base64.b64decode(key, validate=True)) == 16
    accept = base64.b64encode(hashlib.sha1(key + GUID).digest())
    if scenario == "bad_upgrade":
        accept = b"wrong"
    upgrade = (b"HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\n"
               b"Upgrade: websocket\r\nSec-WebSocket-Accept: " + accept + b"\r\n\r\n")
    conn.sendall(upgrade[:24])
    initial = frame(b'{"type":"codex.rate_limits"}')
    if scenario == "unsolicited":
        conn.sendall(upgrade[24:] + initial + frame(created("unsolicited")))
        assert stream.read(1) == b""
        return
    if scenario == "initial_ping":
        initial += frame(b"early", op=9)
    conn.sendall(upgrade[24:] + initial)
    if scenario == "bad_upgrade":
        return
    if scenario == "initial_ping":
        assert receive(stream, 10) == b"early"
    for index in range(turn, 2 if scenario in ("tools", "late") else turn + 1):
        check_request(json.loads(receive(stream)), True, scenario, index)
        if scenario == "drop":
            return
        if scenario == "timeout":
            assert stream.read(1) == b""
            return
        if scenario == "binary":
            conn.sendall(frame(b"bad", op=2))
            return
        if scenario == "closed":
            conn.sendall(frame(b"", op=8))
            return
        data = events(scenario, index)
        if scenario == "tools" and not index:
            first = data.pop(0)
            conn.sendall(frame(first[:12], final=False) + frame(b"ping", 9) + frame(first[12:], op=0))
            assert receive(stream, 10) == b"ping"
        packet = b"".join(frame(event) for event in data)
        if scenario == "dirty" and not index:
            packet += frame(created("unsolicited"))
        conn.sendall(packet)
        if scenario in ("cancel", "stale"):
            assert stream.read(1) == b""


def http_peer(conn, stream, headers, scenario, turn):
    assert headers["content-type"] == "application/json" and headers["accept"] == "text/event-stream"
    body = json.loads(stream.read(int(headers["content-length"])))
    check_request(body, False, scenario, turn)
    if scenario == "timeout":
        assert stream.read(1) == b""
        return
    if scenario == "json":
        conn.sendall(reply(encoded(completed("single")["response"])))
        return
    if scenario == "context" and not turn:
        conn.sendall(reply(b'{"error":{"code":"context_length_exceeded","message":"fixture-token"}}', 400))
        return
    if scenario == "done":
        conn.sendall(reply(b"data: [DONE]\n\n", media="text/event-stream"))
        return
    if scenario == "truncated":
        conn.sendall(reply(b"data: " + encoded(completed("missing-terminator")), media="text/event-stream"))
        return
    if scenario == "drop":
        return
    data = events(scenario, turn)
    wire = b"\xef\xbb\xbf: comment\r\n\r\n"
    for event in data:
        if scenario == "tools":
            event = event.replace(b',"', b',\r\ndata: "', 1)
        wire += b"event: response\r\ndata: " + event + b"\r\n\r\n"
    conn.sendall(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Type: Text/Event-Stream; charset=utf-8\r\n\r\n")
    # UTF-8 BOM, CRLF and JSON data cross chunk and TLS boundaries.
    cuts = [0, 1, 13, 14, 33, 72, len(wire)]
    for start, end in zip(cuts, cuts[1:]):
        piece = wire[start:end]
        if piece:
            conn.sendall(f"{len(piece):x}\r\n".encode() + piece + b"\r\n")
    if scenario in ("cancel", "stale"):
        # The client must surface the delta while the stream remains open.
        assert stream.read(1) == b""
    else:
        conn.sendall(b"0\r\n\r\n")


def serve(listener, context, expected, scenario, turn, status):
    raw, _ = listener.accept()
    raw.settimeout(4)
    with raw:
        try:
            tls = context.wrap_socket(raw, server_side=True)
        except ssl.SSLError:
            if scenario not in ("trust", "hostname"):
                raise
            return
        with tls as conn, conn.makefile("rb") as stream:
            assert scenario not in ("trust", "hostname"), "unverified TLS"
            method = "POST" if expected == "http" else "GET"
            assert stream.readline() == f"{method} {PATH} HTTP/1.1\r\n".encode()
            headers = {}
            while True:
                line = stream.readline()
                if line == b"\r\n":
                    break
                name, value = line.decode().strip().split(": ", 1)
                assert name.lower() not in headers
                headers[name.lower()] = value
            assert headers["chatgpt-account-id"] == "fixture-account"
            token = "new-token" if scenario in ("rotate", "renew") and turn else "fixture-token"
            assert headers["authorization"] == "Bearer " + token
            assert headers["originator"] == "flexscript" and headers["user-agent"] == "flexscript/1"
            assert headers["accept-encoding"] == "identity"
            assert headers["host"] == f"127.0.0.1:{listener.getsockname()[1]}"
            if status:
                if method == "POST":
                    check_request(json.loads(stream.read(int(headers["content-length"]))), False, scenario, turn)
                else:
                    assert "content-length" not in headers
                conn.sendall(reply(b'{"error":{"message":"fixture-token"}}', status,
                                   headers=b"Location: https://127.0.0.1/forbidden\r\n"))
            elif method == "GET":
                websocket_peer(conn, stream, headers, scenario, turn)
            else:
                http_peer(conn, stream, headers, scenario, turn)


def exercise(binary, context, cert, mode, scenario, outcome="ok", status=0):
    first = "http" if mode == "http" else "websocket"
    fallback = mode == "auto" and status in (404, 405, 426)
    transport = "http" if fallback else first
    dispatched = scenario not in ("trust", "hostname", "bad_upgrade", "unsolicited") and (
        first == "http" or not status or fallback)
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(3)
        listener.settimeout(4)
        host = "localhost" if scenario == "hostname" else "127.0.0.1"
        url = f"https://{host}:{listener.getsockname()[1]}{PATH}"
        env = dict(os.environ, SSL_CERT_FILE=str(cert))
        if scenario == "trust":
            env.pop("SSL_CERT_FILE")
        args = [str(binary), url, mode, scenario, outcome, transport, str(int(dispatched))]
        with subprocess.Popen(args, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as client:
            try:
                serve(listener, context, first, scenario, 0, status)
                if fallback:
                    serve(listener, context, "http", scenario, 0, 0)
                if scenario in ("rotate", "dirty", "context", "renew") or (scenario == "tools" and transport == "http"):
                    serve(listener, context, transport, scenario, 1, 0)
                stdout, stderr = client.communicate(timeout=5)
                assert client.returncode == 0, (client.returncode, stderr, stdout)
                assert not stderr and b"fixture-token" not in stdout and b"fixture-account" not in stdout
                if outcome == "ok" and scenario != "late":
                    saved = json.loads(stdout)
                    digest = hashlib.sha256(b"fixture-account").hexdigest()
                    assert saved["options"]["scope"] == f"codex/{digest}/room-1"
                    assert saved["usage"]["metadata"] == 0.125
                listener.setblocking(False)
                try:
                    extra, _ = listener.accept()
                except BlockingIOError:
                    pass
                else:
                    extra.close()
                    raise AssertionError("unexpected additional connection or replay")
            except Exception:
                client.kill()
                out, err = client.communicate()
                print("failed:", binary.name, mode, scenario, status, out[:200], err[:200])
                raise


def suite(binary, context, cert, directory):
    auth = directory / "fixture.json"
    auth.write_text('{"auth_mode":"chatgpt","tokens":{"access_token":"fixture-token","account_id":"fixture-account"}}')
    subprocess.run([binary, auth], check=True)
    for invalid in [b"{}", b"{", b'{"x":0,"x":1}', b"x" * 65537, b"{}\x00{}", b"\xff"]:
        auth.write_bytes(invalid)
        subprocess.run([binary, auth, "reject"], check=True)
    subprocess.run([binary, directory, "reject"], check=True)
    checks = 8
    for mode in ("http", "websocket"):
        exercise(binary, context, cert, mode, "renew", "ok", 401)
        checks += 1
        for scenario, outcome in [
            ("tools", "ok"), ("context", "context"), ("trust", "transport"), ("hostname", "transport"),
            ("restore", "ok"), ("oversized", "protocol"), ("large", "ok"),
            ("cancel", "cancelled"), ("stale", "stale"), ("timeout", "timeout"),
            ("bad", "protocol"), ("nul", "protocol"), ("invalid_utf8", "protocol"),
            ("partial", "incomplete"), ("duplicate", "protocol"), ("mismatch", "protocol"),
            ("wrong_ref", "protocol"), ("unoffered", "protocol"), ("rate_event", "rate_limit"),
        ]:
            exercise(binary, context, cert, mode, scenario, outcome)
            checks += 1
    for mode in ("http", "auto"):
        for status, outcome in [(401, "auth"), (403, "forbidden"), (429, "rate_limit"), (307, "provider")]:
            exercise(binary, context, cert, mode, "rejection", outcome, status)
            checks += 1
    for case in [
        ("auto", "tools", "ok", 426), ("auto", "simple", "ok", 405), ("auto", "simple", "ok", 404),
        ("websocket", "rejection", "provider", 426), ("auto", "bad_upgrade", "protocol"),
        ("auto", "drop", "transport"), ("auto", "closed", "incomplete"), ("auto", "binary", "protocol"),
        ("auto", "missing", "protocol"), ("auto", "rotate"), ("auto", "dirty"),
        ("auto", "initial_ping"), ("auto", "unsolicited", "protocol"), ("auto", "late"),
        ("http", "missing"), ("http", "json"), ("http", "truncated", "incomplete"),
        ("http", "done", "incomplete"),
    ]:
        exercise(binary, context, cert, *case)
        checks += 1
    print(f"{binary.name}: {checks} Codex checks passed", flush=True)


def main():
    with tempfile.TemporaryDirectory(prefix="flexscript-codex-") as tmp:
        directory = Path(tmp)
        cert = directory / "ca.pem"
        key = directory / "key.pem"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                        "-subj", "/CN=fixture", "-addext", "subjectAltName=IP:127.0.0.1",
                        "-keyout", key, "-out", cert], check=True, capture_output=True)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert, key)
        env = dict(os.environ, FLEXSCRIPT_LIB=str(ROOT / "libs"))
        for backend in ("tree", "host"):
            source = directory / f"{backend}.flex"
            code = SOURCE.read_text()
            if backend == "host":
                code = code.replace('import "agent/codex";', 'import "agent/codex/host.flex";')
            source.write_text(code)
            for pipeline in ("ir", "direct"):
                binary = directory / f"{backend}-{pipeline}"
                subprocess.run([COMPILER, "--native-pipeline", pipeline, source, "-o", binary],
                               env=env, check=True)
                suite(binary, context, cert, directory)


if __name__ == "__main__":
    main()
