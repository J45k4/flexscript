# Native HTTPS server

Use `import "https/server.flex";` on Linux x86-64. The server combines
the [TLS server](../tls/server.md), [HTTP/1 request parser](../http/request.flex)
and [HTTP/2 server](../http2/server.md) in a single nonblocking event loop.
The compiled program uses Linux system calls and Flexscript code for
networking, cryptography and HTTP. No OpenSSL, libc, language runtime,
reverse proxy or helper executable is required. The application supplies
its certificate chain, private key and any client trust anchors.

This is an experimental implementation. Read the [verification scope](proofs/README.md)
and [credential requirements](../tls/identity.md) before choosing where to use it.

## Run the example

Build the [example](../../examples/https-server.flex) and the
[native client](../../tools/flexhttps.flex) with a current compiler.
Use a leaf certificate valid for `localhost` and its matching unencrypted
key. Protect the private key with restrictive filesystem permissions.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-flexscript}
mkdir -p build
"$compiler" examples/https-server.flex -o build/https-server-example
"$compiler" tools/flexhttps.flex -o build/flexhttps
build/https-server-example chain.pem key.pem --port 8443
```

In another terminal, pass the issuing CA to the client for a private PKI.
Omit `--ca ca.pem` when the system trust store already trusts the issuer.

```sh
build/flexhttps --ca ca.pem --verbose https://localhost:8443/
build/flexhttps --ca ca.pem --tls12 --http1 --head https://localhost:8443/
printf 'binary\000echo' | build/flexhttps --ca ca.pem --http2 --post https://localhost:8443/echo
```

The example prints its bound port on standard output and serves GET and
HEAD on `/` and binary POST on `/echo`. Stop it with Ctrl+C. An explicit
`--bind` can expose the example on other interfaces. Use only a numeric
address you intend to serve on. The default is `127.0.0.1`.

| Option | Effect |
| --- | --- |
| `--port N`, `--bind IP` | Select a port and IPv4 or IPv6 address. Port 0 asks Linux for a free port. The example defaults to 8443. |
| `--tls12` or `--tls13` | Require one version. Both are enabled by default. |
| `--http1` or `--http2` | Restrict ALPN. By default the server prefers h2 and accepts HTTP/1.1 without ALPN. |
| `--sni NAME CHAIN KEY` | Add an exact DNS name or quoted single-label wildcard such as `'*.example.org'`. May be repeated. |
| `--require-sni` | Require an explicit matching route, even for the default identity. |
| `--client-ca FILE` | Require a valid client certificate and proof of possession using a private CA file. |
| `--resume` | Enable a 256-entry in-memory session cache with a one-hour lifetime. Incompatible with client authentication. |
| `--timeout-ms N` | Set a phase deadline. The example defaults to 30000 ms. |
| `--max-body N`, `--budget N` | Limit a request and aggregate payload reservations, respectively. Defaults are 1 MiB and 16 MiB. |

The built-in [Flexscript client](../tls/README.md#scope) performs full
server-authenticated handshakes. Use a client that presents a certificate
and its matching key to connect to a `--client-ca` listener. To exercise
`--resume`, use a client that caches and offers sessions. The
[interoperability tests](../../tests/https-server/live.py) exercise both
policies with temporary credentials on loopback.

## Embed the event loop

```flex
import "https/server.flex";

fn main() {
    let config=tls_server_config_load("chain.pem","key.pem");
    if !config {return 1;}
    let s=https_server_listen(config,8443,1048576,16777216,30000);
    tls_server_config_free(config);
    if !s {return 2;}
    while https_server_poll(s,1000) {
        while https_server_next(s) {
            let r=https_server_request(s);
            let ok=0;
            if m_eq(http_request_path(r),"/") {
                ok=https_server_reply(s,200,"text/plain","ready\n",6,0);
            }else {
                ok=https_server_reply(s,404,0,0,0,0);
            }
            if !ok {https_server_abort(s);}
        }
    }
    https_server_stop(s);
    return 3;
}
```

* `https_server_listen(config,port,max_body,budget,deadline_ms)` binds IPv4
  loopback. `https_server_bind(config,address,port,max_body,budget,deadline_ms)`
  accepts numeric IPv4 and IPv6. IPv6 listeners set `IPV6_V6ONLY`. A successful
  listener retains the configuration and freezes all policy settings. Release
  your configuration reference after setup. Any handles **borrowed** by that
  configuration must stay valid through listener shutdown.
* `https_server_port(s)` returns the assigned port. `https_server_active(s)`
  counts connected slots, including pending handshakes. `https_server_capacity()`
  is 64. One owner polls, handles requests and stops the server. A blocked
  application handler also blocks the event loop.
* `https_server_poll(s,delay_ms)` accepts and drives peers. It returns 1 for
  a successful turn, including timeout or signal interruption, and 0 for
  invalid arguments, an outstanding request selection or a listener failure.
  Use 0 for a nonblocking turn. The largest delay is 2147483647 ms.
  Handshake failures and per-connection I/O errors retire only that peer.
* `https_server_next(s)` returns 200 for a complete request or 0 when none
  can be selected. Always reply or abort before calling poll again.
  `https_server_request(s)` exposes the [HTTP request accessors](../http/request.flex),
  including method, path, query and repeated fields. Use `https_server_body(s)`
  with `https_server_size(s)` for the binary body. An empty body has a non-null
  pointer and size zero. These views survive a reset of caller scratch.
* `https_server_protocol(s)` returns 1 or 2. `https_server_stream_id(s)`
  returns the HTTP/2 stream ID or 0. `https_server_version(s)` and
  `https_server_suite(s)` return the TLS wire codes. `https_server_name(s)`
  returns the original NUL-terminated SNI name or 0.
  `https_server_resumed(s)` reports a resumed connection.
  `https_server_client_fingerprint(s)` returns a borrowed 32-byte SHA-256
  fingerprint of the authenticated client leaf or 0. Apply application
  authorization separately. All request accessors return 0 without a selection.
* `https_server_reply(s,status,type,p,n,extra)` queues a final response with
  status 200–599. Supply a binary span, an optional content type and optional
  CRLF-separated header lines without a terminating blank line. Use 0 for
  omitted strings. The server owns framing and rejects attempts to override
  it. A successful call returns 1, copies the response and ends the selection.
  The body may point directly into the selected request. On 0 the selection
  remains valid for a corrected or smaller response. A zero-byte 503
  needs no payload reservation. If the peer's header limit prevents
  even this reply, abort the selection. Delivery requires subsequent poll calls.
* `https_server_abort(s)` releases the selected connection and all sibling
  streams immediately. `https_server_stop(s)` closes the listener, discards
  pending writes, releases all peer state and invalidates the handle.

## Framing and resource policy

HTTP/1 accepts one origin-form request per connection, a single Host and
an optional single decimal Content-Length. HTTP/1.0 uses the same strict
Host rule. The response advertises `Connection: close` and the server sends
TLS close_notify. Transfer codings, pipelining, CONNECT tunnels and protocol
upgrades are unsupported. The server can send 100 Continue before receiving
a fixed-length body. HTTP/2 uses DATA frames with flow control, up to 16
concurrent streams, and keeps the connection open. Both profiles validate
the authority and check the DNS host against SNI. A routing mismatch returns
421. The application receives only authenticated, fully assembled requests.
The query and path remain percent-encoded. The application must validate
decoded data before using it, especially for filesystem paths.

The common request header limit is 8192 bytes including the blank line,
after conversion to canonical headers for HTTP/2. Request and response
bodies are buffered. `max_body` accepts 0 through 1 GiB and limits each
request. Responses have a 1 GiB ceiling. HEAD sends the advertised size
without a payload. Status 204, 205 and 304 suppress payloads.

`https_server_reserved(s)` tracks request and response payload capacity
against the shared, nonnegative `budget`. Replacing a request can reuse its
charge. The budget excludes TLS state, per-stream and connection structures,
header storage, allocator overhead and temporary copies during replacement.
It is **not a process memory limit**. Set it well below available memory.
Deadlines use the monotonic clock. The timer starts at accept and resets
after handshake completion and each successful application reply. Each
byte of a partial request leaves the deadline unchanged. HTTP/2 shares
one deadline per connection. The loop bounds work per slot and rotates
service order. It does synchronous cryptographic work on that same thread.

See the [server test runner](../../tests/https-server/run.sh) and the
[proof and interoperability guide](proofs/README.md).
