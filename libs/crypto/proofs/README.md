# What the crypto proofs establish

[all.flex](all.flex) imports the handwritten proof roots once. A root is one
checked function, specification helper or lemma. Its preconditions describe
the allowed inputs. The checker verifies the explicit assertions and
postconditions, modeled arithmetic and memory safety, and the declared
read and write regions. It follows calls to the library bodies or uses
contracts that are checked separately in the same run.

Run from the repository root with a current compiler.

```sh
build/orbit/flexscript verify libs/crypto/proofs/all.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

`--no-trusted` rejects proofs that rely on external trusted contracts.
The full Keccak round needs a larger symbolic circuit than the default.
[Deferred alias checking](../../../proof_checker.md) changes when alias
constraints are generated. An unresolved query still fails the run. The
[runner](../../../tests/crypto/run.sh) checks that the aggregate imports
every proof module and generates additional Flexscript contracts for each
short copy length from 16 through 64 and each comparison length from 16
through 32. Each contract checks arbitrary bytes at two fixed, disjoint
model addresses. This specialization keeps the alias queries small. To
include these checks and run both native pipelines, use
`FLEXSCRIPT=build/orbit/flexscript tests/crypto/run.sh`.

## Checked properties

| Source contracts | Scope |
| --- | --- |
| [Common](common.flex) | Exact public comparison and wipe results at 16, 32 and 64 bytes, a disjoint 16-byte copy, entropy request sizes and progress for arbitrary syscall results, the difference accumulator, rotation inverses, endian round trips, span and overlap decisions, hex digits |
| [Base64](base64.flex) | Alphabet and inverse, accepted characters, canonical tail bits and the encoder/decoder round trip including padding for every one-, two- and three-byte group |
| [SHA-2](sha2.flex) | Choice, majority, rotations, SHA-256 and SHA-512 round terms, schedule expansion, ring indices, byte counts, padding and length encoding |
| [SHA-3](sha3.flex) and [Keccak](keccak.flex) | All 25 output lanes of **one** Keccak-f[1600] round for any input state and round constant, its memory frame, the checked row contract, suffix placement and selected streaming-state bounds |
| [BLAKE3](blake3.flex) | The G function, parent words, chunk lengths, flags, header and counter limits |
| [HMAC and KDFs](kdf.flex) | HMAC pad transformation, block counters, output bounds, PBKDF2 XOR, workspace and separation checks |
| [Argon2id indexing](argon2id.flex) and [rounds](argon2id-rounds.flex) | Cost and input limits, digest sizing, block and reference indices, BLAKE2b initialization, message schedule and G, BlaMka G |
| [Password records](password.flex) | Exact Argon2id prefix and record size. At three fixed model addresses, every field byte, header comparison, separator and restored Base64 padding for arbitrary record, header and field contents |
| [ChaCha20 and Poly1305](chacha.flex) and [double round](chacha-double.flex) | Quarter round for each column and diagonal, all 16 output words of one double round at a fixed model address with arbitrary state, payload counters, AEAD range checks, clamp, block decoding with an identity multiplier, limb bounds, reduction and tag arithmetic |
| [AES and GCM](aes.flex) | Packed field multiply and square, affine step, ShiftRows, MixColumns, individual GHASH steps, length and counter rules, IV construction, full-block XOR and separation checks |
| [GHASH product](ghash-product.flex) | Bit ordering, the polynomial reduction of any 256-bit product against an independent single-bit recurrence and the store frame |
| [X25519 and Ed25519](curve25519.flex) | Swap and clamp, bit indexing, unpacking, all-zero detection, selected carry and scalar steps, canonical y and S checks, order encoding |
| [ML-KEM-768](mlkem.flex) | Selected modular arithmetic, coefficient packing and decoding, noise and transform indices, rejection accumulation, 32-byte secret selection and separation of the caller's buffers |
| [P-256](p256.flex) | Digit carries and borrows, selected reduction steps, modulus setup, integer encoding, scalar windows, masked selection and first-valid candidate rule |
| [X.509](x509.flex) | DER lengths and integer syntax, ECDSA scalar syntax, algorithm allowlist, time window, name folding, usage and selected constraints. See [specific bounds](../x509.md#reproduce-the-checks). |
| [TLS 1.3](tls13.flex) | Handshake dispatch, record header and size bounds, message length serialization, partial takes, record nonce construction, sequence and sending policy, key update threshold and output-drain bookkeeping |

The Keccak proof computes the reference values in destination coordinates
from a symbolic input snapshot, then checks the implemented lane permutation
and writes. For the public fixed-size comparison and wipe proofs, inputs
are arbitrary bytes at valid native addresses, including unaligned or
overlapping comparison ranges. These statements have a wider input domain
than a list of example messages. The variable-length outer loops are
exercised separately by native tests.

## How to interpret a passing run

The contracts cover the properties above under their stated preconditions.
They leave open the complete hash, tree, curve and AEAD constructions,
password hashing and verification calls, certificate path and TLS state-machine
composition, OS entropy and allocation behavior, compiler correctness, emitted
AES-NI and PCLMULQDQ instructions, physical erasure, timing and side channels.
The root count includes helpers and length-specific contracts. It cannot
tell you how many algorithms are fully verified.

The [tests](../tests) check the assembled algorithms against known answers,
independent reference fixtures, rejected inputs and boundary cases. The
[buffer tests](../tests/buffers.flex) put inaccessible pages immediately
after caller buffers to exercise the exact native access boundaries. On
supported hardware the [product tests](../tests/ghash.flex) check each
pair of one-bit operands and compare 1024 whole GHASH blocks against
the portable implementation. The [AEAD tests](../tests/aead-differential.flex)
check a digest of all ciphertexts and tags in a 512-case corpus for each
algorithm and key length, and open each message in place. The independent
[fixture generator](../../../tests/crypto/aead-reference.py) uses Python
cryptography only to regenerate the reference digests. The
[primitive comparisons](../tests/interop/primitives.py) generate reproducible
binary messages, keys and salts and compare all returned bytes with Python's
standard library on both compiler pipelines. The
[RFC 8448 trace](../tests/tls13-trace.flex) exercises exact TLS transcript,
secret and wire bytes. The [OpenSSL peer test](../tests/interop/tls13.py)
performs full handshakes with independently implemented TLS endpoints and
checks application data, key updates and closure. These checks complement
the contracts. They cannot establish that the full library is secure.
