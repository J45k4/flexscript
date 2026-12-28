# RSA signature verification for X.509 and TLS

[rsa.flex](rsa.flex) verifies public signatures in native Flexscript.
It shares the [SSH RSA public operation](../ssh/hostkey-rsa.flex) and
the [SHA-2 implementations](sha2.flex). Clients need no foreign code,
external program, dynamic loader or system crypto library.

## API

- `crypto_rsa_public_valid(m,mn,e)` returns 1 for an odd, minimally
  encoded 2048–8192-bit modulus and an odd integer exponent from 3 to
  4294967295. Otherwise it returns 0. This checks the wire profile.
  It cannot establish how the key was generated or whether its owner
  is trusted.
- `crypto_rsa_verify(m,mn,e,scheme,msg,n,sig,sn)` returns 1 for a matching
  signature. Unsupported schemes, invalid inputs, allocation failures
  and mismatches return 0.

Pass the modulus as `mn` unsigned big-endian bytes (256–1024). The DER reader removes
any required INTEGER sign octet first. Pass the original `n` message bytes
for hashing and exactly `sn == mn` unsigned big-endian signature bytes,
including any leading zeroes. Lengths are in bytes. Inputs are read-only
and may be unaligned. A null message pointer is valid for an empty message.
The caller supplies readable storage. For nonempty inputs the span checks
reject null, negative and wrapping addresses but cannot verify the extent
of an allocation.

| Hash | PKCS#1 v1.5 | PSS with rsaEncryption key | PSS salt bytes |
| --- | --- | --- | --- |
| SHA-256 | `0x0401` | `0x0804` | 32 |
| SHA-384 | `0x0501` | `0x0805` | 48 |
| SHA-512 | `0x0601` | `0x0806` | 64 |

These are [TLS SignatureScheme values](https://www.rfc-editor.org/rfc/rfc8446#section-4.2.3).
Protocol code chooses an allowed scheme and constructs the signed input.
For X.509 this is the complete DER TBSCertificate. The certificate reader
checks the key type, AlgorithmIdentifier and any PSS parameters. TLS 1.2
signs the client and server randoms followed by the key exchange parameters.
TLS 1.3 requires PSS for RSA CertificateVerify and includes the context
string and transcript hash in the signed input. PKCS#1 v1.5 remains
available for certificate signatures.

## Encoding checks

[RFC 8017 §5.2.2](https://www.rfc-editor.org/rfc/rfc8017#section-5.2.2)
requires the signature representative to be smaller than the modulus.
The shared public operation rejects larger or equal inputs before modular
exponentiation. Its five arrays occupy 2560–10240 bytes. After recovery,
the verifier reuses 268 bytes in the first array while the encoded message
occupies part of the fourth array. Each one-shot SHA-2 call uses a separate
temporary context. This public-input code makes no timing guarantee.

For [PKCS#1 v1.5](https://www.rfc-editor.org/rfc/rfc8017#section-9.2)
the verifier checks `00 01`, the complete `ff` run, a zero separator,
exact DER DigestInfo with explicit NULL parameters and every digest byte.
The SSH implementation supplies the SHA-256 and SHA-512 comparisons.

For [PSS](https://www.rfc-editor.org/rfc/rfc8017#section-9.1.2)
the verifier computes `emBits = modBits - 1`. When the modulus starts
with `01`, the recovered first byte must be zero and the remaining bytes
form the encoding. Otherwise the unused top bits of maskedDB must be zero.
The trailer must be `bc`. MGF1 uses the signature hash and a four-byte
big-endian counter starting at zero. After unmasking DB and clearing its
unused bits, the verifier checks zero padding, a single `01` delimiter
and exactly one digest-length salt. It compares H to the hash of eight
zero bytes followed by the message digest and salt.

## Reproduce the checks

Run from the repository root with a current compiler. The offline peer
driver uses Python `cryptography` with `CertificateBuilder.sign(rsa_padding=...)`
support and `readelf`. It compiles and runs both native pipelines, checks
the binaries for interpreter and dynamic segments and runs them with an
empty `PATH`. Only Python generates ephemeral signing keys.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-flexscript}
python3 tests/https/rsa.py "$compiler"
python3 -B tests/https/rsa-tls13.py "$compiler"
"$compiler" verify libs/tls/proofs/rsa.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [native tests](../tls/tests/rsa.flex) embed six public known answers
from the [NIST RSA test vectors](https://csrc.nist.gov/CSRC/media/Projects/Cryptographic-Algorithm-Validation-Program/documents/dss/186-3rsatestvectors.zip).
They use the first 2048-bit SHA-256, SHA-384 and SHA-512 examples in
`SigGen15_186-3.rsp` and the first passing examples for those hashes in
`SigVerPSS_186-3.rsp`. Tests change every byte of each recovered encoding,
check both padding patterns at all lengths from 64 through 1024, test
input bounds and put read-only inputs next to guard pages on Linux x86-64.
The checked native builds run the same vectors with separate, exactly
sized allocations for the modulus, message and signature.

The [peer driver](../../tests/https/rsa.py) and [native peer](../../tests/https/rsa-peer.flex)
check signed certificate bodies, TLS handshake inputs, empty and 64 KiB
messages, altered inputs, salt lengths and MGF hash selection. Independent
`hashlib` encodings cover all eight modulus bit alignments and partial
and complete final MGF1 blocks. To include an 8192-bit public key and
336 additional published cases, pass the NIST archive above as a local file.

```sh
python3 tests/https/rsa.py "$compiler" --extended /path/to/186-3rsatestvectors.zip
```

The driver checks the archive SHA-256 against
`8405aeb3572a4f98ed4b1a3ccb3f2f49e725462dd28ec4759d6a15d88855d19c`.
It reads only public verification fields from the 2048- and 3072-bit
SHA-256, SHA-384 and SHA-512 groups in SigGen15, SigVer15, SigGenPSS and
SigVerPSS. Published successes using other salt lengths must fail the TLS
profile.

The [TLS 1.3 peer](../../tests/https/rsa-tls13.py) drives the
[native client adapter](../../tests/https/rsa-tls13.flex) over private
pipes. A separate CPython process configures OpenSSL for each of the
three PSS schemes. Its SSL message callback checks which scheme the
server actually wrote in CertificateVerify. A successful exchange also
requires the server to finish the handshake and read client application
data. The test uses a temporary OpenSSL configuration and ephemeral
certificates. It needs no network access or changes to system trust.

The [source contracts](../tls/proofs/rsa.flex) cover key and span rules,
scheme selection, workspace bounds, padding blocks and their coverage,
the exact SHA-384 DigestInfo comparison, PSS leading bits and trailer,
DB layout, MGF1 progress and counter encoding, and construction of the
final PSS hash input. Some memory checks use fixed model addresses with
arbitrary byte contents. Separate [SSH contracts](../ssh/proofs/hostkey.flex)
cover the other DigestInfo tails. Complete modular exponentiation,
hashing, loop composition, allocation, compiler output and end-to-end
certificate or TLS verification remain outside these proofs.
