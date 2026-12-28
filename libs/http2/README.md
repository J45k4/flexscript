# HTTP/2 for Flexscript

Use [`import "https";`](../https/README.md#multiple-requests-on-one-http2-connection)
for requests and shared connections with certificate verification, ALPN and
deadlines. Use `import "http2";` for a caller-driven byte stream after
an authenticated connection has selected `h2`.

* The [HTTP/2 server guide](server.md) covers `import "http2/server.flex";`,
  request handling, response scheduling and stream lifetimes. The
  [HTTPS listener](../https/server.md) drives this API over native TLS.
* The [HTTP/2 client guide](client.md) covers the preface and settings,
  multiplexing, flow control, cancellation, backpressure, GOAWAY,
  result ownership and limits.
* The [HPACK guide](hpack.md) describes the static and dynamic tables,
  Huffman decoding, bounded encoding and decoder lifetime.
* The [test and proof guide](../https/proofs/README.md) includes native
  tests, source contracts and independent nghttp2 interoperability.

One owner drives each client. The caller retains unconsumed input, drains
queued output and keeps upload storage live until completion or cancellation.
A finished response retains its stream slot until released. The current
profile supports 16 retained streams, finite bodies, origin-form requests
and no server push or HTTP/1.1 upgrade.
