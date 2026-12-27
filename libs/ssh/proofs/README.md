# What the SSH proofs establish

[all.flex](all.flex) imports the checked source contracts for the
[native SSH library](../README.md). Run from the repository root with a
current Flexscript compiler.

```sh
build/orbit/flexscript verify libs/ssh/proofs/all.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [test runner](../../../tests/ssh/run.sh) also checks that the aggregate
imports every proof file. `--no-trusted` rejects reliance on external trusted
contracts. [Deferred memory alias checking](../../../proof_checker.md)
changes when constraints are generated. An unresolved query fails the run.

A root is one function with proof obligations. This includes specification
functions and checked helpers imported from the implementation. For each
root the checker follows calls into executable code or uses other checked
contracts. It checks memory accesses, write frames, arithmetic, assertions,
termination and stated postconditions under the root's preconditions.
Some roots place symbolic bytes in fixed, disjoint model buffers. Other
roots quantify over addresses meeting explicit memory requirements.
Those requirements describe caller obligations.

## Checked properties

| Module | Examples of properties checked |
| --- | --- |
| [Wire](wire.flex) | Overflow-safe cursor bounds, sticky failures, 32-bit round trip and length-prefixed field acceptance for every buffer extent through 256 KiB, including short headers |
| [Packets](packet.flex) | Clear and protected alignment, padding and payload lengths, frame-size round trip, packet budgets, big-endian nonce advancement, sequence updates and rejection at the counter or traffic limit |
| [Key exchange](kex.flex) | Strict first-packet rule, optimistic guesses, extra messages, host key and session ID continuity across rekeys, exact directional key and IV installation, sequence reset, leading zero count over 32 bytes and positive mpint encoding for 32 significant bytes with and without a sign guard |
| [Transport](transport.flex) | Byte, packet and counter thresholds, rekey limit configuration, detection of both input queues and bounds on deferred packets |
| [Authentication](auth.flex) | Role and phase checks, rejection by all three client login calls in a model of the pre-trust state, host trust and login transitions, required decisions for a signed request, distinction between a key query and successful login, exact session-ID prefix |
| [Channels](channel.flex) | Channel lookup for symbolic session states, rejection of I/O and rekey after host verification but before login, window overflow rejection, consumption bounds, ring wrap and split, peer window installation, send permission, packet cap and PTY geometry updates |
| [Host files](hosts.flex) | Scanner bounds and termination, case folding, veto rules, decisions over a symbolic key and record state, selected SHA-1 steps, metadata and read progress |
| [Private keys](keys.flex) | Key format and limits, file policy, output separation, checkints and padding, cost limits, selected Blowfish and bcrypt operations, CTR carry and conditional publication of a seed |
| [Agent](agent.flex) | Deadlines, short transfers, frame and string bounds, Ed25519 envelopes and publication only on a successful decision before expiry |
| [Network](net.flex) | Deadline arithmetic, poll decisions, address layout, decimal octets, DNS header policy, label and compression steps, resource bounds and answer selection |
| [Terminal](terminal.flex) | Capture spans, selected exact copies, saved mode transformations, signal mask, PTY dimensions, poll interests and buffer accounting |
| [SFTP](sftp.flex) | Packet size and ID checks, response headers, handle and data bounds, selected status and attribute layouts, transfer request sizes and offset arithmetic |
| [Forwarding](forward.flex) | Authenticated client eligibility, loopback and originator address handling, buffer accounting, send credit and polling decisions |

For example, the login transition takes the result of a verification step
as an input. Its proof requires an exact success flag in the correct role
and phase. The separate decision contract requires a signed request, a
matching user, method and key, and a successful signature check before
returning the authenticated decision. These properties alone cannot tell
whether every caller supplied the correct verification result.

## Independent checks and limits

The [native tests](../tests) exercise actual packets, malformed inputs,
rekeying, full-duplex writes, rejection and reuse, binary streams and
filesystem behavior. The [transcript fixture](../../../tests/ssh/transcript.py)
independently constructs the RFC 4253 / 8731 byte strings using Python's
standard library. It compares the exchange hash, session ID and four
derivations in each role, including rekeys, leading zeros and sign guards.
[Interoperability tests](../../../tests/ssh/interop.py) use disposable
OpenSSH client and server peers. These tests complement the source checks.

The [crypto contracts](../../crypto/proofs/README.md) describe their own
scope. Neither suite establishes the security of an entire SSH connection.
The complete parser and state-machine composition, cryptographic constructions,
key provisioning, network and filesystem behavior, entropy, OS scheduling,
progress of arbitrary peers, timing, physical erasure, compiler and generated
machine code remain outside the verified claims. The root count includes
shared helpers and cannot measure whole-protocol coverage.
