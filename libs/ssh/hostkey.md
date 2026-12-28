# SSH host keys and OpenSSH certificates

Import [`ssh/hostkey.flex`](hostkey.flex) for verification of SSH-2 public
keys, signatures and OpenSSH v01 certificates. A client needs **both**
the server's signature over the exchange hash and an independent trust
decision for the requested host. The [known-hosts APIs](hosts.md) apply
pins, certificate authorities and revocations. These low-level functions
do not read files, select trusted CAs, consult the clock or contact a peer.

## Wire representation

Pass the bytes inside each SSH string, excluding the four-byte outer
length. The public key starts with its own length-prefixed algorithm
name. The signature contains exactly two strings, the ordinary signature
algorithm name and its binary signature. The message is the exact byte
sequence signed by the peer. For key exchange, pass the exchange hash
itself, without another SSH length or caller-applied digest.

| ID | Negotiated name from `shk_name(id)` | Name in the key blob | Signature ID |
| --- | --- | --- | --- |
| 1 | `ssh-ed25519` | `ssh-ed25519` | 1 |
| 2 | `ecdsa-sha2-nistp256` | `ecdsa-sha2-nistp256` | 2 |
| 3 | `rsa-sha2-512` | `ssh-rsa` | 3 |
| 4 | `rsa-sha2-256` | `ssh-rsa` | 4 |
| 5 | `ssh-ed25519-cert-v01@openssh.com` | `ssh-ed25519-cert-v01@openssh.com` | 1 |
| 6 | `ecdsa-sha2-nistp256-cert-v01@openssh.com` | `ecdsa-sha2-nistp256-cert-v01@openssh.com` | 2 |
| 7 | `rsa-sha2-512-cert-v01@openssh.com` | `ssh-rsa-cert-v01@openssh.com` | 3 |
| 8 | `rsa-sha2-256-cert-v01@openssh.com` | `ssh-rsa-cert-v01@openssh.com` | 4 |

`shk_blob_name(id)` gives the third column. Both name functions return
a static NUL-terminated string or 0 for an unknown ID. The two RSA
negotiations share a key encoding. A signature must use the exact
negotiated SHA-2 algorithm. **SHA-1 signatures are never accepted.**

## API

* `shk_verify(id,blob,bn,sig,sn,msg,n)` returns 1 for the correct key
  type and a valid signature over the message. With IDs 5 through 8 it
  also requires a signed host certificate and verifies the issuer's
  signature over the original certificate bytes, through and including
  the serialized issuer key. It has no hostname or time input.
* `shk_cert_authority(blob,bn,host,now,len_out)` verifies a host certificate
  including its signature, principal and validity at `now`. On success it
  returns a pointer **into the supplied certificate** and writes the byte
  count of that ordinary issuer key to the caller's 64-bit word. Keep the
  certificate unchanged while using the result. Failure returns 0 and
  clears a valid, disjoint output word. The caller must independently
  trust this issuer for the host and port and check revocations.
* `shk_plain_id(blob,bn)` validates an ordinary key and returns 1, 2 or 3
  for Ed25519, P-256 or RSA. It returns 0 for certificates and invalid
  keys. `shk_valid(blob,bn)` returns 1 for a valid ordinary key or a
  correctly signed, structurally acceptable host certificate. It performs
  no current-time or hostname check.
* `shk_subject(blob,bn,out,cap)` writes the ordinary public key blob from a
  plain key or a signed host or user certificate. It returns the byte
  count, or 0 with output unchanged on failure. A 2048-byte output
  accommodates all supported keys. This representation lets revocation
  checks compare the subject across certificate renewals.
* `shk_user_cert_id(blob,bn)` checks the structure and CA signature of a
  user certificate and returns 5, 6 or 7 according to its subject, or
  0 on failure. This supports local identity selection. User certificate
  parsing does not authorize a login, enforce user restrictions or grant
  any host trust.

Key blobs are limited to 32768 bytes and signature blobs to 2048. Supply
stable readable inputs and disjoint writable output storage. An empty
message may use `msg=0,n=0`. Pointer checks detect invalid span arithmetic
but cannot check whether a caller actually mapped that memory.

## Verification policy

* [Ed25519](../crypto/curve25519.flex) uses the 32-byte point encoding
  and a 64-byte signature. Both the public point and signature point must
  pass strict subgroup and canonical encoding checks.
* [P-256](../crypto/p256.flex) requires the curve string `nistp256` and an
  uncompressed 65-byte SEC1 point. The signature holds exactly two
  positive canonical SSH mpints, each at most 32 magnitude bytes.
  Verification checks both scalar ranges and the SHA-256 digest.
* [RSA](hostkey-rsa.flex) accepts odd moduli with 2048 through 8192
  significant bits and odd public exponents from 3 through 4294967295.
  The exponent and modulus are positive canonical mpints. The signature
  is an unsigned big-endian integer smaller than the modulus, at most
  the modulus width. Omitted leading zero bytes are accepted under
  [RFC 8332](https://www.rfc-editor.org/rfc/rfc8332#section-3).
  Verification checks all PKCS#1 v1.5 padding, the exact SHA-256 or
  SHA-512 DigestInfo with NULL parameters, and every digest byte. The
  implementation adapts the [FIDO verifier](../fido/rs256.flex) with
  variable-width Montgomery arithmetic. Key format checks cannot
  establish how the issuer generated a key.
* [Certificate metadata](hostkey-cert.flex) must have a nonempty unsigned
  validity interval and an empty reserved field. The CA must be an
  ordinary key of a supported type. Its algorithm can differ from the
  subject's. Any host critical option causes rejection. Unknown extensions
  are ignored after checking ordered, unique name/data pairs. Extension
  names use 1–64 printable non-space ASCII bytes without commas.
* A host certificate must list 1 through 256 nonempty principals. Supply
  `host` as a bare, NUL-terminated name of 1–255 ASCII letters, digits,
  hyphens, dots, underscores, colons or percent signs. An entire principal
  must match with ASCII case folding. Wildcards have no special meaning
  here. Pass nonnegative Unix seconds from a trusted wall clock. The
  valid interval includes `valid-after` and excludes `valid-before`.
  The unsigned all-ones upper bound represents “forever”.

## Reproduce the checks

Run from the repository root with a current compiler. The Python driver
uses the standard library and local `ssh-keygen`. It builds and runs the
[native tests](tests/hostkey.flex) with the direct and IR pipelines.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/stage2}
python3 tests/ssh/hostkey.py "$compiler"
"$compiler" verify libs/ssh/proofs/hostkey.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [OpenSSH fixtures](../../tests/ssh/hostkey.py) exercise each subject
and issuer combination, validity boundaries, principal and critical-option
policy, identity extraction, malformed keys and altered signatures. The
driver compares public RSA operations with Python's three-argument
`pow`, including non-word-aligned moduli. Native tests also exercise guard
pages, a published Ed25519 vector, a valid certificate whose RSA signature
omits a leading zero, changes to each encoded RSA byte, and freshly signed
metadata at and beyond the blob and principal-count limits.

The [checked contracts](proofs/hostkey.flex) cover selected properties of
signature names and algorithm binding, the terminal signature field,
size limits, mpint views, timestamps, certificate type and critical-option
policy, principal handling, RSA profile and workspace sizes, masked
reduction steps and both DigestInfo comparisons. Some use fixed model
addresses with symbolic bytes. The
complete parser, cryptographic constructions and exponentiation, trust
configuration, clock accuracy, compiler output and timing remain outside
these claims.
