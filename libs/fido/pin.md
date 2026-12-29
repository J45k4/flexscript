# CTAP2 PIN authorization

[The clientPIN implementation](pin.flex) authorizes one credential creation
or assertion with an existing PIN. It follows [CTAP 2.1, section 6.5](https://fidoalliance.org/specs/fido-v2.1-ps-20210615/fido-client-to-authenticator-protocol-v2.1-ps-20210615.html#authenticatorClientPIN).
Use the [credential](credential.flex) and [assertion](assertion.flex) APIs
for complete operations. They supply the client data hash and consume the
authorization parameter as part of the same request.

## Calling convention

`fido_pin_auth(dev,rp,pin,pin_n,permission,client_hash32,out32)` returns
the selected protocol, or zero on failure. Supply a live device, the
NUL-terminated RP ID, the PIN and its exact byte count, and a 32-byte
client data hash. Permission 1 requests `makeCredential` and 2 requests
`getAssertion`. Combinations and other permissions are rejected.

* Supply NFC-normalized UTF-8. The caller handles normalization and
  user-visible character counting. The library checks for at least four
  Unicode code points, at most 63 bytes, valid UTF-8 and no trailing NUL.
  It hashes exactly `pin_n` bytes. Exclude any string terminator.
* Use separate writable storage of 32 bytes for `out32`. On success, use
  exactly the first `16 * protocol` bytes as `pinUvAuthParam`. Protocol 1
  clears the unused half. Failure leaves the caller's output unchanged.
* Keep buffers stable and serialize calls on the device. Wipe the PIN
  and output after use. This module wipes and frees its own workspace on
  every exit, including errors. This cannot guarantee erasure of compiler
  temporaries, registers, swap or crash dumps.

**A wrong PIN can consume a device retry.** One call checks GetInfo, prefers
protocol 2 when available and sends at most one `getKeyAgreement` and one
token request. A failed operation stops immediately. The implementation
never sets or changes a PIN, retries an attempt, switches to a weaker
protocol on error or caches a token. If `pinUvAuthToken` is advertised it
requests just the selected permission bound to the RP with subcommand 9.
The older `getPinToken` subcommand 5 has no permission or RP fields and
grants both credential permissions by default.

## What goes on the wire

The client uses a fresh P-256 scalar per exchange and checks the peer's
COSE EC2 key, curve, algorithm, coordinate lengths and point membership.
It encrypts the first 16 bytes of SHA-256(PIN) without padding. A failed
random draw or invalid scalar aborts the exchange.

| Property | Protocol 1 | Protocol 2 |
| --- | --- | --- |
| AES-256 key from shared x-coordinate Z | SHA-256(Z) | HKDF-SHA-256 of Z, 32 zero salt bytes, info `CTAP2 AES key`, 32 output bytes |
| CBC IV | Implicit all-zero block | Fresh 16-byte IV prefixed to each ciphertext |
| Accepted encrypted token size | 16 or 32 bytes | 48 bytes including IV |
| HMAC-SHA-256 of the client data hash | First 16 bytes | All 32 bytes |

Both protocols key the final HMAC with the **decrypted token**. These
commands only need the AES portion of the protocol 2 shared secret, so
the separate shared HMAC key is never derived. [CBC helpers](pin-crypto.flex)
are internal and limited to these messages. The token ciphertext has no
independent authentication tag. Key agreement alone provides no proof of
authenticator identity. Use a trusted device and check the final operation
and its user-verification flag.

## Offline checks

Run from the checkout root with a current compiler.

```sh
for pipeline in direct ir; do
    build/stage2 --native-pipeline "$pipeline" libs/fido/tests/pin.flex -o build/fido-pin-test &&
        build/fido-pin-test || exit 1
done
build/stage2 verify libs/fido/proofs/pin.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [native tests](tests/pin.flex) include NIST SP 800-38A F.2.6,
independent ECDH, KDF, CBC and HMAC fixtures, canonical requests across
both permissions and every supported mask, malformed inputs and guard
pages immediately after the input, output and AES schedule. Run
`python3 tests/fido/pin-reference.py` with Python `cryptography` installed
to [regenerate the reference values](../../tests/fido/pin-reference.py).

The [source contracts](proofs/pin.flex) cover packed inverse AES steps,
all 256 S-box values in groups of eight, CBC chaining, permitted token
sizes, MAC publication, PIN byte bounds and trailing NUL rejection,
protocol and command selection, COSE metadata,
the entire key request and the first five bytes of the token request.
They leave the complete cryptographic constructions, transport sequence,
randomness, side channels and hardware behavior outside the proof.
