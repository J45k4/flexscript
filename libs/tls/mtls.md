# Native TLS client authentication

To require a client certificate on a [TLS server](server.md), call
`tls_server_client_ca(config,path)` or `tls_server_client_auth(config,trust)`
before the first connection. The [HTTPS listener](../https/server.md)
exposes the authenticated digest through `https_server_client_fingerprint`.
This policy applies to every SNI route in the configuration.

Import [mtls.flex](mtls.flex) for initial-handshake client authentication
in a TLS server. The functions take TLS 1.2 (`0x0303`) or TLS 1.3
(`0x0304`) as the negotiated version. Each handshake message includes its
one-byte type and three-byte length. The caller handles record encryption,
reassembly, ordering, transcript updates and Finished.

**Keep the client identity private until CertificateVerify and Finished
have both succeeded.** A verified chain identifies a public key. The
signature proves possession of the corresponding private key. The
application decides which authenticated clients may access a resource.

## Calling convention

* `nts_mtls_request(version,out,capacity)` writes one CertificateRequest
  and returns 31 bytes for TLS 1.2 or 53 bytes for TLS 1.3. On failure it
  returns 0 without writing. TLS 1.2 requests `rsa_sign` and `ecdsa_sign`
  and sends an empty CA list. TLS 1.3 sends an empty context, separate
  `signature_algorithms` and `signature_algorithms_cert` extensions, and
  no CA hints.
* `nts_mtls_certificate(version,p,n,trust,now,keyout,fingerprint)` accepts
  exactly one complete Certificate of at most 1 MiB, including its header.
  The TLS server engines impose a smaller 256 KiB handshake message limit
  for Certificate before invoking this standalone parser.
  It rejects empty lists, empty entries, length mismatches and trailing
  bytes. TLS 1.3 requires an empty request context and a two-byte zero
  extension length after **each** certificate. No entry extensions were
  requested. On success it returns 1, writes the owned leaf public key
  to 1,088 bytes and writes the 32-byte binary SHA-256 digest of the
  exact leaf DER to `fingerprint`. The digest excludes TLS framing and
  other certificates. Failure returns 0 and leaves both outputs unchanged.
* `tls_verify_client_chain(chain,count,trust,now,keyout)` accepts 1 to 16
  consecutive pairs of native words, each a DER pointer followed by its
  byte count. Each DER span is 1 byte to 1 MiB. Supply the client leaf
  first, then possible issuing CAs. It returns 1 and publishes the same
  owned key on success, or 0 with no output change.
* `nts_mtls_verify(version,keyout,p,n,msg,mn)` verifies one complete
  CertificateVerify with a nonempty signature of at most 1,024 bytes.
  Supply the unchanged key from a successful call and the exact nonempty,
  **unhashed** signature input. It returns 1 only for a valid signature
  with an allowed scheme and matching key type. All other results are 0.
  This function does not construct or interpret the supplied transcript.

For TLS 1.2, sign the concatenation of handshake messages from ClientHello
through ClientKeyExchange, including the handshake headers. Omit record
headers, ChangeCipherSpec and CertificateVerify. For TLS 1.3, concatenate
64 space bytes, the 33 ASCII bytes of `TLS 1.3, client CertificateVerify`,
one zero byte and the negotiated transcript hash through the client's
Certificate. The native server requires a usable initial key share.
Append CertificateVerify to the transcript only after verification.

Use an independently configured, live [trust store](trust.md) for client
issuers. `now` is the caller's verification time in Unix seconds. Keep
inputs readable, mapped and stable during each call. Outputs must be
writable and disjoint from each other, from all inputs and from the
entire store. Address arithmetic and overlap are checked. The caller
supplies mapped storage. The functions retain no borrowed memory, perform
no network or file I/O and require no FFI.

## Client certificate policy

The [shared verifier](verify.md) checks signatures, exact issuer names,
AKI/SKI, key validity, path length and inclusive validity intervals up to
an independently trusted CA. Its DER profile, algorithm limits, anchor
compatibility rules and budget of 64 distinct signature checks apply.
The host-checking `tls_verify_chain` API retains its serverAuth policy.

* Every extendedKeyUsage present on a client leaf, issuing CA or trust
  anchor must include `id-kp-clientAuth` (`1.3.6.1.5.5.7.3.2`). An
  extension containing only serverAuth or anyExtendedKeyUsage fails.
  If keyUsage is present, the leaf must allow digitalSignature and
  exclude keyCertSign. CAs must allow keyCertSign. Missing usage
  extensions impose no additional restrictions.
* Certificates use the shared v3 profile with a nonempty extension list.
  Issuers require CA basicConstraints, critical for peer CAs. All supplied
  entries after the leaf must parse as valid client-purpose CAs, even if
  the bounded path search selects a different issuer. Peer-supplied roots
  confer no trust. Only selected links authenticate a path.
* A nonempty directory subject needs no SAN or hostname match. An empty
  subject requires a critical, nonempty SAN. Every present SAN is parsed.
  The shared profile supports DNS and binary IP in critical SANs.
  Noncritical SANs also allow the verifier's email, URI, directory name
  and registered ID forms. No subject or SAN is mapped to an account.
* Revocation, issuer retrieval, policy trees and post-handshake client
  authentication are outside this module.

## Signature policy

The scheme numbers below are hexadecimal. SHA-2 lists use SHA-256,
SHA-384 and SHA-512 in order. The returned key is opaque and can be
classified with `tls_verify_key_type`.

| Key | TLS 1.2 CertificateVerify | TLS 1.3 CertificateVerify |
| --- | --- | --- |
| RSA, rsaEncryption | PSS `0804/0805/0806`, PKCS #1 v1.5 `0401/0501/0601` | PSS `0804/0805/0806` |
| P-256 | `0403/0503/0603` | `0403` |
| P-384 | `0403/0503/0603` | `0503` |
| P-521 | `0403/0503/0603` | `0603` |
| Ed25519 | `0807` | `0807` |

Certificate signatures use the shared X.509 algorithm policy in both
versions. TLS 1.3 advertises PKCS #1 v1.5 only for certificate signatures.
The native verifiers hash the supplied input as required by the scheme.

## Offline verification

The [standalone test](tests/mtls.flex) uses public fixtures. The
[independent comparison](../../tests/https-server/mtls.py) generates a
temporary PKI using Python with cryptography 41 or newer, checks common
client-purpose decisions against `openssl verify -purpose sslclient`,
and runs the [native adapter](../../tests/https-server/mtls.flex) with
an empty executable search path. Private keys stay in the test process.
The comparison also exercises malformed messages, output preservation,
key ownership, all supported signature families and protocol exclusions.

Run from the repository root with a built Flexscript compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-flexscript}
work=build/https-server/mtls
mkdir -p "$work"
for pipe in direct ir
do
    "$compiler" --native-pipeline "$pipe" libs/tls/tests/mtls.flex -o "$work/standalone-$pipe"
    "$work/standalone-$pipe"
    "$compiler" --native-pipeline "$pipe" tests/https-server/mtls.flex -o "$work/peer-$pipe"
done
python3 -B tests/https-server/mtls.py "$work/peer-direct" "$work/peer-ir"
"$compiler" verify libs/tls/proofs/mtls.flex --no-trusted --defer-memory-aliases \
    --circuit-gates=524287 --circuit-words=131072
```

The [source contracts](proofs/mtls.flex) cover request bytes and failure
capacity checks, Certificate headers, bounded list traversal and writes,
entry lengths and TLS 1.3 trailers, output separation, store bounds,
clientAuth OID matching, subject and key usage decisions, CertificateVerify
framing and the exact scheme allowlist. These are component proofs. They
leave full DER and path validation, key and digest publication, cryptographic
primitives, transcript construction, the compiler and end-to-end TLS to
separate validation.
