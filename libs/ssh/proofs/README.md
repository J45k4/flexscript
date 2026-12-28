# What the SSH proofs establish

[all.flex](all.flex) imports the checked source contracts for the
[native SSH library](../README.md). Run from the repository root with a
current Flexscript compiler.

```sh
build/stage2 verify libs/ssh/proofs/all.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
build/stage2 verify tests/ssh/arm64-proof.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
build/stage2 verify libs/git/proofs/ssh.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
build/stage2 verify libs/crypto/proofs/all.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [test runner](../../../tests/ssh/run.sh) also checks that the aggregate
imports every proof file in this directory. The ARM64 adapter has a
separate entry point because it translates system calls for a different
target ABI. [Git over SSH](../../git/proofs/ssh.flex) and the
[crypto library](../../crypto/proofs/README.md), including
[ML-KEM](../../crypto/proofs/mlkem.flex), have separate checks.
`--no-trusted` rejects reliance on external trusted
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
| [Packets](packet.flex) | Clear and protected alignment, padding and payload lengths, frame-size round trip, packet budgets, cipher-specific nonce advancement, sequence updates and rejection at the counter or traffic limit |
| [Key exchange](kex.flex) | Exact supported cipher names, rank selection, strict exchange requirement for ChaCha, initial packet rule, host key and session ID continuity, directional key and IV installation, sequence reset and selected mpint encoding cases |
| [Hybrid exchange](hybrid.flex) | Exact share lengths, work buffer layout, string encoding, algorithm order, host evidence bounds, rejection of an unsuccessful verification result, Ed25519 and P-256 rekey equality, directional compression activation and failed-session getters |
| [Host keys and certificates](hostkey.flex) | Negotiated signature binding, key and signature extents, unsigned mpint rules, principal and validity decisions, and RSA width, mask and digest framing |
| [Compression](compress.flex) | Dictionary ring indices, stored block sizes, overlap copy bounds, bit and byte operations, prefix codes, length and distance ranges |
| [Transport](transport.flex) | Byte, packet and counter thresholds, rekey limit configuration, detection of both input queues and bounds on deferred packets |
| [Authentication](auth.flex) | Role and phase checks, rejection by all three client login calls in a model of the pre-trust state, host trust and login transitions, required decisions for a signed request, distinction between a key query and successful login, exact session-ID prefix |
| [Channels](channel.flex) | Channel lookup for symbolic session states, rejection of I/O and rekey after host verification but before login, window overflow rejection, consumption bounds, ring wrap and split, peer window installation, send permission, packet cap and PTY geometry updates |
| [Host files](hosts.flex) | Scanner bounds and termination, case folding, veto rules, decisions over a symbolic key and record state, selected SHA-1 steps, metadata and read progress |
| [Private keys](keys.flex) | Key format and limits, file policy, output separation, checkints and padding, cost limits, selected Blowfish and bcrypt operations, CTR carry and conditional publication of a seed |
| [User identities](identity.flex) | Prior host trust, passphrase and key bounds, subject and offer sizing, signature and retry decisions, agent allowlists and flags, selected RSA arithmetic and digest framing |
| [Agent](agent.flex) | Deadlines, short transfers, frame and string bounds, Ed25519 envelopes and publication only on a successful decision before expiry |
| [Network](net.flex) | Deadline arithmetic, poll decisions, address layout, decimal octets, DNS header policy, label and compression steps, resource bounds and answer selection |
| [Terminal](terminal.flex) | Capture spans, selected exact copies, saved mode transformations, signal mask, PTY dimensions, poll interests and buffer accounting |
| [SFTP](sftp.flex) | Packet and request IDs, response headers, handle and data bounds, selected status and attribute layouts, prefix and suffix sizes, offset arithmetic, file types, directory entries, path extent and pipeline retries |
| [Forwarding](forward.flex) | Authenticated client eligibility, loopback and originator address handling, buffer accounting, send credit and polling decisions |
| [Configuration](config.flex) | First-value precedence, host policy, batch mode, durations, file and directory policy, identity and certificate slots, include limits and cycles, glob steps, conditional matching and proxy targets |
| [Host enrollment](enroll.flex) | Client phase, fingerprint input and rendering, exact confirmation decisions, staging bounds, file identity and ownership checks |
| [Command line](cli.flex) | Login rejected before trust, batch restrictions, PK_OK length checks, equality of all 70 echoed Ed25519 field bytes, rejection of premature success, command length, listener layout, PTY choice, master selection and status conversion |
| [MFA](mfa.flex) | Authenticated username storage, partial success, prompt and round limits, truncated fields, display filtering and pre-trust denial |
| [Security keys](sk.flex) | Pre-trust refusal, user presence and verification policy, credential and output bounds, method names and Ed25519 signature framing |
| [Multiplexing](multiplex.flex) | Channel and timer layout, occupancy of eight-slot groups, handle range and uniqueness, separation of two channel statuses, pre-login rejection, port limits, probe deadlines and timeout decisions |
| [Persistent tunnels](tunnels.flex) | Listener policy, storage layout, SOCKS5 greeting and request sizes, reply decisions, half-close accounting, poll masks and waiting |
| [Jump hosts](jump.flex) | First-hop eligibility, disjoint descriptor ranges and child reaping prerequisites |
| [Routes](route.flex) | Total hop and nesting limits, index and slot ranges, pre-login refusal and transfer of the selected session out of its previous owner |
| [Connection sharing](control.flex) | Directory policy, socket identity, UID gate, destination authorization, record and stream bounds, PTY dimensions, listener grouping and idle expiry |
| [Sandbox](sandbox.flex) | Worker frame and host evidence boundaries, rejection of a failed proof or pin, login and action order, signing request framing, local files, stream slots, PTY geometry, transfer staging and the download publication decision |
| [ARM64 adapter](../../../tests/ssh/arm64-proof.flex) | Flag conversion, stat layout, timeout conversion and selected networking, filesystem and process syscall mappings |

For example, the login transition takes the result of a verification step
as an input. Its proof requires an exact success flag in the correct role
and phase. The separate decision contract requires a signed request, a
matching user, method and key, and a successful signature check before
returning the authenticated decision. These properties alone cannot tell
whether every caller supplied the correct verification result.

For the CLI's Ed25519 offer, the checker treats the server reply and the
original 70 field bytes as independent inputs. With the PK_OK type and
length fixed, acceptance is equivalent to equality of every echoed byte.
Variable-length security-key offers share the length and decision checks.
The [native CLI tests](../tests/cli.flex) exercise their byte comparison
at every size from 108 through 420, including a changed last byte,
truncation and extra data.

## Independent checks and limits

The [native tests](../tests) exercise actual packets, malformed inputs,
rekeying, full-duplex writes, rejection and reuse, binary streams and
filesystem behavior. The [channel lifecycle tests](../tests/lifecycle.flex)
check output across deferred CLOSE, pending OPEN cleanup, a delayed exit
with active forwarding and probes, and a missing status on a blocked pipe.
The [transcript fixture](../../../tests/ssh/transcript.py)
independently constructs the RFC 4253 / 8731 byte strings using Python's
standard library. It compares the exchange hash, session ID and four
derivations in each role for both classical and hybrid exchanges,
including rekeys, leading zeros and sign guards. The [algorithm
fixture](../../../tests/ssh/algorithms.py) also checks actual negotiation,
compression and rekey against OpenSSH where supported.
[Interoperability tests](../../../tests/ssh/interop.py) use disposable
OpenSSH client and server peers. The [CLI tests](../../../tests/ssh/cli.py)
also exercise an independently authenticated jump, changed keys on each
hop, a live command alongside a listener, sharing, passphrase input and
resumable transfers. The [multi-hop tests](../../../tests/ssh/routes.py)
count gateway and destination logins while commands, shells, transfers
and listeners share the connection. One route requires a P-256 host
certificate and an RSA user certificate. It checks that both connections
keep their own compression and key exchange settings across rekeys,
command execution and a resumed download. The tests also connect through eight
gateways and require a ninth nested hop to fail before the first login.
The [configuration fixture](../../../tests/ssh/config.py)
exercises the full glob retry loop and compares selected resolutions to
`ssh -G`.
The [sandbox fixture](../../../tests/ssh/sandbox.py)
checks actual process restrictions and terminal cleanup. These tests
complement the source checks.

The [crypto contracts](../../crypto/proofs/README.md) describe their own
scope. Neither suite establishes the security of an entire SSH connection.
The complete parser and state-machine composition, cryptographic constructions,
key provisioning, network and filesystem behavior, entropy, OS scheduling,
progress of arbitrary peers, timing, physical erasure, compiler and generated
machine code remain outside the verified claims. The root count includes
shared helpers and cannot measure whole-protocol coverage.
