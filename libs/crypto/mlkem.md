# ML-KEM-768

[mlkem.flex](mlkem.flex) implements the ML-KEM-768 parameter set of
[FIPS 203](https://doi.org/10.6028/NIST.FIPS.203) in native Flexscript.
It uses the library's [SHA-3 and SHAKE](sha3.flex) implementation and
[randomness, allocation and wiping](common.flex). The runtime has no
external cryptographic dependency.

```flex
import "crypto/mlkem.flex";
```

| Call | Readable input | Writable output |
| --- | --- | --- |
| `crypto_mlkem768_keypair(ek,dk)` | None | 1184-byte encapsulation key and 2400-byte decapsulation key |
| `crypto_mlkem768_encaps(ek,ct,ss)` | 1184-byte encapsulation key | 1088-byte ciphertext and 32-byte shared secret |
| `crypto_mlkem768_decaps(dk,ct,ss)` | 2400-byte decapsulation key and 1088-byte ciphertext | 32-byte shared secret |

Each call returns `1` on success or `0` on explicit failure with outputs
untouched. All arguments to a call must point to disjoint buffers. The
caller must check exact input lengths before passing native addresses and
provide mapped storage for each complete span. The functions check for
null, negative and overflowing addresses and for overlap. They cannot
infer the size of an allocation from a pointer.

The public functions draw fresh randomness with Linux `getrandom` for
each key pair (64 bytes for `d || z`) and each encapsulation (32 bytes
for `m`). Allocation and entropy errors fail closed. The `cr_mlkem_*`
helpers implement internal algorithm steps and assume private workspaces
and checked inputs. The deterministic forms exist for testing.

## Wire representation and rejection

These are raw FIPS 203 encodings. The public key contains three 384-byte
packed NTT polynomials followed by the 32-byte matrix seed. The expanded
private key is `dkPKE || ek || SHA3-256(ek) || z`, with field sizes 1152,
1184, 32 and 32 bytes. The ciphertext has three 320-byte components of
`u` followed by 128 bytes of `v`.

Encapsulation rejects any packed public coefficient at least 3329.
Decapsulation checks the embedded public key hash and also rejects
noncanonical coefficients in either packed key vector. These checks do
not authenticate the key or establish that a supplied key pair matches.

**A ciphertext mismatch still returns `1`.** Decapsulation recovers the
message, derives the candidate secret, computes `SHAKE256(z || ct, 32)`,
and re-encrypts. It accumulates differences across all 1088 bytes and
uses a word mask to select the fallback on a mismatch. A protocol must
authenticate its exchange before using the resulting session. An SSH
caller is responsible for combining the ML-KEM and X25519 secrets and
verifying the SSH exchange signature.

## Implementation and limits

[Polynomial arithmetic](mlkem-poly.flex) uses ordinary residues modulo
3329. Each operation generates public NTT factors from 17 and samples
one matrix entry at a time from the continuing SHAKE128 stream. Sampling
branches only on the public matrix data. Both noise parameters are 2.
Reduction and compression use a fixed multiply and shift. For
`0 <= x < 2^25`, `20642679 * 3329 = 2^36 + 1655` bounds the excess in
the quotient by less than `1/3329`. This yields the exact floor and
covers the maximum input `2 * 3328^2 + 3328` to a pair multiply-add.

The module wipes its single private allocation before releasing it on
every exit path after allocation. Key generation uses 15,264 bytes,
encapsulation 13,984 bytes and decapsulation 14,016 bytes. Wipe the
caller-owned private key and secrets with `crypto_wipe` after use.
The source avoids secret-indexed tables and secret-dependent division.
These checks do not establish machine-level constant time, physical
erasure, register or stack clearing, or FIPS module validation.

## Reproduce the checks

Run from the repository root with a current compiler. The offline
[native tests](tests/mlkem.flex) include NIST ACVP group 2 case 26 from
each of the two vector sets linked below. They compare full-key and
ciphertext SHA3-256 digests and raw shared secrets. They also check
all 25-bit reduction inputs, all compression and decompression values,
an independent schoolbook polynomial product, a mismatch at each
ciphertext byte, explicit failures, and randomized exchanges against
both ends of guarded pages. In checked mode the same test uses exact
object sizes. With no random grant it checks that entropy failure leaves
outputs unchanged and that decapsulation still works.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
mkdir -p build/crypto
set -e
for pipeline in ir direct; do
    "$compiler" --native-pipeline "$pipeline" libs/crypto/tests/mlkem.flex \
        -o "build/crypto/mlkem-$pipeline"
    "build/crypto/mlkem-$pipeline"
    "$compiler" --native-pipeline "$pipeline" --native-safety checked --native-allow random \
        libs/crypto/tests/mlkem.flex -o "build/crypto/mlkem-checked-$pipeline"
    "build/crypto/mlkem-checked-$pipeline" --checked-objects
    "$compiler" --native-pipeline "$pipeline" --native-safety checked \
        libs/crypto/tests/mlkem.flex -o "build/crypto/mlkem-denied-$pipeline"
    "build/crypto/mlkem-denied-$pipeline" --denied-random
done
"$compiler" verify libs/crypto/proofs/mlkem.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [source contracts](proofs/mlkem.flex) cover butterfly addition and
subtraction, reduction bounds, decompression rounding, the message-bit
threshold, packed pairs and their modulus check, noise sampling per
nibble, NTT index reversal, buffer separation, a 32-byte comparison step
and all four words of the selected key at fixed model addresses. These
are local properties. The complete KEM and the entropy source remain
outside the proof.

The optional [interoperability runner](../../tests/crypto/mlkem.py) uses
Python's standard library and an OpenSSL CLI with ML-KEM-768, `hexseed`
and `hexikme` support (tested with OpenSSL 4.1.1). It checks both native
pipelines, exchanges in both directions, expanded private-key import,
deterministic outputs and rejection secrets.

```sh
python3 tests/crypto/mlkem.py "$compiler"
```

To compare every output byte for the published cases, save NIST's
[keyGen](https://raw.githubusercontent.com/usnistgov/ACVP-Server/master/gen-val/json-files/ML-KEM-keyGen-FIPS203/internalProjection.json)
and [encapDecap](https://raw.githubusercontent.com/usnistgov/ACVP-Server/master/gen-val/json-files/ML-KEM-encapDecap-FIPS203/internalProjection.json)
files as `keygen.json` and `encapDecap.json`. Both files use vector set
42. The runner checks 25 key pairs, 25 encapsulations, 10 decapsulations
and 10 checks of each key type per pipeline.

```sh
python3 tests/crypto/mlkem.py "$compiler" --acvp keygen.json encapDecap.json
```

| Source | SHA-256 of tested file |
| --- | --- |
| keyGen | `1708c2d54d17a53577cd56694c002ef7a6687baaf05d567a077fee770a56d713` |
| encapDecap | `42d4cf0816c9998fd43259ffd28773944be096a94dff2140346fa3f6de75f055` |
