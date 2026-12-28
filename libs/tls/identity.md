# TLS signing identities

Import [`tls/identity.flex`](identity.flex) to load a leaf certificate,
its private key and optional intermediates once. The native TLS 1.2 and
1.3 servers share this API. Parsing, key checks, signing and public
verification run in Flexscript without an external program or FFI.

```flex
import "tls/identity.flex";

fn certificate_kind(cert_path,key_path) {
    let id=tls_identity_load(cert_path,key_path);
    if !id {return 0;}
    let kind=tls_identity_kind(id);
    tls_identity_free(id);
    return kind;
}
```

## Load and own a credential

| Call | Result |
| --- | --- |
| `tls_identity_load(cert_path,key_path)` | An owned handle or zero. Pass NUL-terminated paths to regular files on Linux x86-64. |
| `tls_identity_memory(cert,cn,key,kn)` | The same handle from two read-only byte spans. The caller retains both inputs and can wipe or release them after the call. |
| `tls_identity_kind(id)` | 1 for RSA, 2 for P-256, 4 for Ed25519. These values match `tls_verify_key_type`. |
| `tls_identity_count(id)` | The number of certificates, from 1 through 16. |
| `tls_identity_chain(id)` | A borrowed, read-only array in input order. For index `i`, use `load64(chain+16*i)` for the DER pointer and `load64(chain+16*i+8)` for its byte count. |
| `tls_identity_free(id)` | Wipe and release the entire handle, returning zero. The chain and all its data pointers expire together. |

The accessors, signer and destructor accept a zero handle and return zero.
Keep each successful handle alive while any call or configuration borrows
it, then free it exactly once. [Server configuration](server.md)
borrows handles supplied to `tls_server_config` and `tls_server_add_name`.
The configuration owns identities loaded by `tls_server_config_load` and
`tls_server_add_files`.

The [certificate loader](identity-chain.flex) takes one DER certificate
or a leaf-first PEM bundle of `CERTIFICATE` blocks. Supply the leaf first
and its intermediates in the order to send them. The encoded source is
limited to 524288 bytes. The exact wire limit is
`8 + 5 * count + sum(DER lengths) <= 262144`. A malformed later block
rejects the entire load. Certificate framing, names, date encoding and
the leaf public key are checked. The loader accepts the ordinary v3
structure or an omitted version with no extensions. It does not reorder
the chain or decide whether a peer should trust it. The peer checks the
issuer path, certificate signatures, validity at its verification time,
host and purpose. See the [verifier profile](verify.md).

The [key decoder](identity-key.flex) accepts one **unencrypted** DER or
PEM object of at most 65536 bytes. PEM requires matching labels and
canonical padded Base64. Blank lines and horizontal whitespace are
allowed. Trailing fields, additional keys, passphrase headers and
encrypted keys fail the load.

| PEM label | Accepted DER |
| --- | --- |
| `PRIVATE KEY` | PKCS #8 version 0 without attributes. The algorithm must match the leaf. Ed25519 uses the nested 32-byte OCTET STRING from RFC 8410. RSA and EC wrap the structures below. |
| `RSA PRIVATE KEY` | Two-prime PKCS #1 version 0 with all eight positive, minimally encoded integers following the version. |
| `EC PRIVATE KEY` | RFC 5915 version 1 with a 32-byte scalar and explicit named curve prime256v1. A PKCS #8 wrapper may supply the curve. An optional uncompressed public point must match the leaf. |

File loading follows configured symlinks, opens each path once, checks
size, modification and change timestamps around the read and requires
exact EOF. Use trusted configuration paths and directories. Restrict key
file access to the service account. The loader leaves ownership and
permission policy to the deployment.

## Sign the protocol input

`tls_identity_sign(id,scheme,msg,n,out,capacity)` takes the **unhashed**
protocol bytes, including any TLS context or randoms. A null message
pointer is allowed for an empty message. Supply stable, mapped message
and output spans disjoint from each other and the identity. The result is
the actual signature length, or zero with the output unchanged. A
1024-byte output suffices for every supported scheme.

| Leaf | TLS SignatureScheme | Output |
| --- | --- | --- |
| Ed25519 | `0x0807` | 64 bytes, pure Ed25519 |
| P-256 | `0x0403` | DER ECDSA with SHA-256 and RFC 6979 nonces, at most 72 bytes |
| RSA | `0x0804`, `0x0805`, `0x0806` | RSA-PSS with SHA-256, SHA-384 or SHA-512, matching MGF1 and digest-sized random salt |
| RSA, TLS 1.2 only | `0x0401`, `0x0501`, `0x0601` | PKCS #1 v1.5 with SHA-256, SHA-384 or SHA-512 |

The handshake selects the negotiated scheme and excludes PKCS #1 v1.5
in TLS 1.3. The signer enforces the key family. It stages each candidate
privately and [verifies it](verify-key.flex) against the loaded leaf and
original message before copying any bytes to the caller.

Both curve keys are checked by deriving the public key from the secret.
[RSA](identity-rsa.flex) requires an `rsaEncryption` leaf with a
2048–8192-bit modulus and odd exponent from 3 through 4294967295. Each
factor and the CRT coefficient must fit half the modulus byte width
rounded up to a 32-bit digit. The loader matches the modulus and exponent
and checks the product, private exponent range, both CRT exponent values
and congruences, and inverse coefficient. It does not certify primality
or key generation. Signing uses the [shared blinded CRT implementation](../ssh/identity-rsa.flex)
and returns zero if kernel randomness fails. Owned key copies and
temporary workspaces are wiped before release. This does not guarantee
erasure of compiler temporaries, registers, swap or dumps, or establish
machine-level constant-time behavior.

## Reproduce the checks

From the repository root, use a current Flexscript compiler and Python 3
with `cryptography` for the independent [offline peer](../../tests/https-server/identity.py).
The peer creates disposable keys and certificates and needs no network.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
mkdir -p build/https-server/identity
for mode in direct ir; do
    out="build/https-server/identity/$mode"
    "${FLEXSCRIPT:-flexscript}" --native-pipeline "$mode" libs/tls/tests/identity.flex -o "$out-unit"
    "$out-unit"
    "${FLEXSCRIPT:-flexscript}" --native-pipeline "$mode" tests/https-server/identity.flex -o "$out-peer"
    python3 tests/https-server/identity.py "$out-peer"
done
"${FLEXSCRIPT:-flexscript}" verify libs/tls/proofs/identity.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [unit tests](tests/identity.flex) check known signatures, buffer
ownership, failed publication and encoding boundaries. The peer checks
each scheme, damaged private fields, wrong keys, file handling and the
exact chain limits. For checked peer builds, grant `read:0`, `write:1`
and `random` and use `--memory-only`. Withhold `random` and use
`--no-random` to check RSA failure.

The [source contracts](proofs/identity.flex) cover selected bounds,
decoding rules, scheme selection, layouts, encoding steps and rejection
paths. They do not prove the entire parser, key mathematics, compiler
output, operating system, randomness, side channels or TLS protocol.
