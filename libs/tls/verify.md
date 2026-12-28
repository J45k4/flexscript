# Native TLS server certificate verification

Import [verify.flex](verify.flex) for the web client's X.509 verifier. It
uses the native [DER](../crypto/x509-der.flex), [name](../crypto/x509-names.flex)
and [extension](../crypto/x509-extensions.flex) readers and the numeric
address codecs in [dns.flex](../ssh/dns.flex). The original
[single-anchor crypto API](../crypto/x509.md) remains available.

For the other direction, a [TLS server](server.md) uses
[`tls_verify_client_chain`](mtls.md) with a separately configured client
CA store. That entry point checks clientAuth purpose and leaves account
authorization to the application. The hostname and serverAuth requirements
below apply to `tls_verify_chain`.

## Calling convention

`tls_verify_chain(chain,count,trust,host,hn,now,keyout)` returns 1 for an
authenticated path. All failures return 0 and leave `keyout` unchanged.

* Supply 1 to 16 consecutive 16-byte entries, each a DER pointer followed
  by its byte count, stored as two native words. Each certificate has a
  maximum size of 1 MiB. The first entry is the server certificate.
  Remaining entries are possible issuers. They may include a root, omit
  the root, contain cross-certificates or arrive out of order.
* Pass a live [trust store](trust.md) obtained independently of the peer.
  Keep it and every input span mapped, stable and readable during the call.
  `now` is the verification time in Unix seconds. The verifier does no
  I/O, clock lookup, issuer download or automatic trust discovery.
* `host,hn` is the expected bare ASCII identity, without a NUL terminator,
  port or IPv6 brackets. `tls_verify_identity(host,hn)` returns 1 for a
  DNS name, 2 for a numeric IPv4 or IPv6 address and 0 for invalid input
  or allocation failure. Send SNI only for DNS.
* Supply a writable **1088-byte** key buffer disjoint from the chain
  array, all DER spans, the host and the trust store. The verifier checks
  address arithmetic and overlap. Mapped storage is the caller's
  responsibility. The returned key contains its own bytes and zero
  padding. Once the call returns, it needs no input buffers or store.
  Treat it as opaque and retain it unchanged for signature verification.

`tls_verify_key_type(key)` classifies a returned key. An unknown tag
returns 0. `tls_verify_signature(key,scheme,msg,n,sig,sn)` verifies the
exact un-hashed message and returns 1 only for a valid matching signature.
Message and signature spans are read-only. A null message is allowed for
zero bytes.

| Key type | Public key | Signature schemes |
| --- | --- | --- |
| 1 | rsaEncryption, 2048–8192 bits, odd exponent 3 through 2³²−1 | PSS `0804/0805/0806`, PKCS #1 v1.5 `0401/0501/0601` |
| 2 | P-256 | ECDSA `0403` |
| 3 | P-384 | ECDSA `0503` |
| 4 | Ed25519 | Pure Ed25519 `0807` |
| 5 | P-521 | ECDSA `0603` |

Scheme numbers are hexadecimal. Each RSA list is in SHA-256, SHA-384,
SHA-512 order. RSA signatures have the exact modulus width. ECDSA
signatures are DER pairs of positive INTEGERs. Ed25519 signatures have 64
raw bytes. The TLS engine must enforce its advertised schemes and
protocol version, including the prohibition on PKCS #1 v1.5 for TLS 1.3
CertificateVerify.

`tls_verify_signature12(key,scheme,msg,n,sig,sn)` additionally permits
ECDSA with SHA-256, SHA-384 or SHA-512 (`0403/0503/0603`) on any
supported curve. TLS 1.2 and certificate signatures encode these hash
choices independently of the curve. The implementation uses the leftmost
digest bits up to the order width and left-pads shorter digests.

## Authentication policy

* Verify the original TBSCertificate encoding at every link. The outer
  and inner AlgorithmIdentifiers must be byte-identical. No SHA-1 or
  MD5 link is accepted. PSS parameters must specify a supported SHA-2
  hash, MGF1 with that hash, salt of exactly the digest size, and the
  omitted default trailer field. RSA encryption and v1.5 identifiers
  allow NULL or absent parameters. Restricted RSA-PSS public keys,
  explicit curve parameters and compressed points are unsupported.
* Require v3 certificates with definite minimal DER lengths, no unique IDs,
  no trailing bytes, and positive minimal serial numbers up to 20 bytes.
  Check every selected certificate's validity interval inclusively,
  including the anchor. Peer dates use UTC seconds and Z, with UTCTime
  through 2049 and GeneralizedTime from 2050.
* A trust-store entry is an out-of-band CA. Its own signature is never
  used as evidence. Its signature envelope must still be well formed.
  For compatibility with existing Linux roots, only anchors may have a
  zero or negative minimal serial, use GeneralizedTime in 1950–2049 or
  omit the critical flag on CA basicConstraints. These exceptions never
  promote a peer-supplied certificate to an anchor.
* Require a byte-exact issuer/subject Name match, matching AKI and SKI
  when both exist, and a matching issuer Name and serial for an explicit
  authority certificate reference. Directory attributes use UTF8String,
  PrintableString or IA5String. A path cannot reuse a public key.
* Require CA basicConstraints with cA true on issuers. Count only
  non-self-issued intermediate CAs against pathLenConstraint. The leaf
  may omit basicConstraints or use cA false. If present, keyUsage must
  permit digitalSignature on the leaf and keyCertSign on CAs. A leaf
  with keyCertSign fails. Any extendedKeyUsage must include serverAuth.
* Require a matching SAN. An empty leaf subject requires a critical SAN.
  DNS matching folds ASCII case. A wildcard occupies the entire first
  label, consumes exactly one label and needs at least two suffix labels.
  DNS names have no trailing dot, at most 253 bytes and up to 63 bytes per
  label. IPv4 uses strict dotted decimal, IPv6 allows compression and an
  IPv4 tail. IP matching compares the binary address and its width.
  Noncritical email, URI, directory name and registered ID entries never
  establish identity. There is no common-name fallback, IDNA conversion,
  zone identifier handling or public suffix lookup.
* Permit at most 64 extensions per certificate. Reject duplicates,
  unsupported critical extensions, name constraints, policy mappings,
  policy constraints, inhibitAnyPolicy, proxy certificates and TLS
  Feature. Other unknown noncritical values remain opaque. There is no
  revocation, OCSP, certificate transparency or policy tree processing.

## Search bounds

The verifier parses each peer once and expands each reachable certificate
at most once, preferring the smallest path length charge. It tries
matching store issuers before peer issuers and filters by Name before
decoding anchor keys. Only a verified link to a store entry completes a
path. An unusable extra peer or unrelated anchor cannot authenticate
anything. The first verified route to a peer is retained, so this bounded
search does not enumerate every possible path.

Each call permits up to 64 distinct signature checks. A result can be
reused only for the same child and byte-identical issuer SPKI, after
checking each candidate's own constraints. Exhaustion fails closed.
Scratch uses `1312 * (count + 1) + 2080` bytes, at most 24,384 bytes,
plus short-lived cryptographic workspaces. Everything is released before
return.

## Reproduce the checks

Run from the repository root with a built Flexscript compiler. The
[standalone tests](tests/verify.flex) use fixed public fixtures and run
without external libraries. The [offline comparison](../../tests/https/verify.py)
uses Python and cryptography 41 or newer to generate and sign certificates
for the [native test adapter](../../tests/https/verify.flex).

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-flexscript}
work=build/https/verify
mkdir -p "$work"
for pipe in direct ir
do
    "$compiler" --native-pipeline "$pipe" libs/tls/tests/verify.flex -o "$work/test-$pipe"
    "$work/test-$pipe"
    "$compiler" --native-pipeline "$pipe" tests/https/verify.flex -o "$work/peer-$pipe"
done
python3 tests/https/verify.py "$work/peer-direct" "$work/peer-ir"
"$compiler" verify libs/tls/proofs/verify.flex --no-trusted --defer-memory-aliases \
    --circuit-gates=524287 --circuit-words=131072
```

[The source proofs](proofs/verify.flex) cover selected executable helpers
for input and memory bounds, key classification, algorithm identifiers,
signature dispatch, PSS parameters, scalar and serial syntax, typed IP
matching, critical extension and usage policy, issuer selection steps,
path length accounting, and signature cache writes and limits. They do
not prove the whole parser, search, DNS matching loops, cryptographic
primitives, compiler or end-to-end TLS authentication.
