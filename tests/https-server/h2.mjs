// Optional independent client using Node's nghttp2. Pipes carry the wire
// bytes directly. No TCP listener, TLS library or network access required.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { connect, constants, sensitiveHeaders } from "node:http2";
import { Duplex } from "node:stream";

const content = Buffer.alloc(200000);
for (let i = 0; i < content.length; i++) content[i] = i * 19 + 64;

function request(session, path, method = "GET", data, trailers = false) {
  const headers = {
    ":authority": "example.org", ":path": path, ":method": method,
    "x-repeated": "shared across requests",
  };
  if (data) {
    headers.cookie = ["a=1", "b=2"];
    if (trailers) headers.expect = "100-continue";
    else headers["content-length"] = String(data.length);
  }
  const stream = session.request(headers, { waitForTrailers: trailers, endStream: !data });
  const result = once(stream, "response");
  if (trailers) {
    stream.once("wantTrailers", () => stream.sendTrailers({ "x-finished": "yes" }));
    stream.once("continue", () => stream.end(data));
  } else if (data) {
    stream.end(data);
  }
  return (async () => {
    const [response] = await result;
    const chunks = [];
    for await (const chunk of stream) chunks.push(chunk);
    const received = Buffer.concat(chunks);
    assert.equal(response[":status"], path === "/empty" ? 204 : 200);
    if (path === "/large") {
      assert.equal(response["x-large"], "a".repeat(40000));
      assert.equal(received.toString(), "large");
    } else {
      assert.equal(response["x-peer"], "native");
      assert.deepEqual(response["set-cookie"], ["id=a", "other=b"]);
      assert.ok(response[sensitiveHeaders].includes("set-cookie"));
      if (data) {
        assert.equal(response["content-type"], "application/octet-stream");
        assert.equal(response["content-length"], String(data.length));
        assert.deepEqual(received, data);
      } else if (path.startsWith("/again?")) {
        assert.equal(received.toString(), path.split("?")[1]);
      } else {
        assert.equal(response["content-length"], method === "HEAD" ? "9000000" : undefined);
        assert.equal(received.length, 0);
      }
    }
    return stream.id;
  })();
}

async function exchange(executable) {
  const peer = spawn(executable, [], { stdio: ["pipe", "pipe", "inherit"], timeout: 15000 });
  const exited = once(peer, "exit");
  const pipes = Duplex.from({ writable: peer.stdin, readable: peer.stdout });
  const session = connect("https://example.org", {
    createConnection: () => pipes,
    settings: { initialWindowSize: 16384, headerTableSize: 0, maxHeaderListSize: 65536 },
  });
  const failure = new Promise((_, reject) => {
    session.on("error", reject);
    peer.on("exit", (code, signal) => {
      if (code !== 0) reject(new Error("Flexscript server failed with " + (signal ?? code)));
    });
  });
  try {
    await Promise.race([failure, (async () => {
      const [settings] = await once(session, "remoteSettings");
      assert.equal(settings.maxConcurrentStreams, 16);
      assert.equal(settings.maxFrameSize, 16384);
      assert.equal(settings.maxHeaderListSize, 16384);
      const ping = new Promise((resolve, reject) => {
        session.ping(Buffer.from("peerPING"), (err, _, bytes) => {
          if (err) reject(err);
          else resolve(bytes.toString());
        });
      });
      const uploads = Promise.all([
        request(session, "/echo?part=1", "POST", content, true),
        request(session, "/empty"),
        request(session, "/echo?part=1", "PUT", content.subarray(0, 100001)),
        request(session, "/head", "HEAD"),
        request(session, "/large"),
      ]);
      assert.equal(await ping, "peerPING");
      assert.deepEqual(await uploads, [1, 3, 5, 7, 9]);
      const canceled = session.request({ ":path": "/cancel", ":method": "POST" });
      canceled.write(Buffer.alloc(1024));
      canceled.close(constants.NGHTTP2_CANCEL);
      await once(canceled, "close");
      for (let round = 0; round < 3; round++) {
        const batch = Array.from({ length: 16 }, (_, i) =>
          request(session, "/again?value=" + (16 * round + i)));
        const ids = await Promise.all(batch);
        assert.equal(new Set(ids).size, 16);
      }
      // nghttp2 can stop reporting frames once the last stream has
      // closed and it has sent GOAWAY. Check the returned frame on
      // the pipe too, allowing short reads of the 17 wire bytes.
      const shutdown = new Promise((resolve) => {
        let reply = Buffer.alloc(0);
        peer.stdout.on("data", (chunk) => {
          reply = Buffer.concat([reply, chunk]);
          if (reply.length >= 17) resolve(reply);
        });
      });
      session.goaway(constants.NGHTTP2_NO_ERROR, 0);
      assert.equal((await shutdown).toString("hex"), "0000080700000000000000006b00000000");
      session.close();
      assert.deepEqual(await exited, [0, null]);
    })()]);
  } finally {
    session.destroy();
    if (peer.exitCode === null && peer.signalCode === null) peer.kill();
  }
  console.log(executable + " passed nghttp2 client interop over pipes");
}

if (process.argv.length < 3) throw new Error("usage: node tests/https-server/h2.mjs <compiled h2-peer> ...");
for (const executable of process.argv.slice(2)) await exchange(executable);
