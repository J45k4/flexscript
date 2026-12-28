// Optional interoperability test with Node's nghttp2 server. A duplex
// pair of child pipes carries the entire session, with no listening port.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { performServerHandshake, sensitiveHeaders } from "node:http2";
import { Duplex } from "node:stream";

const body = Buffer.alloc(200000);
for (let i = 0; i < body.length; ++i) body[i] = i * 17 + 9;

async function exchange(executable) {
  const peer = spawn(executable, [], { stdio: ["pipe", "pipe", "inherit"], timeout: 15000 });
  const exited = once(peer, "exit");
  const pipes = Duplex.from({ writable: peer.stdin, readable: peer.stdout });
  const session = performServerHandshake(pipes, {
    settings: { initialWindowSize: 32768, headerTableSize: 0, maxConcurrentStreams: 4 },
  });
  let ping = false;
  const seen = [];
  session.on("stream", (stream, fields) => {
    seen.push(stream.id);
    assert.equal(fields[":scheme"], "https");
    assert.equal(fields[":authority"], "example.org");
    const shared = { "x-shared": "interleaved" };
    if (stream.id === 3) {
      assert.equal(fields[":method"], "GET");
      assert.equal(fields[":path"], "/empty");
      stream.respond({ ...shared, ":status": 204 });
      stream.end();
      return;
    }
    const first = stream.id === 1;
    const size = first ? 200000 : 100001;
    assert.equal(fields[":method"], first ? "POST" : "PUT");
    assert.equal(fields[":path"], first ? "/upload" : "/next");
    assert.equal(fields["content-length"], String(size));
    if (first) {
      assert.equal(fields["x-large"], "a".repeat(24000));
      assert.equal(fields.authorization, "Bearer test");
      assert.ok(fields[sensitiveHeaders].includes("authorization"));
      assert.equal(fields.te, "trailers");
      session.ping(Buffer.from("fromNode"), (err, _, data) => {
        assert.ifError(err);
        assert.equal(data.toString(), "fromNode");
        ping = true;
      });
      stream.additionalHeaders({ ":status": 103, link: "</file>; rel=preload" });
    }
    const chunks = [];
    stream.on("data", (chunk) => chunks.push(chunk));
    stream.on("end", () => {
      const request = Buffer.concat(chunks);
      assert.deepEqual(request, body.subarray(0, size));
      const response = { ...shared, ":status": first ? 200 : 201, "content-length": String(size) };
      if (first) {
        response["x-large"] = "a".repeat(40000);
        stream.on("wantTrailers", () => stream.sendTrailers({ "x-finished": "yes" }));
      }
      stream.respond(response, { waitForTrailers: first });
      stream.end(request);
    });
  });
  try {
    const [code, signal] = await exited;
    assert.equal(signal, null);
    assert.equal(code, 0, `Flexscript peer exited with code ${code}`);
    assert.deepEqual(seen, [1, 3, 5]);
    assert.equal(ping, true);
  } finally {
    session.destroy();
    if (peer.exitCode === null && peer.signalCode === null) peer.kill();
  }
  console.log(`${executable} passed a multiplexed HTTP/2 exchange with nghttp2`);
}

if (process.argv.length < 3) throw new Error("usage: node tests/https/http2.mjs <compiled http2-peer> ...");
for (const executable of process.argv.slice(2)) await exchange(executable);
