# Native HTTP/2 client for HTTPS

[client.flex](client.flex) implements the client side of
[RFC 9113](https://www.rfc-editor.org/rfc/rfc9113) for finite HTTPS
requests and responses. Use one handle per authenticated connection after
ALPN selects `h2`. Queue requests only for origins covered by the
authenticated connection. The [HTTPS adapter](../https/client.flex) owns
TLS, transport I/O and deadlines. The client itself uses native Flexscript,
the [HPACK codec](hpack.md), byte helpers and a shared address parser.
It opens no sockets and loads no external libraries.

## Driving a connection

1. Call `h2_new()`. Zero indicates allocation failure. The first output
   contains the 24-byte client preface and the initial SETTINGS frame.
   Requests may be queued immediately.
2. Queue each request with
   `h2_request(h, method, authority, path, headers, count, body, n, limit)`.
   Success returns a positive, odd stream id. A zero result leaves the
   next id available. Check the arguments, peer limits, available slots
   and shutdown state before trying again.
3. While `h2_output_size(h)` is positive, write up to that many bytes from
   `h2_output(h)`. Report **only the bytes actually written** with
   `h2_drain(h, written)`. It returns 1 for a valid count and 0 without
   moving the cursor for a negative or excessive count. Both output
   accessors can schedule the next frame when the queue is empty.
   Use `h2_pending_size(h)` to inspect only the already queued suffix
   without starting another request or upload.
4. Pass received bytes to `h2_feed(h, p, n)`. It returns the number of
   bytes consumed, including any saved partial frame. Keep an unconsumed
   suffix, drain output and retry that suffix before reading more.
   Zero with nonempty input indicates output backpressure. A negative
   result means invalid input arguments or a fatal protocol error.
5. Check `h2_done(h, id)` and continue pumping for all pending streams.
   A peer can send control frames while an upload is waiting for credit.
   Check for output after input, including a final response. A connection
   EOF before completion leaves the pending exchange incomplete.
6. Call `h2_release(h, id)` to retire a finished stream and make its slot
   reusable. It returns 1 on success. `h2_free(h)` releases all streams
   and the connection. It accepts zero and returns zero.

One owner must serialize calls on a handle. Treat output as read-only
until drained. An outstanding offer can span a complete sequence of
HEADERS and CONTINUATION frames. Partial writes preserve the suffix.
The receive path applies backpressure while a request or receive-credit
offer is outstanding, so the peer cannot spend an unsent window update.
Control replies have priority over new requests and DATA. Uploads rotate
one DATA frame per writable stream.

## Request fields and ownership

`method`, `authority` and `path` are NUL-terminated strings. Supply a
method token up to 32 bytes, a DNS name, IPv4 address or bracketed IPv6
literal with an optional port, and an absolute path including any query.
Use `/` for an empty path. Asterisk-form `OPTIONS` is supported. Tunnels,
HTTP/1.1 upgrade and server push are outside this client.

`headers` points to `count` consecutive records of four 64-bit words
`[name, name_size, value, value_size]`. Both sizes are in bytes.
An empty list can use `0, 0`. Names are lowercased before encoding.
The client supplies the method, HTTPS scheme, authority and path
pseudo-fields. Exclude pseudo-fields, Host, Content-Length and
connection-specific fields. TE may only carry `trailers`. The adapter
can include `accept-encoding: identity` as an ordinary field.

The client encodes all field bytes synchronously. A nonzero `body`
pointer supplies an explicit request body, including a zero-length one.
The client generates Content-Length for explicit bodies and for POST,
PUT and PATCH. Keep the **borrowed body immutable through completion or
cancellation**. A null body is allowed only with `n == 0`. All native
input spans must be valid and separate from mutable protocol storage.
Pointer arithmetic checks cannot validate a mapping.

## Results

| Call | Meaning |
| --- | --- |
| `h2_done(h, id)` | 0 pending, 1 complete, −1 for a failed or unknown stream. Inspect response data as a complete message only on 1. |
| `h2_status(h, id)` | Final HTTP status, or 0 before final headers. HTTP error statuses can be complete responses. |
| `h2_data(h, id)`, `h2_size(h, id)` | Owned contiguous body and its exact binary byte count. A trailing NUL is excluded from the count. |
| `h2_header(h, id, name)` | First case-insensitive match in the final ordinary fields, or 0. |
| `h2_header_count(h, id)`, `h2_header_name(h, id, i)`, `h2_header_value(h, id, i)` | Zero-based field iteration in wire order, preserving duplicates and excluding pseudo-fields. |
| `h2_trailer`, `h2_trailer_count`, `h2_trailer_name`, `h2_trailer_value` | Same signatures as the corresponding header calls, using a separate trailer list. |
| `h2_informational_count(h, id)`, `h2_informational_status(h, id)` | Number of interim responses and most recent interim status. Interim fields are discarded. |

Names and values are NUL-terminated. Invalid indices return zero. Field
and data pointers are read-only and owned by the stream until release or
connection free. Another stream's HPACK decode cannot invalidate them.

The client requires exactly one leading `:status` on each interim and
final response and rejects 101, invalid field syntax, connection-specific
fields, duplicate or invalid lengths, premature DATA and invalid trailers.
Only content octets count toward the response limit or Content-Length.
HEAD and 304 may describe a longer representation without transferring it.
Interim and 204 responses must omit Content-Length. A 205 can declare zero.
An early complete response ends a blocked upload with a NO_ERROR reset.

## Control and error handling

* `h2_failed(h)` reports a terminal connection error. `h2_error(h)`
  returns its numeric RFC error code. A fatal frame queues GOAWAY and
  stops processing further input. Drain that output when feasible.
* `h2_cancel(h, id)` cancels a pending request and queues RST_STREAM
  with CANCEL for an opened stream. `h2_stream_error(h, id)` returns
  the numeric reason. A peer can send a reset with reason zero, so
  always check `h2_done`. A local body-budget violation uses CANCEL.
* `h2_settings_acked(h)` reports acknowledgement of our initial settings.
  `h2_ping(h, opaque)` copies eight bytes and permits one outstanding
  probe. `h2_ping_pending(h)` clears on a matching ACK. Peer PINGs
  receive a separate byte-for-byte echo.
* `h2_goaway(h)`, `h2_last_stream(h)` and `h2_goaway_error(h)` expose
  peer shutdown. New requests are blocked. Unopened streams and pending
  ids above the peer's last id are marked REFUSED_STREAM. Included
  streams can finish. No request is automatically retried.
  `h2_shutdown(h)` queues a local NO_ERROR GOAWAY, immediately refuses
  unopened requests and lets opened streams finish.
* Cancel, ping and shutdown return 1 on success and 0 when inapplicable
  or lacking queue space. A local reset still allows in-flight frames
  to update HPACK and connection-level flow control. Extra DATA or
  HEADERS after a retained peer closure cause STREAM_CLOSED. Unknown
  extensions and deprecated priority weights are ignored. Interleaving
  any frame inside a required CONTINUATION sequence is an error.

## Resource bounds

| Resource | Bound |
| --- | --- |
| Retained streams | 16, including completed results until released. The peer can further limit concurrent openings. |
| Request and response | 64 MiB each per stream. The caller chooses a response `limit` from zero through 67,108,864 bytes. |
| Stream allocation | `131329 + limit` bytes. Two 64 KiB field arenas are reused across request and response. |
| Connection allocation | 352,256 bytes plus one HPACK decoder with a 4,096-byte dynamic table. |
| Frames | Incoming payload at most 16,384 bytes. Outgoing payload at most the peer's limit and 65,536 bytes. The output queue holds 69,632 bytes. |
| Flow control | Connection and stream windows start at 65,535 bytes. Receive windows refill at 32,767 or below. Padding spends credit. Negative send windows after SETTINGS are retained. |
| Field lists | Up to 256 user-supplied request fields and 256 decoded fields per block. Each list costs at most 65,536 bytes including 32 bytes per pair. Respect a smaller advertised peer limit on output. |
| Incoming field block | Up to 262,144 encoded bytes and 256 frames. At most 32 interim responses per stream. |

The request encoder announces a zero dynamic table size and never inserts
fields. The response decoder is shared across streams in wire order.
Malformed or out-of-budget HPACK blocks close the connection because
its compression context can no longer be used safely.

## Reproducing the checks

Run on Linux x86-64 from the repository root. Set `FLEXSCRIPT` to select
a compiler binary. The allocator and test I/O use the Linux x86-64 ABI.

```sh
set -eu
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-flexscript}
out=build/https/h2client
mkdir -p "$out"
for mode in direct ir; do
  "$compiler" --native-pipeline "$mode" libs/http2/tests/client.flex -o "$out/tests-$mode"
  "$out/tests-$mode"
done
"$compiler" verify libs/http2/proofs/client.flex --no-trusted \
  --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [source contracts](proofs/client.flex) cover framing and preface bytes,
sequence and size decisions, both directions of flow control, signed
window changes, partial drains, status and field checks, storage arithmetic,
content-length and no-content rules, and selected complete state changes
including a padded DATA copy, a fragmented field block, an over-limit
reset and both WINDOW_UPDATE handlers on success and failure. Some use
fixed, disjoint symbolic buffers. They establish the stated properties under
their preconditions. They do not prove every parser loop, every stream
interleaving, allocator behavior, transport I/O or the compiler.

The [native transcripts](tests/client.flex) exercise the public API.
An additional [independent peer test](../../tests/https/http2.mjs) uses
Node's built-in nghttp2 server with child pipes. Only this optional
check requires Node with `performServerHandshake` (22.5 or later).

```sh
for mode in direct ir; do
  "$compiler" --native-pipeline "$mode" tests/https/http2-peer.flex -o "$out/http2-peer-$mode"
done
node tests/https/http2.mjs "$out/http2-peer-direct" "$out/http2-peer-ir"
```
