# Native cryptography for Flexscript

`import "crypto";` loads the [portable implementation](../crypto.flex),
including a [TLS 1.3 client and server](tls13.md) and a bounded
[X.509 verifier](x509.md). Individual modules can be imported separately.
For TLS 1.2 and 1.3 client negotiation and Linux CA discovery, use
[`import "tls";`](../tls/README.md). For HTTP/1.1 and HTTP/2 over that
connection, see [`import "https";`](../https/README.md).
The library targets native Linux x86-64. The algorithms use ordinary
Flexscript, with Linux system calls for memory and entropy. Applications
need no external crypto library, subprocess or runtime data files.

**Experimental in 0.1.0.** This opt-in implementation, including native
TLS and X.509 validation, awaits independent security review. Existing
OpenSSL and Mbed TLS integrations, including production signing and TLS
defaults, are unchanged. See [what is verified](proofs/README.md) before
choosing where to use it.

## Encrypt one message

This [runnable example](examples/seal.flex) generates a fresh key for a
single message, authenticates the header `v1` and checks the decrypted bytes.
The ciphertext has the same length as the input. The tag is separate.

```flex
import "crypto";

fn main() {
    let buf=alloc(80);
    if buf<=0 {return 1;}
    let key=buf;
    let nonce=buf+32;
    let ciphertext=buf+44;
    let tag=buf+49;
    let plain=buf+65;
    let ok=crypto_random(key,32) && crypto_random(nonce,12)
        && crypto_chacha20poly1305_seal(key,nonce,"v1",2,"hello",5,ciphertext,tag)
        && crypto_chacha20poly1305_open(key,nonce,"v1",2,ciphertext,5,tag,plain)
        && crypto_equal(plain,"hello",5);
    crypto_wipe(buf,80);
    return !ok;
}
```

Run from the checkout root with a current compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
build/orbit/flexscript libs/crypto/examples/seal.flex -o /tmp/flex-seal
/tmp/flex-seal
```

**Never reuse a nonce under the same key.** For repeated messages use a
protocol with unique per-direction keys and an incrementing nonce that
cannot repeat after a restart. Keep keys secret. Transmit the nonce, tag
and ciphertext, and ensure both peers use exactly the same associated data.

## Buffer and error rules

* Call `crypto_` entry points. Other names are implementation details.
  A buffer is a native pointer and each length is a byte count. Provide
  readable inputs and writable outputs of at least the documented sizes.
  Pointer arithmetic checks cannot validate actual mappings.
* Unless specified below, functions return 1 on success and 0 on failure.
  Always check the result before using output. A zero-length byte string
  may be passed as `0,0`. Use separate input, output and context storage
  unless a function explicitly permits aliasing.
* The caller owns all buffers, including streamed contexts. Keep buffers
  stable during a call and use one owner per mutable context. There is no
  global key, entropy cache or shared hash state.
* Wipe caller-owned secrets and abandoned contexts. The library wipes its
  scratch allocations before releasing them. Wiping does not guarantee
  erasure of compiler temporaries, registers, copies, swap or crash dumps.
  Fixed-work source code does not establish hardware constant-time behavior.

## Bytes and randomness

[common.flex](common.flex) and [base64.flex](base64.flex) supply the shared
operations. `crypto_random(out,n)` uses blocking Linux `getrandom`, retries
interruptions and short reads, and wipes the requested buffer on OS failure.
There is no pseudorandom fallback. `crypto_equal(a,b,n)` compares all bytes of
valid inputs without an early mismatch exit. `crypto_wipe(p,n)` writes zeros.

`crypto_hex`, `crypto_unhex`, `crypto_base64` and `crypto_unbase64` take
`(input,n,out,capacity)` and return the byte count or −1 on error. No
terminator is appended. Hex output is lowercase. Decoding accepts either
hex case. Base64 uses the padded RFC 4648 alphabet with canonical unused
bits and no whitespace. Allocate `2*n` bytes for hex after checking for
overflow, or use `crypto_base64_size(n)`, which returns −1 for invalid
sizes. Both decoders validate before writing and permit exact in-place use.

## Hashes and extendable output

| Function family | Output bytes | Source |
| --- | --- | --- |
| `crypto_sha256(data,n,out)`, `crypto_sha384(data,n,out)`, `crypto_sha512(data,n,out)` | 32, 48, 64 | [FIPS 180-4](sha2.flex) |
| `crypto_sha3_224`, `crypto_sha3_256`, `crypto_sha3_384`, `crypto_sha3_512` with `(data,n,out)` | 28, 32, 48, 64 | [FIPS 202](sha3.flex) |
| `crypto_shake128(data,n,out,outlen)`, `crypto_shake256(data,n,out,outlen)` | `outlen` | [SHAKE](sha3.flex) |
| `crypto_blake2b(data,n,out,outlen)` | 1–64, chosen at initialization | [RFC 7693](blake2b.flex) |
| `crypto_blake3(data,n,out)`, `crypto_blake3_keyed(key,data,n,out)` | 32, keyed mode takes a 32-byte key | [BLAKE3](blake3.flex) |
| `crypto_blake3_xof`, `crypto_blake3_keyed_xof` | Append `outlen` to the corresponding call | [BLAKE3 XOF](blake3.flex) |
| `crypto_blake3_derive_key(context,cn,material,n,out,outlen)` | `outlen`, use a unique public application context | [BLAKE3 derive_key](blake3.flex) |

SHA-2, SHA-3, SHAKE and BLAKE3 support streaming. For example, allocate
`crypto_sha256_size()` bytes, call `crypto_sha256_init(ctx)`, then
`crypto_sha256_update(ctx,p,n)` for each piece and finish with
`crypto_sha256_final(ctx,out)`. Substitute the corresponding family name
for other hashes. One-shot SHA-2 allows output to overlap its input.

SHAKE and BLAKE3 also support `_squeeze(ctx,out,n)`. Even a zero-length
squeeze ends absorption. Subsequent squeezes continue at the next byte.
Finish SHAKE with `_final(ctx,out,n)` and BLAKE3 with `_final(ctx,out)`
or `_final_xof(ctx,out,n)`. BLAKE3 offers `_init_keyed(ctx,key)` and
`_init_derive_key(ctx,context,cn)`. Successful finalization wipes the context.

## Passwords, MACs and key derivation

For password storage, allocate `crypto_password_size()` bytes, call
`crypto_password_hash(password,n,out,capacity)` and store exactly that many
bytes. Verify with `crypto_password_verify(password,n,record,size)`. The
[password API](password.flex) accepts only its own canonical 97-byte PHC
format, without a trailing NUL. Each hash generates a random 16-byte salt
and uses Argon2id v1.3 with 64 MiB, three passes, four lanes and a 32-byte
tag, per RFC 9106 section 7.4. A stored record cannot increase these costs.
The password limit is 1 MiB. Rate-limit verification and budget for the
memory of concurrent requests.

[Raw Argon2id](argon2id.flex) is available as
`crypto_argon2id(password,pn,salt,sn,memory_kib,passes,lanes,out,outlen)`.
`crypto_argon2id_ext` inserts `secret,kn,ad,an` immediately after `salt,sn`.
Each input is at most 1 MiB and the salt is at least eight bytes. The
implementation processes 1–64 lanes sequentially, with 1–16 passes,
`8*lanes` through 262144 KiB, `memory_kib*passes <= 1048576`, and 4–65536
output bytes. This API returns raw bytes, with costs and salt managed by the
caller. Argon2id uses data-dependent memory access after its initial slices.

The following [KDF functions](kdf.flex) also have `_sha384` and `_sha512` forms.
`d` is 32 for SHA-256, 48 for SHA-384 and 64 for SHA-512. Bound costs before accepting
parameters from untrusted input.

| Call | Output and limits |
| --- | --- |
| `crypto_hmac_sha256(key,kn,msg,n,out)` | Full `d`-byte RFC 2104 tag |
| `crypto_hkdf_extract_sha256(salt,sn,ikm,inlen,out)` | `d`-byte PRK, `0,0` for omitted salt |
| `crypto_hkdf_expand_sha256(prk,pn,info,infolen,out,outlen)` | PRK at least `d` bytes, output 0 through `255*d` |
| `crypto_hkdf_sha256(salt,sn,ikm,inlen,info,infolen,out,outlen)` | RFC 5869 extract and expand, same output limit |
| `crypto_pbkdf2_sha256(password,pn,salt,sn,iterations,out,outlen)` | RFC 8018, positive iterations and 1 through `(2^32−1)*d` bytes |

## Authenticated encryption

Both [ChaCha20-Poly1305](chacha.flex) and [AES-GCM](aes.flex) take a
12-byte nonce and a detached 16-byte tag. Keep the tag separate from every
other buffer. The output may equal the payload pointer exactly. Partial
overlap is rejected. An open authenticates before writing any plaintext.
An authentication failure leaves the destination unchanged, including
in-place ciphertext.

```flex
crypto_chacha20poly1305_seal(key,nonce,aad,an,msg,n,out,tag);
crypto_chacha20poly1305_open(key,nonce,aad,an,cipher,n,tag,out);
crypto_aes_gcm_seal(key,kn,nonce,aad,an,msg,n,out,tag);
crypto_aes_gcm_open(key,kn,nonce,aad,an,cipher,n,tag,out);
```

ChaCha20-Poly1305 takes a 32-byte key and at most `(2^32−1)*64` payload
bytes. AES-GCM takes a 16- or 32-byte key, at most `(2^32−2)*16` payload
bytes and at most `2^61−1` associated bytes. Empty payload and associated
data are supported. `crypto_chacha20_xor(key,nonce,counter,input,n,out)`
is an unauthenticated stream cipher with a 32-bit block counter.
`crypto_poly1305(key,msg,n,tag)` takes a **one-time** 32-byte key.

### Optional AES-NI and PCLMULQDQ

Add `import "crypto/aes-x86.flex";` and use `crypto_aes_gcm_seal_x86`
and `crypto_aes_gcm_open_x86` with the same arguments. The
[x86 backend](aes-x86.flex) checks native lowering, CPUID access, the AES
feature bit and permission to run a temporary code page. The page changes
from writable to executable, with no simultaneous write and execute
permission. A failed capability check selects portable AES. With AES-NI
available, a separate CPUID bit enables carry-less multiplication for GHASH.
An AES-only CPU keeps the portable authenticator. Key expansion,
[bit conversion and reduction](ghash-product.flex) use ordinary Flexscript.
`crypto_aes_gcm_x86_available()` reports current AES-NI availability.
The default import and TLS use the portable path.

## Keys and signatures

| API | Encoding and checks |
| --- | --- |
| [`crypto_x25519_public(secret,out)` and `crypto_x25519(secret,peer,out)`](curve25519-x.flex) | 32 bytes per argument, RFC 7748 scalar clamping and little-endian u. All-zero shared secrets are rejected. |
| [`crypto_mlkem768_keypair(ek,dk)`, `crypto_mlkem768_encaps(ek,ct,ss)`, `crypto_mlkem768_decaps(dk,ct,ss)`](mlkem.md) | FIPS 203 ML-KEM-768. Disjoint 1184-byte encapsulation key, 2400-byte decapsulation key, 1088-byte ciphertext and 32-byte secret. Decapsulation implements implicit rejection. |
| [`crypto_ed25519_public(seed,out)`, `crypto_ed25519_validate(pub)`](curve25519.flex) | 32-byte seed and 32-byte canonical prime-order public key |
| [`crypto_ed25519_sign(seed,msg,n,out)`, `crypto_ed25519_verify(pub,msg,n,sig)`](curve25519.flex) | Pure RFC 8032 Ed25519 over message bytes. 64-byte signature. Both A and R must be canonical, nonidentity prime-order points, and S must be canonical. |
| [`crypto_p256_public(secret,out)`, `crypto_p256_validate(pub)`, `crypto_p256(secret,peer,out)`](p256.flex) | 32-byte big-endian scalar in 1 through order−1. Validated public keys are 64 bytes, x then y, without a prefix. ECDH yields a 32-byte x-coordinate. |
| [`crypto_p256_sign(secret,digest,out)`, `crypto_p256_verify(pub,digest,sig)`](p256.flex) | A 32-byte SHA-256 digest and 64-byte big-endian r followed by s. RFC 6979 signing selects the first valid of four candidates or fails. Verification accepts either high or low s. |
| [`crypto_p384_validate(pub)`, `crypto_p384_verify(pub,digest,sig)`](p384.md) | 96-byte public key, 48-byte digest and 96-byte signature. Integers are unsigned big-endian. |
| [`crypto_p521_validate(pub)`, `crypto_p521_verify(pub,digest,sig)`](p521.md) | 132-byte public key, 64-byte digest and 132-byte signature. Each integer occupies 66 bytes. |
| [`crypto_rsa_public_valid(m,mn,e)`, `crypto_rsa_verify(m,mn,e,scheme,msg,n,sig,sn)`](rsa.md) | Unsigned big-endian 2048–8192-bit modulus and matching signature width. PSS and PKCS #1 v1.5 verification hash the message with the selected SHA-2 algorithm. |

Generate fresh secret inputs with `crypto_random` and check public-key
derivation for success. For P-256 resample out-of-range scalars. Apply the
protocol's KDF to a successfully computed shared secret. Key agreement
alone does not authenticate a peer.

## Run the checks

```sh
FLEXSCRIPT=build/orbit/flexscript tests/crypto/run.sh
INTEROP=1 FLEXSCRIPT=build/orbit/flexscript tests/crypto/run.sh
```

Both commands run the IR and direct native pipelines, force an AES fallback,
run the example and check the [source contracts](proofs/README.md). Native
tests include published vectors, malformed inputs, guard pages and
[independent encryption fixtures](tests/aead-differential.flex).
Both pipelines also run [ML-KEM](tests/mlkem.flex) with checked allocations,
once with randomness enabled and once with it denied. The latter checks
that a failed request for entropy leaves the caller's outputs unchanged.
`INTEROP=1` adds [independent primitive comparisons](tests/interop/primitives.py)
against Python's standard library and local OpenSSL exchanges through
`ssl` and pipes. If the OpenSSL provider offers ML-KEM-768, it also
checks [key and ciphertext interoperability](../../tests/crypto/mlkem.py).
The [ML-KEM guide](mlkem.md) covers the optional NIST vector files.
`PROOFS=0` skips the solver for a fast test pass.
The tests use disposable keys and require no network connection or trust-store
changes.

The [HTTPS proof and test suite](../https/proofs/README.md) covers the
additional SHA-384, P-384, P-521 and RSA verification code.
