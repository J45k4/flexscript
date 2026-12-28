# Incremental HTTP/2 server

Use `import "http2/server.flex";` to process HTTP/2 bytes after TLS has
selected `h2` via ALPN. The [HTTPS server](../https/server.md) already
provides the TLS connection, socket handling, authority checks, deadlines
and request parser. Use this lower-level interface when you own the
transport. One caller drives each connection.

## Move bytes

Create `h2_server_new(max_body,budget)` for one connection. It returns an
owned handle or 0 and queues the server SETTINGS immediately. Feed the
peer's complete byte stream, starting with the 24-byte client preface.
The engine accepts fragments at arbitrary boundaries.

* Call `h2_server_output_size(h)` to schedule work and
  `h2_server_output(h)` to read the pending bytes. A nonempty offer is
  locked until fully drained. Both accessors can start an offer.
  `h2_server_drain(h,n)` acknowledges a prefix of exactly `n` bytes and
  returns 1 on success. Never acknowledge unsent bytes. When using TLS,
  split the offer into writes of at most 16384 bytes. Drain the encrypted
  output of each TLS write too.
* `h2_server_feed(h,p,n)` takes an external readable span and returns the
  prefix consumed. Keep unconsumed bytes. On 0, drain pending output and
  check for shutdown before supplying further input. A locked offer blocks
  input even after a partial drain. A negative result means an invalid
  call or a connection error. Only complete, validated streams reach the
  request API.
* Check for requests and output after every feed. A zero output size can
  mean a response is waiting for peer flow-control credit. Continue
  receiving frames. The engine handles SETTINGS, PING, WINDOW_UPDATE,
  RST_STREAM, GOAWAY and informational 100 Continue replies.
* `h2_server_failed(h)` reports a connection failure and
  `h2_server_error(h)` returns the HTTP/2 error code. Stop feeding after
  failure. Drain any queued GOAWAY before closing a usable transport.
  A stream error can reset just that stream. On a peer GOAWAY, existing
  requests may finish while new requests are refused.
  `h2_server_done(h)` reports terminal shutdown after output drains.
  `h2_server_free(h)` releases all streams, payloads and compression state
  and returns 0. Free the handle even on a transport error or timeout.

## Handle a complete request

```flex
import "http2/server.flex";

// Called after feed, before accepting any more peer bytes.
fn echo_ready(h) {
    let s=h2_server_next(h);
    while s {
        if !h2_server_respond(h,s,200,"application/octet-stream",
                h2_server_body(s),h2_server_size(s),0) {
            if !h2_server_respond(h,s,503,0,0,0,0) {return 0;}
        }
        s=h2_server_next(h);
    }
    return 1;
}
```

`h2_server_next(h)` selects each completed stream once and returns 0
when none are available. `h2_server_id(s)` returns the client's odd stream
ID. Treat the stream handle and its views as borrowed. Reply before
feeding more bytes, since an incoming reset can release a stream.
A successful response ends its request lifetime. Never access a released
or reused slot through an old handle.

| View | Contents |
| --- | --- |
| `h2_server_headers(s)`, `h2_server_headers_size(s)` | A NUL-terminated, canonical HTTP/1.1 request header block for [http_request_parse](../http/request.flex). The size includes the blank line and excludes the terminator. |
| `h2_server_body(s)`, `h2_server_size(s)` | A binary span, with a non-null empty string for a zero-length body. |

Request validation requires the HTTPS scheme, a method token, an
origin-form target and a valid authority from `:authority` or Host. Both
must agree when present. The adapter synthesizes one Host field, joins
split Cookie fields, verifies the declared length against the body and
preserves percent escapes. It validates and discards trailers. The owner
of a standalone engine must enforce any SNI or application routing policy.

`h2_server_respond(h,s,status,type,p,n,extra)` accepts one final status
from 200 through 599, an optional content type, a binary span and optional
NUL-terminated CRLF-separated fields without a blank line. Pass 0 for
omitted fields. Framing, connection fields and content type are reserved.
The engine lowercases names and preserves repeated fields. HEAD advertises
a length without sending a payload. Status 204, 205 and 304 also suppress
the body. A successful response returns 1 and copies all needed bytes,
including when echoing the selected request. A rejected response returns
0 and leaves the selection available for retry. A peer can advertise a
field list limit too small for even a minimal response.

## Bounds and scheduling

The server permits 16 concurrent streams. Control frames and receive
credit are sent ahead of responses. Response scheduling rotates by one
complete field block or one DATA frame, skipping streams that are out of
credit. The engine uses both connection and stream windows, initially
65535 bytes, and includes DATA padding in flow control.

* The initial [HPACK](hpack.md) decoder table limit is 4096 bytes. Input
  frames carry at most 16384 payload bytes. A field block can span at
  most 256 fragments totaling at most 262144 compressed bytes. The field
  list limit is 16384 bytes including field overhead. The normalized
  request header block is limited to 8192 bytes.
* Request bodies are finite and buffered. `max_body` accepts 0 through
  1 GiB. Responses also have a 1 GiB ceiling. `budget` is a nonnegative
  aggregate cap on reserved payload capacity across streams. A response
  replaces its request's reservation and retains the charge until its last
  output drains or the stream is released. The cap excludes fixed state,
  temporary copies, allocator overhead, headers and HPACK.
* `h2_server_reserved(h)` reports the current payload charge.
  `h2_server_budget(h,limit)` changes the cap for subsequent operations
  and returns 0 if the proposed limit is below the outstanding charge or
  the connection is terminal. A transport sharing memory across peers can
  adjust the cap before each feed or response.
* No server push, CONNECT tunnel, HTTP/1.1 upgrade or cleartext negotiation
  is implemented. Application deadlines belong to the transport owner.

See the [pipe adapter](../../tests/https-server/h2-peer.flex),
[transcript tests](tests/server.flex), [source contracts](proofs/server.flex)
and [verification guide](../https/proofs/README.md).
