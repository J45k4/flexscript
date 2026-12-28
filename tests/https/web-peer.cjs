// Independent HTTP/2 peer. Node's built-in OpenSSL and nghttp2 are used only
// to test the compiled client. Bind strictly to an ephemeral loopback port.
const fs = require('node:fs');
const http2 = require('node:http2');
const assert = require('node:assert/strict');

const [chain, key] = process.argv.slice(2);
const server = http2.createSecureServer({
  allowHTTP1: true,
  cert: fs.readFileSync(chain),
  key: fs.readFileSync(key),
  minVersion: 'TLSv1.2',
  settings: {initialWindowSize: 16384, maxConcurrentStreams: 8},
});
const body = Buffer.alloc(260123);
for (let i = 0; i < body.length; ++i) body[i] = (i * 43 + 133) & 255;
const records = [];
const held = new WeakMap();
let sessions = 0;

server.on('session', session => {
  session.testId = ++sessions;
  session.on('error', () => {});
  session.ping(Buffer.from('testping'), () => {});
});
server.on('stream', (stream, fields) => {
  stream.on('error', () => {});
  const path = fields[':path'];
  const method = fields[':method'];
  const chunks = [];
  stream.on('data', chunk => chunks.push(chunk));
  stream.on('end', () => {
    if (stream.destroyed) return;
    const input = Buffer.concat(chunks);
    const auth = fields[':authority'];
    records.push([2, method, path, stream.session.testId, stream.id]);
    assert.equal(fields[':scheme'], 'https');
    assert.equal(auth, 'localhost:' + server.address().port);
    assert.equal(fields['accept-encoding'], 'identity');
    // No serial client can complete the first response. Only the matching
    // second stream on the same connection can release it.
    if (path === '/hold') {
      assert.equal(fields['x-only-here'], 'first');
      held.set(stream.session, stream);
      return;
    }
    if (path === '/release') {
      assert.equal(fields['x-only-here'], undefined);
      const first = held.get(stream.session);
      assert.ok(first && !first.destroyed);
      held.delete(stream.session);
      stream.respond({':status': 200, 'x-order': 'second'});
      stream.end('two');
      first.respond({':status': 200, 'x-order': 'first'});
      first.end('one');
      return;
    }
    if (path === '/reset') {
      stream.close(http2.constants.NGHTTP2_REFUSED_STREAM);
      return;
    }
    if (path === '/info') {
      stream.additionalHeaders({':status': 103, link: '</style.css>; rel=preload'});
    }
    const [status, headers, payload] = reply(method, path, input, fields);
    const trailers = path === '/info';
    stream.respond({':status': status, ...headers}, {waitForTrailers: trailers});
    if (method === 'HEAD') stream.end();
    else stream.end(payload);
  });
});
server.on('request', (req, res) => {
  if (req.httpVersionMajor !== 1) {
    // Node's compatibility response installs the wantTrailers listener.
    if (req.url === '/info') res.addTrailers({'x-check': 'complete'});
    return;
  }
  const chunks = [];
  req.on('data', chunk => chunks.push(chunk));
  req.on('end', () => {
    const {url, method, headers} = req;
    records.push([1, method, url]);
    assert.equal(headers.host, 'localhost:' + server.address().port);
    assert.equal(headers['accept-encoding'], 'identity');
    if (url === '/info') res.writeEarlyHints({link: '</style.css>; rel=preload'});
    const [status, fields, payload] = reply(method, url, Buffer.concat(chunks), headers);
    res.writeHead(status, fields);
    if (method === 'HEAD') res.end();
    else res.end(payload);
  });
});
function reply(method, path, input, fields) {
  let payload = Buffer.from('ok');
  let status = 200;
  const headers = {'x-peer': 'native-test'};
  if (path === '/binary' || path === '/info') payload = body;
  if (path === '/post') {
    assert.equal(method, 'POST');
    assert.equal(fields['content-length'], String(input.length));
    assert.equal(fields['x-test'], 'hello');
    payload = input;
  }
  if (path === '/headers') {
    assert.equal(fields['x-long'].length, 24000);
    headers['x-long-result'] = 'Z'.repeat(24000);
  }
  if (path === '/a/b/start') {
    status = 302;
    headers.location = '../next?ok=1#fragment';
  }
  if (path === '/a/next?ok=1') {
    status = 307;
    headers.location = '?ok=2';
  }
  if (path === '/a/next?ok=2') payload = Buffer.from('redirected');
  if (path === '/loop') {status = 308; headers.location = '/loop';}
  if (path === '/unsafe') {status = 301; headers.location = 'http://localhost/';}
  if (path === '/cross') {
    status = 302;
    headers.location = 'https://127.0.0.1:' + server.address().port + '/crossed';
  }
  if (path === '/credentials') {status = 303; headers.location = '/crossed';}
  if (path === '/encoding') headers['content-encoding'] = 'gzip';
  if (path === '/missing') {status = 404; payload = Buffer.from('missing');}
  if (path === '/empty') return [204, headers, Buffer.alloc(0)];
  headers['content-length'] = String(payload.length);
  return [status, headers, payload];
}
server.listen(0, '127.0.0.1', () => console.log(server.address().port));
process.stdin.on('data', () => {
  console.log(JSON.stringify(records));
  server.close(() => process.exit(0));
});
