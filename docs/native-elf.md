# Native Linux x86-64 executable hardening

The default compiler, the direct emitter, both IR emitters and the native
FIR path write position-independent ELF64 executables directly in Flexscript.
The same protections apply to the self-hosted compiler and the static core.
Recompile existing applications to pick up the new layout. No assembler,
linker, post-processing step or new library is required.

The default ABI is `--native-safety raw`. For native Linux x86-64
Flexscript source, [checked mode](native-safety.md) adds object bounds and
lifetime checks, a shadow stack, checked callbacks and a
[descriptor-based seccomp policy](native-seccomp.md). The
[ARM64 Linux backend](arm64.md) supports the same checked option with its
own page layout, startup code and Linux syscall numbers.

## What Linux loads

Each image is `ET_DYN`. The loader adds a common base to its virtual
addresses. Linux can choose a different base on each execution when ASLR
is enabled. Static executables have no interpreter and no dynamic section.
Some ELF readers call these files shared objects because of the ELF type.

| Region | Alignment | Permissions while user code runs |
| --- | --- | --- |
| File and program headers, immutable loader metadata | First 4 KiB page | Read |
| Startup, function bodies and adapters | Starts at file offset 4096 | Read, execute |
| Dynamic table and global offset table, when present | First page after code | Read after relocation |
| Globals, string literals, buffered I/O state | Next page after code or linkage | Read, write |
| Stack protector word | First page beyond the file | Read after initialization |
| Process stack and ordinary `alloc` mappings | Kernel managed | Read, write |

The three `PT_LOAD` segments have distinct pages even when the code ends
mid-page. Their flags are R, RX and RW. The last segment includes a
zero-filled page beyond the end of the file. The two read-only transitions
in the table happen within this segment. An explicit RW `PT_GNU_STACK`
requests a non-executable stack. The compiler does not generate an RWX
load segment. Numeric immediates remain part of the instruction stream.
Flexscript permits writing to string literals. Each site keeps its own
writable bytes unless the program explicitly selects shared literals.

The [shared image builder](../compiler/backends/native-image.flex) collects
data and references independently of instruction emission. The
[ELF writer](../compiler/backends/elf-x86_64.flex) requests the final pass that
patches each four-byte RIP-relative displacement from the end of its
operand. This also applies to globals, literal pointers, guard references
and indirect calls. No loader writes to the code pages are needed.

Raw programs using `ffi_open` or `ffi_symbol` retain the glibc loader and libc
dependency. Three eager `R_X86_64_GLOB_DAT` relocations supply `dlopen`,
`dlsym` and `__libc_start_main`. The image requests immediate binding with
`DF_BIND_NOW` and `DF_1_NOW`, and sets `DF_1_PIE`. The entire linkage page
is covered by `PT_GNU_RELRO`. The loader seals it before transferring
control to the entry point. User globals and strings start on a separate
page so they remain writable.

## Stack protection and startup requirements

The [startup code](../compiler/native-guard.flex) requests eight bytes
from Linux `getrandom` with flags zero. It retries an interrupted call,
rejects a short read or an all-zero word and uses `mprotect` to make the
guard page read-only. These syscalls must be available to the process,
including in a container or a seccomp policy. The guard is shared by the
process's threads.

Each native frame saves the word at `rbp-8`. Locals and spill slots start
at `rbp-16`. Before returning, generated code compares the saved word with
the sealed value without disturbing the return word. A mismatch or failed
startup check calls `exit_group(127)` and traps if the exit syscall returns.
This also covers the native FFI adapters, C callback trampolines, lowering
wrappers and buffered word I/O helpers.

The VM's JIT has its own frame convention and return sequence. It keeps
its existing RW-to-RX publication step. Bare-metal and other architecture
targets retain their own startup and memory policies.

These are defenses against accidental or malicious corruption. They do
not isolate unrestricted native programs. Raw memory operations can still
read arbitrary process memory, native code can request new mappings and
loaded libraries control their own protection requirements. Stack guards
check a saved word on return and cannot detect every invalid write.

## Reproduce the checks

From the project root, [build the toolchain](bootstrapping.md) and run
the following commands.

```sh
build/tools/test-native-elf build/stage2
build/tools/test-native-guard build/stage2
build/tools/test-proof-elf build/stage2
build/tools/test-upgrade build/stage2
```

The proof runner checks the production roots, runs relocation fixtures and
replays the negative tests. It allows 15 minutes per verifier process by
default. CI sets `FLEXSCRIPT_PROOF_TIMEOUT_MS=3600000` to allow an hour per
process on slower hosts. This leaves the solver budget unchanged.
To run just the production proofs, use

```sh
build/stage2 verify compiler/proofs/all.flex --no-trusted --defer-memory-aliases \
  --circuit-gates=524287 --circuit-words=131072
```

The [ELF runner](../scripts/test-native-elf.flex) independently reads file
headers, checks the kernel auxiliary vector and inspects live mappings via
`/proc/self/maps`. It checks eager symbol binding and builds programs whose
code or writable data ends one byte before, on and one byte after a page
boundary. The code fixtures also force the relocation table to grow.
The [permission probe](../tests/native-elf/probe.flex) forks a child for
each attempted write and disables core dumps in that child. It requires
protected writes to fault and ordinary writes to succeed, even without
access to procfs. Mapping and ASLR checks print explicit skips when the
host prevents observation. The [guard runner](../scripts/test-native-guard.flex)
exercises startup failures and individual frame mismatches in disposable
test executables. The release validator checks the segment layout, dynamic
tags, relocation entries, symbol names, symbol records and SysV hash table.
Signed upgrade tests also check malformed ELF fields and truncated inputs.
See [upgrading from older builds](upgrade.md).

The [proof roots](../compiler/proofs/all.flex) check the production layout
arithmetic, header writes, linkage labels and targets, frame slots, packed
references, signed displacement encoding and release-validator components.
The header proofs use a fixed model buffer with symbolic program lengths.
The checker verifies memory bounds and write footprints in that model.
For any page-aligned load bias with room for the maximum image and guard,
the checker also proves that an arbitrary executable byte and an arbitrary
byte in the writable segment occupy different virtual memory pages.
The [validator proofs](../compiler/proofs/elf-validator.flex) check that
the release reader reconstructs the same writable offset and guard extent
from the executable length and file size. They check both acceptance and
rejection of arbitrary triples of load records against the
[field specification](../compiler/proofs/program-headers.flex) used to
check the writer. The header proofs also pass the emitted type, stack and
RELRO records through the corresponding production readers.

The [relocation proofs](../compiler/proofs/relocation-records.flex) check
table growth and the exact site and symbol stored by each insertion.
For every 64-bit record in a valid layout, they check that the resolver
rejects invalid sites and symbols and returns the specified address for
each valid reference. The [production loop](../compiler/native-relocate.flex)
is checked for termination, bounded record reads and writes confined to
the code buffer. The proof assumes valid input spans and lengths within
the compiler's limits. A separate contract checks the four stored bytes
and the signed displacement range.
The [guard proofs](../compiler/proofs/native-guard.flex) run the production
startup and frame emitters with a bounded byte writer. They decode the
RIP-relative targets and conditional jumps, then check retry, failure and
return paths for symbolic syscall results and guard values.

The [negative tests](../scripts/test-proof-elf.flex) change one field or
instruction at a time in disposable source copies. They require a concrete
counterexample at the expected root for incorrect permissions, partial RELRO,
incorrect binding and linkage, faulty page rounding or guard extent,
rejection of a valid one-page code segment, frame overlap,
incorrect record insertion, table growth or resolution,
out-of-bounds or off-by-one relocations, an inverted startup check and
an incorrect guard slot.

The proofs do not cover the full compiler, all machine instructions, the
loader, kernel behavior, entropy quality or the entire updater. Runtime
tests cover the mapping changes and actual guard behavior separately.
