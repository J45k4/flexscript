# Checking native TLS, HTTP/2 and HTTPS

Run the [test driver](../../../tests/https/run.sh) from a checkout or
extracted library bundle on Linux x86-64. These checks use the Flexscript
0.1.0 compiler built from this tree. Older bootstrap compilers can reject
the source contracts. In an installed prefix, run from `share/flexscript` and point
`FLEXSCRIPT` at the installed compiler.

```sh
export FLEXSCRIPT=/path/to/flexscript
bash tests/https/run.sh
CLEAN_ROOM=1 PROOFS=0 bash tests/https/run.sh
INTEROP=1 PROOFS=0 bash tests/https/run.sh
INTEROP=1 CLEAN_ROOM=1 PROOFS=0 bash tests/https-server/run.sh
```

The first command uses Bash, ordinary Linux tools and `readelf` to compile
and run the native tests in direct and IR modes, both normally and with
checked memory. It checks the raw executables for static PIE layout, an
explicitly non-executable stack and no writable executable load segment,
interpreter or dynamic segment. Native test programs run with an empty
`PATH`. It also checks the proof entry points and runs the aggregate.
Use `PROOFS=0` for a shorter execution-only run or `CHECKED=0` to skip
the second compilation of each native unit test.

The [server runner](../../../tests/https-server/run.sh) selects the server
programs from the same driver. Both runners use the full proof aggregate
unless `PROOFS=0` is set. Compilation and test cases run in sequence.

The compiler workflow also sets `CLEAN_ROOM=1`. This requires Bubblewrap
with permission to create private user and network namespaces. Each test
runs a native client and a [Flexscript TLS fixture](../../../tests/https/isolated.flex)
on a private loopback interface. The temporary root filesystem contains
only those two executables, a hosts file and a public test CA. The tests
check an authenticated handshake, a chunked response split across a TLS
record boundary after KeyUpdate, and a name mismatch that must close the
socket before the server receives an HTTP request. The test CA stays
inside the fixture and is never installed on the host.

The [isolated HTTPS pair](../../../tests/https-server/isolated.flex) uses
the public listener API and the native `flexhttps` client in the same
minimal environment. Each pipeline checks GET, binary POST and rejection
of a mismatched hostname over all four TLS and HTTP version combinations.
The [fixture identity](../../../tests/https-server/fixtures.flex) is public
test data. Never use it to identify a real service.

The `INTEROP=1` command adds independent peers and test-vector regeneration.
These checks use Python 3, `cryptography` with deterministic ECDSA support
(43 or newer), an OpenSSL-enabled Python `ssl` module with TLS 1.3,
`libnghttp2`, Node.js with `node:http2`, curl with HTTP/2, the OpenSSL
command-line tool, a readable system CA store and
local socket access. IPv6 loopback is used when available. They create
temporary certificates, private directories, pipes, socket pairs and
loopback listeners. They never install a CA, require a public website
or use the caller's credentials. The application binaries do not link those
test dependencies.

## Source contracts

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
"$FLEXSCRIPT" verify libs/https/proofs/all.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

[all.flex](all.flex) combines [TLS](../../tls/proofs/all.flex),
[HTTP/2](../../http2/proofs/all.flex) and the HTTPS [client](client.flex)
and [server](server.flex) adapters.
The final `Verified roots` line counts shared dependencies once.
Require every root to pass and the trusted external assumption count to
be zero. Separate sub-suite counts overlap. A resource limit or unresolved
obligation is a failed check. The original [crypto proofs](../../crypto/proofs/README.md)
can also be run in a checkout with `bash tests/crypto/run.sh`.

| Source contracts | Selected properties |
| --- | --- |
| [SHA-384 and KDF](../../tls/proofs/sha384.flex) | Initial words, digest byte order and width, context tag, HMAC pad and PRK workspace separation, block counters and output limits |
| [RSA](../../tls/proofs/rsa.flex), [P-384](../../tls/proofs/p384.flex), [P-521](../../tls/proofs/p521.flex) | Signature scheme and encoding rules, key and span limits, selected limb operations, loads, carries and table bounds |
| [Trust](../../tls/proofs/trust.flex), [X.509](../../tls/proofs/verify.flex) | PEM, DER and store bounds, key types, signatures, extension and usage decisions, path length, issuer search and verification budget |
| [ClientHello](../../tls/proofs/hello.flex), [client](../../tls/proofs/client.flex) | Version and suite policy, exact offer bytes, ALPN matching, retry rules, prefix selection, first-flight cursor, public access before and after authentication, record sizes and network progress |
| [TLS 1.2](../../tls/proofs/v12.flex), [TLS 1.3](../../tls/proofs/v13.flex) | Selected message transitions, nonce and record construction, downgrade and signature decisions, Finished checks, secret erasure, key changes, application data and shutdown |
| [HPACK](../../http2/proofs/hpack.flex), [HTTP/2](../../http2/proofs/client.flex) | Field budgets, decoding steps, frame and stream rules, credit and window updates, partial drains, selected DATA and fragmented field transitions |
| [HTTPS](client.flex) | Trust mode, ALPN and redirect decisions, allocation and field offsets, decimal and chunk parsing, HTTP/1.x framing, body limits and HTTP/2 input and control cursors |
| [Server identities](../../tls/proofs/identity.flex), [client authentication](../../tls/proofs/mtls.flex) | Credential sizes and layouts, positive DER integers, signing inputs, clientAuth purpose, CertificateRequest bytes, Certificate and CertificateVerify framing and signature policy |
| [Server negotiation](../../tls/proofs/server.flex), [cache](../../tls/proofs/server-cache.flex) | Setup and reference limits, initial records and extension bounds, version, suite and ALPN choices, access before authentication, session age, scope, binder comparison and slot erasure |
| [TLS 1.2 server](../../tls/proofs/server12.flex), [flight](../../tls/proofs/server12-flight.flex), [TLS 1.3 server](../../tls/proofs/server13.flex) | Message and record boundaries, selected transitions, transcript and flight bounds, downgrade indication, extension bytes, key layout, authenticated metadata and closure |
| [HTTP/2 server](../../http2/proofs/server.flex) | SETTINGS, frame sequencing, CONTINUATION, PING and GOAWAY, header and payload bounds, reservation changes, field syntax and response suppression |
| [HTTPS listener](server.flex) | Slot layout and rotation, poll interests, deadlines, TLS input cursor, shared reservations, request framing and body progress |

Each proof establishes its written contract under its stated preconditions.
Many call the same routines as the clients and servers. Some use fixed, disjoint model
addresses with symbolic bytes or split boundary cases into several roots.
The public TLS accessor checks assume the phase recorded by the engine.
The checks do not prove that every possible handshake reaches the correct
phase, or establish complete parser, certificate path, cryptographic or
network correctness. Compiler output, operating system behavior, clock,
entropy, trust-store integrity, arbitrary stream interleavings and
side channels remain outside these proofs. Independent review is still
needed before relying on this experimental implementation for sensitive
traffic.

## Execution evidence

* The native suites in [TLS](../../tls/tests), [HTTP/2](../../http2/tests)
  and [HTTPS](../tests) exercise known answers, malformed inputs,
  fragmented messages, caller ownership, framing and allocation limits.
* [Trust discovery](../../../tests/https/trust.py) compares installed
  certificate bytes. The [verifier driver](../../../tests/https/verify.py)
  constructs certificate chains independently. The [RSA](../../crypto/rsa.md),
  [P-384](../../crypto/p384.md) and [P-521](../../crypto/p521.md) guides
  describe optional NIST vector archives supplied locally.
* The [TLS 1.2 peer](../../../tests/https/v12.py) and
  [TLS 1.3 reference](../../../tests/https/v13-reference.py) check
  transcripts independently of the Flexscript engines. The
  [socket peer](../../../tests/https/tls.py) exercises all nine suites,
  version bounds, name and IP checks, SNI, ALPN, timeout, truncation,
  retries and key changes. The [attached-socket test](../../../tests/https/attach.py)
  grants checked clients read access to fd 0, socket access to fd 1, the
  clock and randomness. It also withholds each of the last two grants and
  checks that the socket closes before the client sends any bytes.
* The [HPACK peer](../../../tests/https/hpack.py) and
  [multiplexed protocol peer](../../../tests/https/http2.mjs) exchange
  bytes with nghttp2. [HTTP/1.x](../../../tests/https/http1.py) and
  [HTTPS](../../../tests/https/web.py) exercise framing, uploads, redirects,
  trust and CLI output. [Session checks](../../../tests/https/session.py)
  hold one response until a second stream arrives, test cancellation
  and reset handling, and reuse options and responses under memory and
  descriptor limits.
* [Identity](../../../tests/https-server/identity.py),
  [mutual TLS](../../../tests/https-server/mtls.py) and
  [resumption](../../../tests/https-server/cache.py) compare native decisions
  with independently generated credentials, signatures and sessions.
  The [TLS 1.2](../../../tests/https-server/server12.py) and
  [TLS 1.3](../../../tests/https-server/server13.py) peers drive server
  engines over pipes and verify handshake and record bytes.
* The [HTTP/2 peer](../../../tests/https-server/h2.mjs) and
  [live clients](../../../tests/https-server/live.py) exercise the
  [server example](../../../examples/https-server.flex), including
  authentication, SNI routing, ALPN, session isolation, fragmented input,
  binary transfers, concurrency, deadlines and payload accounting.
  [Node over TLS](../../../tests/https-server/live.mjs) checks overlapping
  streams, small flow-control windows, cancellation, PING and slot reuse.
* The [metadata application](../../../tests/https-server/metadata.flex)
  checks authenticated request accessors and listener cleanup. Python
  and curl compare the reported leaf fingerprint with the SHA-256 digest
  of the test client's own certificate over both HTTP and TLS versions.
