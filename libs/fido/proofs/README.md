# Security-key source contracts

From the repository root, run the current compiler with the library path
set. The test runner checks this bundle and the two SSH suites separately.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
build/stage2 verify libs/fido/proofs/all.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
FLEXSCRIPT=build/stage2 tests/fido/run.sh
```

[all.flex](all.flex) imports the following checks on production code.
Some roots are shared imported dependencies. Separate suite totals overlap.

| Proof file | Checked properties |
| --- | --- |
| [hid](hid.flex) | Descriptor item bounds and termination, report layout, continuation sizes, nonce and channel decisions, poll and deadline handling, cancellation and retirement |
| [cbor](cbor.flex) | Writer capacity and failure state, integer widths, selected encode/decode round trips, byte string extents |
| [pin](pin.flex) | Inverse AES steps, single-block CBC chaining, allowed token and PIN sizes, protocol choice, command selection and selected request bytes |
| [rs256](rs256.flex) | Public key profile, selected digit operations, carry bounds, wire offsets and exact padding comparisons |
| [protocol](protocol.flex) | CTAP request and response lengths, allowed COSE shapes, credential extents, UP/UV, registration and backup flags, counter acceptance |
| [webauthn](webauthn.flex) | Distinct ceremony and UV tags, challenge lifetime bounds, one-use slot update, replay rejection and origin decision |
| [approval](approval.flex) | Expiry arithmetic, request consumption even for a rejected response, wrong-size and replay rejection, operation and RP lengths, signed flag policy |
| [sshsig](sshsig.flex) | Git SSHSIG preamble and digest bytes, envelope sizes, pinned key comparison and early armor rejection |

The SSH [MFA proofs](../../ssh/proofs/mfa.flex) check selected trust and
login transitions, partial success, bounded interactive rounds, prompt
fields and display policy. The [SK proofs](../../ssh/proofs/sk.flex)
check identity, file and output bounds, UP/UV requirements, authentication
continuation and signature encoding. The optional hosted FlexOS suite
checks the registry index, policy gate and conditional digest publication.

The contracts use the Flexscript verifier's source model, symbolic words
and explicit readable or writable spans. Some proofs fix representative
buffer addresses or sizes. `--no-trusted` requires the checked call
closures to discharge without trusted external assumptions. This is a
property of the checked roots only. It does not imply that every function
in an imported file was verified.

In particular, these checks leave the full parsers, cryptographic and
protocol compositions, entropy, host configuration, persistence, concurrent
callers, kernel I/O, device firmware, compiler correctness, timing and
physical erasure outside their guarantee. Use [the interoperability
suite](../../../tests/fido/run.sh) to exercise actual native binaries.
It uses independent signatures, a virtual USB peer, Git and loopback
OpenSSH. Physical hardware qualification and independent review remain
separate work.
