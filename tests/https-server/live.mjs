// nghttp2 over an authenticated TLS socket. All streams below share the
// same connection, including an intentionally incomplete request.
import assert from "node:assert/strict";
import { once } from "node:events";
import { readFileSync } from "node:fs";
import { connect, constants } from "node:http2";
import { connect as tlsConnect } from "node:tls";

const port = Number(process.argv[2]);
assert.ok(Number.isInteger(port) && port > 0 && port <= 65535);
const ca = readFileSync(process.argv[3]);
const hello = Buffer.from("Hello from Flexscript!\n");
const empty = Buffer.alloc(0);
const data = Buffer.alloc(260003);
for (let i = 0; i < data.length; i++) data[i] = i * 31 + 1;

async function check(stream, code, body, length = body.length) {
  const [response] = await once(stream, "response");
  assert.equal(response[":status"], code);
  assert.equal(response["content-length"], String(length));
  assert.equal(response.connection, undefined);
  const chunks = [];
  for await (const chunk of stream) chunks.push(chunk);
  assert.deepEqual(Buffer.concat(chunks), body);
  return stream.id;
}

async function exchange(version) {
  const session = connect(`https://localhost:${port}`, {
    createConnection: () => tlsConnect({
      host: "127.0.0.1", port, ca, servername: "localhost", ALPNProtocols: ["h2"],
      minVersion: version, maxVersion: version, rejectUnauthorized: true,
    }),
    settings: { initialWindowSize: 8192, headerTableSize: 0 },
  });
  session.setTimeout(15000, () => session.destroy(new Error("HTTP/2 timeout")));
  const request = (path, method = "GET", headers = {}) =>
    session.request({ ":path": path, ":method": method, ...headers }, { endStream: method !== "POST" });
  try {
    await once(session, "connect");
    assert.ok(session.socket.authorized);
    assert.equal(session.socket.getProtocol(), version);
    assert.equal(session.alpnProtocol, "h2");
    const slow = request("/echo", "POST", { "content-length": String(data.length) });
    const echoed = check(slow, 200, data);
    slow.write(data.subarray(0, 7));
    const first = await check(request("/?before=end"), 200, hello);
    assert.ok(first > slow.id);
    const cancelled = request("/echo", "POST");
    cancelled.write(data.subarray(0, 5000));
    cancelled.close(constants.NGHTTP2_CANCEL);
    slow.end(data.subarray(7));
    const head = check(request("/", "HEAD"), 200, empty, hello.length);
    const missing = check(request("/missing"), 404, empty);
    const wrong = check(request("/", "GET", { ":authority": "other.svc.localhost" }), 421, empty);
    const other = request("/echo", "POST", { expect: "100-continue" });
    const second = check(other, 200, data.subarray(0, 70000));
    await once(other, "continue");
    other.end(data.subarray(0, 70000));
    const ids = await Promise.all([echoed, head, missing, wrong, second]);
    assert.equal(new Set(ids).size, ids.length);
    const payload = Buffer.from("hello123");
    const pong = await new Promise((resolve, reject) => {
      session.ping(payload, (err, _, p) => err ? reject(err) : resolve(p));
    });
    assert.deepEqual(pong, payload);
    // Recycle stream slots beyond the simultaneous stream limit.
    for (let i = 0; i < 21; i++) await check(request(`/?n=${i}`), 200, hello);
    const closing = once(session, "close");
    session.close();
    await closing;
  } finally {
    session.destroy();
  }
  console.log(`${version} verified HTTP/2 multiplexing, flow control, reset, PING and stream reuse`);
}

await exchange("TLSv1.2");
await exchange("TLSv1.3");
