# Incremental TLS server

Use `import "tls/server.flex";` to accept TLS 1.2 and 1.3 over an ordered
byte stream. The [HTTPS listener](../https/server.md) drives this API for
Linux sockets. For a different protocol, the application owns the transport,
deadlines, input buffering and event loop. The engine does its own
handshake, certificate processing and record protection in Flexscript.
It uses kernel randomness and memory allocation. It has no OpenSSL or FFI
dependency.

## Configure a service

```flex
import "tls/server.flex";

fn service_config(chain,key,other_chain,other_key) {
    let c=tls_server_config_load(chain,key);
    if !c {return 0;}
    if !tls_server_add_files(c,"api.example.org",other_chain,other_key)
        || !tls_server_protocols(c,3)
        || !tls_server_resumption(c,256,3600) {
        return tls_server_config_free(c);
    }
    return c;
}
```

A successful constructor returns one owned reference. Setters return 1
on success. Check each result. A setup error invalidates a mutable
configuration so an ignored failure cannot silently weaken the policy.
The first listener or engine that retains the configuration freezes it.
Use a fresh configuration to rotate credentials or change policy. The
configuration, cache and all users of it require one serialized owner.

| Call | Effect |
| --- | --- |
| `tls_server_config_load(chain,key)` | Load and own a default [signing identity](identity.md) from two NUL-terminated paths. |
| `tls_server_config(id)` | Borrow an identity, including one created with `tls_identity_memory`. |
| `tls_server_add_files(c,name,chain,key)` | Copy a DNS pattern and own the corresponding identity. |
| `tls_server_add_name(c,name,id)` | Copy a DNS pattern and borrow the identity. |
| `tls_server_require_sni(c,on)` | With 1, require a matching explicit route. With 0, allow fallback to the default identity. |
| `tls_server_versions(c,low,high)` | Set an inclusive range from `0x0303` (TLS 1.2) through `0x0304` (TLS 1.3). Both are enabled by default. |
| `tls_server_protocols(c,mask)` | Set ALPN policy. Use 0 to disable ALPN, 1 for HTTP/1.1, 2 to require h2 or 3 for both with h2 preferred (default). |
| `tls_server_client_ca(c,path)` | Load and own a [trust store](trust.md) for mandatory client authentication. |
| `tls_server_client_auth(c,trust)` | Require client authentication using a borrowed, nonempty trust store. |
| `tls_server_resumption(c,capacity,lifetime)` | Enable a private in-memory cache with 1–1024 slots and a lifetime of 1–86400 seconds. |
| `tls_server_config_free(c)` | Release one reference and return 0. The final release frees owned identities, client trust data and cached sessions. |

Keep borrowed handles live until **all** listeners and connections using
the configuration have been freed. You can release your own configuration
reference once every required listener or connection has retained it.

The SNI table accepts up to 32 ASCII DNS names and single-label patterns
such as `*.example.org`. Matching ignores ASCII case. An exact route takes
precedence over a wildcard regardless of insertion order. A strict
configuration needs at least one route and rejects a missing name. Name the
default host explicitly too if it must remain reachable under strict SNI.
The operator supplies certificates valid for the names they serve.

An ALPN offer with no common protocol fails when ALPN is enabled. A client
omitting ALPN can connect under masks 0, 1 and 3. In that case the returned
ALPN code is 0 and the HTTPS listener uses HTTP/1.1. Use mask 0 for an
application protocol that does not use HTTP negotiation.

## Drive a connection

1. Call `tls_server_new(c,now)` with the current nonnegative Unix time in
   seconds. This snapshot is used for client certificate verification and
   session age checks. A zero result means setup failed. Enforce an
   independent monotonic deadline for the connection.
2. While `tls_server_output_size(s)` is positive, send a prefix of the
   immutable span at `tls_server_output(s)`. Call `tls_server_drain(s,n)`
   for exactly the bytes accepted by the transport. Retry short writes
   before accepting more wire input. Output may include a handshake flight,
   a session ticket, a key change or a close alert.
3. When `tls_server_data_size(s)` is positive, read authenticated binary
   bytes at `tls_server_data(s)`. Call `tls_server_consume(s,n)` to release
   the prefix you have handled. Both drain and consume return 1 on success.
   Treat every offered span as borrowed until the next state change.
4. Feed a readable external span to `tls_server_feed(s,p,n)`. A positive
   return is the exact number of input bytes consumed. Retain the suffix
   and return to step 2. A zero return means no progress. Check pending
   output, data and peer closure before waiting for more input. A negative
   return is terminal. Do not retry a failed engine.
5. After `tls_server_ready(s)` becomes true and pending wire output has
   drained, `tls_server_write(s,p,n)` queues one record of 1–16384 bytes.
   It returns 1 for success. Split larger messages and drain each record.
   For TLS 1.3, check `tls_server_key_update_needed(s)` before writing.
   Call `tls_server_key_update(s,0)` to change the sending key, or pass 1
   to also request a peer update. Drain the resulting record. TLS 1.2
   requires a new connection when the record limit is reached.
6. Queue `tls_server_close(s)` once and drain the close_notify. Check
   `tls_server_peer_closed(s)` for the peer's authenticated close. On
   transport EOF use `tls_server_eof(s)` to distinguish a complete peer
   shutdown (1) from truncation (0). A raw EOF cannot delimit authenticated
   data safely. Release the handle with `tls_server_free(s)` on every exit.

Check `tls_server_failed(s)` after an unsuccessful operation. Discard a
failed connection. The [listener I/O loop](../https/server-io.flex) shows
partial reads, writes, prefix retention and deadlines.

### Authenticated connection details

Before client Finished succeeds the public metadata accessors return zero.
Afterward `tls_server_version(s)` and `tls_server_suite(s)` return wire
codes, `tls_server_alpn(s)` returns 0, 1 or 2, and
`tls_server_resumed(s)` reports session reuse. `tls_server_name(s)` is
a borrowed, NUL-terminated copy of the original SNI or 0 when absent.
`tls_server_name_size(s)` excludes the terminator. SNI is the name offered
by the client and conveys no client identity.

With [mutual TLS](mtls.md), the server requires a client certificate chain,
checks clientAuth purpose and verifies possession of the private key.
`tls_server_client_fingerprint(s)` returns a borrowed 32-byte SHA-256 digest
of the authenticated leaf DER. It returns 0 without client authentication.
Make authorization decisions separately. The version engines limit each
client Certificate message to 262144 bytes including the handshake header.

### Resumption

Resumption and mutual TLS are both off by default. They are mutually
exclusive so a cached session cannot skip a required client certificate.
Cache entries are bound to the configuration, signing identity, version,
cipher suite, negotiated ALPN and exact case-insensitive SNI. Expiry is
measured from the issuing handshake. Entries outside that interval cannot
be used. Free slots are preferred, then eviction rotates across the cache.

TLS 1.2 uses reusable 32-byte session IDs and extended master secrets.
TLS 1.3 uses stateful opaque tickets with fresh Diffie–Hellman exchange
and SHA-256 or SHA-384 binders. Successful binder verification consumes
the ticket before returning its secret. A bad binder on a selected entry
fails the connection. An unknown or expired entry permits a full handshake.
Cache contents stay in the owning process. Replacing the configuration
starts a fresh cache.

## Supported profile

* The maximum ClientHello is 65536 bytes, including its handshake header.
  It may span several records. A complete ClientHello ends its record.
* The server prefers X25519 and also accepts uncompressed P-256. TLS 1.3
  needs a supported initial share. HelloRetryRequest, early data, external
  PSKs and PSK-only handshakes are unsupported.
* Both versions support AES-128-GCM, AES-256-GCM and ChaCha20-Poly1305.
  TLS 1.3 supports suites `1301`, `1302` and `1303`. TLS 1.2 uses ECDHE
  with `c02f`, `c030`, `cca8`, `c02b`, `c02c` or `cca9`. It requires
  Extended Master Secret and the secure renegotiation indication. The
  server does not renegotiate.
* Server keys can be RSA, ECDSA P-256 or Ed25519. See the [loader and
  signing rules](identity.md) for supported formats and key sizes.
  Client verification uses the bounded [certificate profile](verify.md).
  There is no automatic certificate renewal, revocation lookup or
  post-handshake client authentication.

See the [tests and proof boundaries](../https/proofs/README.md). This
experimental implementation has component contracts and interoperability
tests. A full protocol and implementation security proof remains open.
