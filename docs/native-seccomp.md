# Seccomp for checked Linux x86-64 and ARM64 executables

Use `--native-safety checked` when compiling native Flexscript source. The
compiler embeds the grants in the executable. For example, the hello
program on x86-64 only needs permission to write to standard output.

```sh
build/stage2 --native-safety checked --native-allow write:1 \
  examples/hello.flex -o build/hello-checked
build/hello-checked
```

By default the checked program has no input, output, clock, random or
socket grants. Repeat `--native-allow` for each additional permission.
The compiler rejects this option in raw mode.

| Grant | Allowed operations |
| --- | --- |
| `stdio` | Read fd 0 and write fds 1 and 2 |
| `read:N` | `read` on fd N |
| `write:N` | `write` on fd N |
| `socket:N` | Connected socket I/O and the limited controls below on fd N |
| `clock` | `clock_gettime` with `CLOCK_REALTIME` or `CLOCK_MONOTONIC` |
| `random` | `getrandom` with flags 0 or `GRND_NONBLOCK` |

N is a decimal integer from 0 to 2147483647. Leading zeroes are decimal.
Each of the read, write and socket lists holds up to 128 distinct numbers,
including any entries added by `stdio`. Repeated grants are idempotent.

The compiler accepts the same grants for both Linux targets. The
application passes the native syscall number for its target.

| Linux syscall | x86-64 | ARM64 |
| --- | ---: | ---: |
| `read`, `write` | 0, 1 | 63, 64 |
| `sendto`, `recvfrom` | 44, 45 | 206, 207 |
| `shutdown`, `close`, `fcntl` | 48, 3, 72 | 210, 57, 25 |
| Wait for socket readiness | 7 (`poll`) | 73 (`ppoll`) |
| `clock_gettime`, `getrandom` | 228, 318 | 113, 278 |
| `munmap` | 11 | 215 |
| `exit`, `exit_group` | 60, 231 | 93, 94 |

The launching process chooses what each inherited descriptor refers to.
Pass only the intended resources. The kernel checks descriptor numbers
and cannot certify their type, owner or peer. For example, `write:N`
authorizes a write to whatever object the launcher places at N.

## Connected sockets

The launcher must establish the connection before starting the program.
The socket grant permits the following operations.

* `sendto` and `recvfrom` require both address arguments to be zero.
  Send flags may combine `MSG_DONTWAIT` and `MSG_NOSIGNAL`. Receive flags
  may combine `MSG_PEEK`, `MSG_TRUNC`, `MSG_DONTWAIT` and `MSG_WAITALL`.
* `shutdown` accepts modes 0, 1 and 2. `close` closes the granted descriptor.
* `fcntl` accepts exactly `F_GETFL, 0`, `F_SETFL, O_RDWR | O_NONBLOCK`
  and `F_SETFD, FD_CLOEXEC`.
* On x86-64, `poll` permits one entry and a timeout from 0 to 2147483647 milliseconds.
  The filter requires a socket grant and checks the count and timeout.
  Classic BPF cannot dereference a `pollfd`. The single-threaded checked
  wrapper validates the buffer, the descriptor inside it and the
  `POLLIN` / `POLLOUT` event mask before entering the kernel.
* On ARM64 use `syscall(73, pollfd, 1, timeout, 0, 8, 0)`. The wrapper
  checks the same eight-byte `pollfd` and a mandatory 16-byte `timespec`.
  Seconds must be in 0 through 2147483647 and nanoseconds in 0 through
  999999999. Linux may write back the remaining time. The filter requires
  one entry, a null signal mask and a signal-set size of eight bytes.

The socket grant leaves `read` and `write` disabled on that descriptor
unless separately granted. Creating sockets, connecting to new peers,
opening files and duplicating descriptors are denied.

## Startup and enforcement

After guard initialization and runtime metadata setup, startup on
[x86-64](../compiler/seccomp-start.flex) and
[ARM64](../compiler/backends/arm64-checked-start.flex) requests
`PR_SET_NO_NEW_PRIVS` and installs a classic BPF filter through
`seccomp(SECCOMP_SET_MODE_FILTER, 0, &program)`. Either call returning
anything other than zero takes the existing `exit_group(127)` failure
path before guest code runs. The kernel copies the filter during the
call. A subsequent change to the original bytes cannot change the policy.

The [x86-64 filter](../compiler/seccomp-filter.flex) requires
`AUDIT_ARCH_X86_64`. The [ARM64 filter](../compiler/backends/arm64-seccomp.flex)
requires `AUDIT_ARCH_AARCH64`. Both compare the entire 32-bit syscall number
from `seccomp_data`, excluding x32-tagged calls. They check both halves of
every constrained 64-bit argument. Unmatched operations return `-EPERM`.
The unconditional kernel permissions are `exit`, `exit_group`, `munmap`
and the allocator's exact `mmap(0, length, 3, 34, -1, 0)`. This mapping
requests anonymous, private, read/write pages. Its fd argument must be
the full 64-bit value -1. Seccomp sees the requested protection bits.
When relying on non-executable data mappings, launch with Linux
`READ_IMPLIES_EXEC` clear.

The checked wrappers for [x86-64](../compiler/native-safety.flex) and
[ARM64](../compiler/backends/arm64-checked-io.flex) validate the guest
syscall word before Linux truncates it, restrict memory release to a
live allocation of the original size, and translate checked buffers.
Seccomp alone cannot validate pointer lifetimes or impose resource limits.
Apply any required CPU, memory and time limits in the launcher.

## Verification

From the project root, using a compiler that supports checked native output,
run the proof and Linux integration harness.

```sh
build/stage2 scripts/test-proof-native-seccomp.flex -o build/test-proof-native-seccomp
build/test-proof-native-seccomp build/stage2 --report build/native-seccomp-tests.json
```

The host must permit seccomp installation and local Unix socket pairs,
including `sendto`. The [raw probe](../tests/native-seccomp/kernel.flex)
installs filters extracted from checked executables across all four
x86-64 pipelines and tests Linux syscalls without using guest wrappers.
The [runner](../scripts/test-proof-native-seccomp.flex) also interprets
those bytes on synthetic syscall records, including a foreign audit
architecture and x32 numbers. It checks startup failures, grant syntax,
every entry in a maximum-size policy, and 129 policies that cover every
legal length for each descriptor list. Mutations of disposable copies of
the production sources must produce concrete counterexamples. Each verifier
process has 15 minutes by default. `FLEXSCRIPT_PROOF_TIMEOUT_MS` can
increase this wall-time limit without changing the solver budget.

To run just the verifier, use

```sh
build/stage2 verify compiler/proofs/native-seccomp.flex --no-trusted \
  --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [proofs](../compiler/proofs/native-seccomp.flex) decode the production
startup and BPF instruction fields. They check the two failure branches,
individual policy decisions, descriptor jump targets, the comparison
loop's bounds and termination, representative layouts for all four rule
shapes, and the total size calculation. The maximum is 1080 instructions
on x86-64 and 1086 on ARM64. The largest conditional skip is 154.
The [ARM64 proof and guest tests](arm64.md#verification) cover AArch64
startup, the matching audit architecture, syscall IDs and `ppoll`.
The models assume valid writer
buffers and a resolved data target. They leave the complete compiler and
linker, the correspondence of every installed descriptor to the launcher's
intent, and Linux kernel behavior outside their scope.
