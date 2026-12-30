# Native TLS

For incoming connections, use [`import "tls/server.flex";`](server.md)
or the [HTTPS listener](../https/server.md). The server guide covers
[signing identities](identity.md), SNI routing, ALPN, [mutual TLS](mtls.md)
and resumption. The client API below has a separate entry point.

## Client

`import "tls";` connects to a server using TLS 1.2 or TLS 1.3. The
[stream API](stream.flex) uses the [native TCP and DNS layer](../ssh/net.md)
on Linux and Windows x64. The [incremental API](client.flex) lets a caller supply its own
transport. Both use the same Flexscript handshake, record and
[certificate verification](verify.md) code. Linux builds require no shared
libraries. Windows uses system calls through the [Win64 runtime](../../docs/windows.md).
Neither requires OpenSSL.

Use [`import "https";`](../https/README.md) for a complete HTTP request.
The smaller [connection example](../../examples/tls-connect.flex) authenticates
a server, reports its TLS version and closes without sending application data.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
mkdir -p build
"${FLEXSCRIPT:-flexscript}" examples/tls-connect.flex -o build/tls-connect
build/tls-connect example.com 443
```

## Connect and transfer data

```flex
import "tls";

// Read one complete five-byte response to a five-byte application message.
fn exchange(host,port,out) {
    let c=tls_open(host,port,10000);
    if !c {return 0;}
    let ok=tls_stream_write(c,"hello",5);
    let at=0;
    while ok && at<5 {
        let n=tls_stream_read(c,out+at,5-at);
        if n<=0 {ok=0;}else {at=at+n;}
    }
    tls_stream_close(c);
    return ok;
}
```

The caller supplies a writable five-byte output buffer. This example assumes a
fixed-length protocol. For a close-delimited protocol, require a clean TLS
shutdown before accepting the message.

| Constructor | Ownership and policy |
| --- | --- |
| `tls_open(host,port,timeout_ms)` | Discover and own the [system CA store](trust.md). Offer both versions without ALPN. |
| `tls_open_with(host,port,trust,timeout_ms,alpn)` | Borrow a caller-selected trust store, offer both versions and the requested ALPN protocols. |
| `tls_open_config(host,port,trust,timeout_ms,alpn,low,high,suite,group)` | Also set a version range, optional cipher suite and initial TLS 1.3 key share. |
| `tls_stream_attach(fd,host,trust,timeout_ms,alpn)` | Consume an already connected stream socket even on failure. Skip address lookup and TCP connect. Authenticate the expected host using the borrowed store. |

Pass a NUL-terminated ASCII DNS name or bare IP address, an integer port
from 1 through 65535, and a positive timeout in milliseconds. Use a DNS
name without a trailing dot or an IP literal without URL brackets. Only DNS
names generate SNI. A constructor returns an authenticated stream or zero.
A missing or invalid explicit trust source fails closed. Keep a borrowed
store alive through `tls_stream_close`.

* `tls_stream_read(c,out,capacity)` returns a positive byte count, zero
  for an authenticated peer close, or −1 on failure. Supply positive
  capacity. A socket EOF before `close_notify` is a truncation error.
* `tls_stream_write(c,p,n)` returns 1 for a complete write, including a
  zero-length write, or 0 on failure. A prefix might already have reached
  the peer. The stream splits writes into records and rotates TLS 1.3
  traffic keys when required.
* `tls_stream_version(c)`, `tls_stream_suite(c)` and `tls_stream_alpn(c)`
  return the negotiated values below. Zero for the version means there
  is no live authenticated connection.
* `tls_stream_timeout(c,ms)` starts a new relative deadline and returns
  1 on success. By default lookup, connect, handshake and all I/O share
  one monotonic deadline. Waiting between calls uses up that budget.
  A blocking filesystem read or a cryptographic operation can run past
  the cutoff. The timeout bounds network waits.
* `tls_stream_key_update(c,request_peer)` sends a TLS 1.3 KeyUpdate.
  Choose 0 to rotate the write key or 1 to request a reciprocal update.
* `tls_stream_shutdown(c)` sends `close_notify` and closes the local
  write side. It returns 1 on success. Read to a clean peer close if the
  application requires one. `tls_stream_close(c)` attempts local shutdown,
  releases the socket and all owned storage, and returns zero. Call it
  exactly once even after an I/O failure. It accepts a zero handle.

Use one serialized owner per stream. Supply mapped, stable buffers,
disjoint from the handle and its private storage. A failed operation does
not authorize replay of a partially sent message.

## Negotiation

The [ClientHello](hello.flex) carries a single offer. The
[dispatcher](probe.flex) examines at most 444 wire bytes to choose an
engine, preserving the original record boundaries. That engine validates
the whole flight. An invalid selection or failed authentication terminates
the connection. The client never reconnects with weaker options.

| Parameter | Values |
| --- | --- |
| `low`, `high` | `0x0303` for [TLS 1.2](v12.md), `0x0304` for [TLS 1.3](v13.md). The default permits both. Set them equal to require one. |
| `suite` | 0 for the normal offer. A nonzero suite must match the requested version range and narrows the offer to its version. |
| `group` | 29 for X25519 (default) or 23 for P-256. A TLS 1.3 server may request a single retry. TLS 1.2 supports both groups. |
| `alpn` offer | 0 for none, 1 for `http/1.1`, 2 to require `h2`, 3 to offer `h2` then `http/1.1`. |
| ALPN result | 0 for no negotiated protocol, 1 for `http/1.1`, 2 for `h2`. |

The nine suites use ECDHE with AES-128-GCM, AES-256-GCM or
ChaCha20-Poly1305. TLS 1.2 requires extended master secret and the
initial secure renegotiation indication. The server certificate profile
supports RSA, ECDSA P-256/P-384/P-521 and Ed25519. The
[trust loader](trust.md) accepts PEM, DER and bounded CA directories,
and the [verifier](verify.md) checks signatures, identity, validity,
issuer constraints and server purpose. Neither trusts a root simply
because the peer sent it. Applications need a trustworthy wall clock.

## Incremental I/O

1. Call `tls_client_new(host,hn,trust,now,alpn)` or
   `tls_client_config(host,hn,trust,now,alpn,low,high,suite,group)`.
   Use the exact host byte count, a live trust store and a trusted
   verification time in Unix seconds. The client copies the host.
2. While `tls_client_output_size(s)` is positive, send a prefix of
   `tls_client_output(s)` and acknowledge just the sent bytes with
   `tls_client_drain(s,n)`. The first output is the ClientHello.
3. Pass wire bytes to `tls_client_feed(s,p,n)`. It returns the consumed
   prefix length, or −1 for terminal failure. Retain the suffix and
   service pending output, data and peer closure before feeding more.
   A zero result can indicate backpressure.
4. `tls_client_ready(s)` signals authenticated state. Drain pending
   handshake output before writing. Inspect `tls_client_version(s)`,
   `tls_client_suite(s)` and `tls_client_alpn(s)`. Before authentication,
   all three accessors and the data pointer and length return zero.
5. Read a prefix of `tls_client_data(s)` up to `tls_client_data_size(s)`.
   Acknowledge it with `tls_client_consume(s,n)`. Output and data views
   belong to the client and can change on the next mutation.
6. `tls_client_write(s,p,n)` queues one application record of 1–16384
   bytes with an empty output queue. If `tls_client_key_update_needed(s)`
   is true, use `tls_client_key_update(s,0)` and drain before writing.
   The corresponding TLS 1.2 key limit requires a new connection.
7. Queue local closure with `tls_client_close(s)` and drain.
   `tls_client_peer_closed(s)` reports authenticated peer shutdown.
   Call `tls_client_eof(s)` on transport EOF and require 1 for a clean end.
   Stop on `tls_client_failed(s)`. Call `tls_client_free(s)` on every exit.

Drain, consume, write, key update and close report 1 on success. The
incremental owner supplies deadlines, fair scheduling, I/O and socket
cleanup. The [engine notes](v13.md) describe record limits and retry rules.

## Scope

This experimental client performs full server-authenticated handshakes.
It supports an empty response to optional certificate requests. It has no
client identities, resumption, 0-RTT, revocation checking or certificate
transparency enforcement. Unsupported critical extensions and some valid
but out-of-profile chains are rejected. See the [verification limits](verify.md)
and [source proofs and peer tests](../https/proofs/README.md). Independent
security review remains outstanding. The existing
[single-anchor TLS 1.3 server](../crypto/tls13.md) is a separate API.
