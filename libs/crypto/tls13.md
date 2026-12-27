# TLS 1.3 over a byte stream

[The TLS API](tls13.flex) performs a full server-authenticated TLS 1.3
handshake and protects application records. The caller supplies ordered
transport, timeouts, certificate policy and a trustworthy verification time.
The module opens no sockets and changes no system trust settings. Import
`"crypto"` or `"crypto/tls13.flex"`.

This is an experimental, opt-in profile. The existing production TLS
adapters remain separate. See the [verification limits](proofs/README.md)
and [certificate policy](x509.md) before use.

## Create one session per connection

* `crypto_tls13_client(host,hn,anchor,an,now)` takes an ASCII DNS name
  without a trailing dot, one trusted DER CA (1–262144 bytes), and the
  current Unix time in seconds. It sends the name as SNI and verifies the
  server against that same name. The CA must come from the caller's trust
  configuration. Never select one from the untrusted peer's chain.
* `crypto_tls13_client_suite(host,hn,anchor,an,now,suite)` restricts the
  offer to `0x1303` (ChaCha20-Poly1305 with SHA-256) or `0x1301` (AES-128-GCM
  with SHA-256). Pass zero to offer both in that order. The server takes
  the first supported suite in the client offer.
* `crypto_tls13_server(chain,count,scheme,secret)` takes a leaf-first array
  of 1–16 pairs of words. Each 16-byte entry contains the DER pointer
  followed by its length. Use `0x0807` for a 32-byte Ed25519 seed or
  `0x0403` for a 32-byte big-endian P-256 private scalar. The constructor
  checks the secret against the leaf public key. Configure a certificate
  appropriate to the intended service. The server uses one configured
  identity and does not select between certificates by SNI.

Each constructor returns a new opaque handle or zero on failure. The
session copies configuration bytes. Wipe caller-owned secrets when no
longer needed. Each session occupies 860160 bytes plus transient operation
scratch. The largest handshake message is 262144 bytes including the
four-byte header. For the server chain this means `8 + 5*count` bytes of
framing plus all DER bytes must fit. Limit live connections and apply
transport deadlines independently.

## Drive the connection

Use one owner for each handle. A new client already has a ClientHello
queued. A new server waits for input. The following order works with
blocking sockets, nonblocking sockets, or a pair of in-memory streams.

1. If `crypto_tls13_failed(s)` is true, stop using the session and free it.
2. While `crypto_tls13_output_size(s)` is nonzero, send bytes starting at
   `crypto_tls13_output(s)`. Call `crypto_tls13_drain(s,n)` with the number
   actually accepted by the transport. Keep any unsent suffix queued. On
   a would-block result, wait for writable transport and retry.
3. While `crypto_tls13_data_size(s)` is nonzero, read authenticated bytes
   starting at `crypto_tls13_data(s)`. Call `crypto_tls13_consume(s,n)`
   with the number processed. Consuming wipes that prefix. Application
   messages can span records. Application framing belongs to the caller.
4. When `crypto_tls13_peer_closed(s)` is true, stop reading TLS records.
   Complete any permitted local output and close the local write side.
5. Give received wire bytes to `crypto_tls13_feed(s,input,n)`. It returns
   the number accepted, zero for an empty input or backpressure, and −1
   on terminal failure. Keep the unconsumed suffix, service steps 1–4,
   then retry it before reading more wire bytes. A zero result never means
   that the caller should spin. Input storage must be outside the session.

Output and data pointers are borrowed views. Do not modify them or keep
them across session mutations. Empty queues report a zero pointer. Drain
and consume return 1 for an accepted count and 0 for an invalid count.
Neither accepts more than the current queue size.

The [local interoperability peer](tests/interop/tls13-peer.flex) demonstrates
partial reads, writes, KeyUpdate, echo and orderly shutdown. It uses
deliberately public test credentials. Never deploy those credentials or
install the fixture CA.

## Send, rotate and close

`crypto_tls13_ready(s)` reports a completed handshake. In the client role
the final Finished can still be queued. Drain it before writing. The
server verifies the client Finished before accepting application traffic.
`crypto_tls13_suite(s)` returns the negotiated suite once ready, otherwise
zero. Readiness remains true across an orderly half-close.

* `crypto_tls13_write(s,p,n)` queues one application record of 1–16384
  bytes and returns 1 on success. It copies the bytes, so their storage can
  be reused on return. A prefix starting exactly at `crypto_tls13_data(s)`
  can also be echoed before consumption.
* `crypto_tls13_key_update(s,request)` rotates the write keys. Set `request`
  to 1 to request a reciprocal update or 0 to update one direction only.
  A received request queues the response before further application writes.
  There is a per-direction limit of 2^24 records per traffic key. Check
  `crypto_tls13_key_update_needed(s)` before a write. If true, rotate or close
  after draining pending output. The last sequence number is reserved for
  one of those operations. A peer exceeding the receive limit fails closed.
* `crypto_tls13_close(s)` queues an authenticated `close_notify` and
  disables further local writes. Drain that alert. The read side can
  continue until the peer's own `close_notify` arrives. After processing
  all received bytes, call `crypto_tls13_eof(s)` on transport EOF. It
  returns 1 only for an authenticated peer close without an incomplete
  record or handshake. Any other EOF is a terminal truncation error.

These three send operations require a ready session, an open local write
side and an empty output queue. A zero return can mean a precondition
failed. Check `crypto_tls13_failed(s)` to distinguish a terminal error.
The failure path wipes the session and makes no plaintext available.
A protocol error is reported to the caller without sending a diagnostic
alert. Call `crypto_tls13_free(s)` once on every exit path. It wipes and
unmaps the session and returns zero. All views become invalid.

## Supported profile

RFC 8446 with X25519 ephemeral key exchange, SHA-256 transcript and HKDF,
the two suites above, and Ed25519 or ECDSA P-256/SHA-256 server
authentication. The client always checks the server path, DNS SAN, time,
CertificateVerify and Finished. See [X.509](x509.md) for path restrictions
including exact issuer matching and unsupported constraints.

There is no older-version negotiation, RSA, HelloRetryRequest, ALPN, client
certificate authentication, PSK selection, early data, resumption, or
general Web PKI discovery and revocation. A client recognizes framing for
NewSessionTicket and discards it. No session tickets are issued or reused.
The profile accepts one compatibility ChangeCipherSpec during the handshake.
Both suites use the [portable algorithms](README.md#authenticated-encryption).

## Check interoperability

```sh
python3 libs/crypto/tests/interop/tls13.py build/orbit/flexscript
```

The driver uses Python's `ssl` memory BIOs over local pipes in both directions
with each signature scheme. The native client is exercised with each suite.
The [RFC 8448 trace](tests/tls13-trace.flex) independently checks the
key schedule, Finished and protected records. The [native pair](tests/tls13.flex)
and [record tests](tests/tls13-records.flex) cover combinations of both
suites and signature schemes, fragmentation, coalescing, tampering, hostname
rejection, key rotation, queue boundaries and truncation.
