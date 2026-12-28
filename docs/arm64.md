# ARM64 Linux backend

`--target linux-arm64` (alias `aarch64`) compiles Flexscript, SetaScript and
validated FIR into a static, position-independent AArch64 Linux executable. The backend
is written in Flexscript and emits machine instructions and ELF headers directly.
Building a program does not invoke an assembler, C compiler, linker or emulator.

Build the compiler using an existing Flexscript compiler, then run a raw
program with QEMU's Linux user emulator.

```sh
mkdir -p build
flexscript compiler/main.flex -o build/flex-arm64
build/flex-arm64 --target linux-arm64 examples/arm64/hello.flex -o build/hello-arm64
qemu-aarch64-static build/hello-arm64
```

`qemu-aarch64` works as well when supplied by the installed QEMU package. The
example prints `Hello from native ARM64 Flexscript!`. No guest Linux image,
ARM64 libc, root filesystem or cross sysroot is needed for this example.
Use [full-system emulation](#verification) for the checked ABI.

## Supported behavior

- Signed 64-bit words, wrapping arithmetic, bitwise operations, masked shifts,
  comparisons, boolean short-circuiting, branches and loops.
- Functions, recursion, imports, globals, writable string literals, up to 4096
  local/parameter slots, and `main()` or `main(argc, argv)`.
- `load8`, `load64`, `store8`, `store64`, unaligned accesses and zero-initialized
  `alloc` mappings. The default raw ABI uses real process addresses.
- Linux ARM64 `syscall`, with the six arguments in x0-x5 and number in x8.
- SetaScript/FIR state and bounds-checked arrays, unbuffered eight-byte
  little-endian `read_word`/`write_word` and explicit `--platform` modules.
- External FIR and generated-source frontends, and compile-time transforms.
  Extension code continues to run in the compiler host's restricted VM.

Integer calls follow AAPCS64. Registers x0-x7 carry the first eight arguments, further
arguments occupy the caller's stack in source order, and x0 carries the return
value. SP remains 16-byte aligned. Generated functions preserve x29/x30 through
a frame record. In checked mode x19 holds the runtime mapping base throughout
the process. Both modes leave x18 and x20-x28 untouched. This is the integer
subset of the ABI. There is no floating-point/vector/aggregate C ABI or
external symbol linker.

Division or remainder by zero and MIN/-1 explicitly trap with `BRK`. Array
indexes outside their declared span also trap. ARM64's hardware `SDIV` would
otherwise silently produce a value for those invalid arithmetic operations.
Word I/O retries interrupted calls and handles partial transfers. EOF or error
before a complete word returns -1, matching the existing native FIR behavior.

## Syscalls and libraries

**Syscall numbers are architecture-specific.** Use `syscall(64, ...)` to write
on ARM64. The compiler does not translate x86-64 syscall IDs or structure layouts.
Use [the ARM64 Linux adapters](../lib/platform/linux-arm64.flex), which provide
read, write, openat-based open, close, seek, munmap, clock_gettime and exit.

The following example writes to standard output.

```flex
import "lib/platform/linux-arm64.flex";
fn main() {
    return arm64_write(1, "hello\n", 6) != 6;
}
```

The existing x86-64 Linux libraries, compiler-host runtime and FlexOS platform
services have not been ported wholesale. [Collie for Android](https://github.com/J45k4/collie/blob/codex/standalone-collie/android/README.md)
now embeds the shared compiler frontend and checked interpreter behind an
Android host adapter, compiling guest source on-device. That does not provide
a standalone ARM64-hosted CLI or a port of every Linux library. The compiler
containing this backend can still rebuild itself on its existing x86-64 host.

`ffi_open` and `ffi_symbol` are rejected, as are buffered word I/O and x86
bare-metal builtins. In raw mode trusted hosts may use `ffi_call`, `ffi_call_i32` and
`ffi_call_u32` with an existing integer/pointer function address. Calls pass six
arguments with AAPCS64. The int variants sign/zero extend the 32-bit result.
This does not enable dynamic library lookup or guest FFI in restricted VMs. User-defined functions with FFI names still
resolve as ordinary functions. This Linux target produces static executables.
The separate [`android-arm64` target](android.md) produces position-independent
objects for shared-library linking and Android APK packaging.

## Checked Linux executables

For Flexscript source, add `--native-safety checked` and grant only the
operations the program needs. Run the output on a Linux ARM64 kernel
that permits seccomp filters.

```sh
build/flex-arm64 --target linux-arm64 --native-safety checked \
  --native-allow write:1 examples/arm64/hello.flex -o build/hello-checked-arm64
```

The [checked ABI](native-safety.md) translates object handles, checks the
complete access width and retires heap IDs after an exact
`syscall(215, handle, size, 0, 0, 0, 0)`. It saves each frame pointer, saved
parent pointer and return PC in a separate shadow stack. A call through
`ffi_call` or either 32-bit variant accepts only a token produced for a
six-argument `native_callback` target. A comparison and a direct branch
select the target. Tokens and handles are ordinary words. A program can
construct a word naming another allowed target or live object.

The [kernel policy](native-seccomp.md) uses ARM64 syscall numbers. The
launcher supplies open files and connected sockets. Waiting for socket
readiness uses `ppoll` with a finite timeout. Startup sets
`PR_SET_NO_NEW_PRIVS` and installs the filter before calling `main`.
If either step fails the process exits with status 127. QEMU user mode
cannot install this filter and the compiler provides no fallback to raw
execution. Android objects, FIR and SetaScript use their existing ABIs.

## Executable layout and startup

The backend emits little-endian ELF64 `ET_DYN`, machine `EM_AARCH64`. Linux
chooses the load bias. Address randomization depends on kernel policy and,
under emulation, the guest address layout selected by QEMU. The executable
has no interpreter, dynamic section or run-time relocations. Some ELF readers
label this form of `ET_DYN` a shared object.

| Mapping | Contents |
|---|---|
| R | ELF and section metadata in the first 64 KiB |
| RX | `.text` at image offset `0x10000`, entry at `0x10010` |
| RW | Writable globals, literals and FIR state at the next 64 KiB boundary |
| RW, then R | A dedicated 64 KiB zero-fill region at the end of the RW load for the process guard |

All three `PT_LOAD` segments have 64 KiB alignment. This keeps the boundaries
separate on 4, 16 and 64 KiB page sizes. `PT_GNU_STACK` requests a
non-executable stack. Anonymous allocations use read/write `mmap` mappings.
Static addresses use PC-relative `ADRP` and `ADD` pairs. `ADRP` always uses
the architectural 4 KiB PC page. Literal addresses retain a distinct IR
operation so numeric constants keep their value even when they resemble
addresses from older executables.

Before calling `main`, startup calls `getrandom(guard,8,0)` and retries
`-EINTR`. It requires exactly eight bytes and a nonzero word, then calls
`mprotect(guard,65536,PROT_READ)`. A short read, empty guard, other error
or failed seal takes the `exit_group(127)` path. A `BRK` follows if the
exit syscall returns. A Linux environment that blocks these startup syscalls
cannot run the executable normally.

Each generated Linux function saves the guard at `x29-8`, immediately below
the frame record. Locals and temporaries start at `x29-16`. Every return
compares the saved word with the sealed word before restoring x29 and x30.
A mismatch uses the same failure behavior. Successful returns preserve x0.
The Android object ABI and the VM JIT have separate startup and frame rules.

These checks detect overwrites that change the saved guard and reach the
return check. In raw mode loads, stores, indirect calls and syscalls remain available.
Code with those capabilities can read the guard or change its protection.
Rebuild existing executables to use the new layout and frame checks.

Local branch displacements are checked. Conditional IR branches use an inverted
short condition around an unconditional branch, supporting functions larger
than the conditional instruction's range. Calls and unconditional branches
currently use the signed 26-bit branch displacement. An oversized displacement
is a compile error. Locals and expression temporaries reside in stack frames.

## Verification

After [building the compiler and tools](bootstrapping.md), run the native
Flexscript suites from the repository root. Each runner accepts one or more compiler paths and an optional
`--report` path.

```sh
build/tools/test-arm64 build/stage2 --report build/arm64-native.json
build/tools/test-arm64-proof build/stage2 --report build/arm64-proof.json
build/tools/test-arm64-checked build/stage2 --report build/arm64-checked.json
build/tools/test-arm64-checked-proof build/stage2 --report build/arm64-checked-proof.json
build/tools/test-arm64-semantics build/stage2 --report build/arm64-semantics.json
```

The native test reads the ELF headers and decodes the emitted address pairs
and return checks independently. It covers page boundaries, FIR state and the
Android object ABI. With `qemu-aarch64` or `qemu-aarch64-static` on PATH it
also checks the loader's auxiliary vector, variation across runs, actual write
faults on metadata, code and both ends of the sealed region, and a corrupted
saved guard. Disposable executable copies exercise startup errors and a
one-shot interrupted syscall. Set `FLEXSCRIPT_QEMU_AARCH64` to select the
emulator. Without QEMU the runner reports an execution skip.

The [ARM64 proof profile](../compiler/proofs/arm64.flex) uses `--no-trusted`.
It checks production layout arithmetic, header stores, relocation encoding
and patch bounds, frame slots, and the startup and return instruction sequences.
For each linked `ADRP` and `ADD` pair it decodes both immediates and checks
the resulting address from the page of the loaded `ADRP` instruction,
including pairs that straddle a 4 KiB boundary.
The guard proofs use a bounded byte writer and model syscall results as
symbolic inputs. The proof runner also requires concrete counterexamples for
deliberate changes to disposable source copies. These are component proofs.
They assume Linux syscall and AArch64 instruction semantics and do not prove
the complete compiler, operating system or quality of the entropy source.

The [checked proof profile](../compiler/proofs/arm64-checked.flex) checks
the memory, shadow stack, callback, startup, I/O and classic BPF encoders.
The [checked test runner](../scripts/test-arm64-checked.flex) independently
decodes the final ELF, the shadow calls and the filter referenced by startup.
It evaluates policy decisions on the host even when QEMU is unavailable.

To run the kernel tests, supply an ARM64 Linux Image with support for the
QEMU `virt` board, initramfs, PL011 console, Unix sockets and seccomp BPF.
Use absolute paths. The emulator defaults to `qemu-system-aarch64` on PATH.

```sh
FLEXSCRIPT_ARM64_KERNEL=/path/to/Image \
FLEXSCRIPT_QEMU_SYSTEM_AARCH64=/path/to/qemu-system-aarch64 \
  build/tools/test-arm64-checked build/stage2 --report build/arm64-guest.json
```

The runner constructs a private initramfs, boots with no network or disk,
and runs [a native init program](../tests/arm64/kernel-init.flex). The guest
reads `AT_PAGESZ` from the Linux auxiliary vector. It checks that data remains
writable and that Linux rejects writes to the ELF headers, instructions and
both ends of the sealed region. It also checks rejected operations, entry
markers, exit statuses, socket and file I/O, startup failures and shadow
record mismatches. A separate raw child installs the extracted filter and
exercises the kernel directly.

A second diskless boot runs both ABIs on the valid [core cases](../tests/cases.json)
and [ARM64 hello](../examples/arm64/hello.flex). The host translates the
x86-64 fixture syscall numbers to ARM64 and uses `openat` for `open`.
The [guest](../tests/arm64/examples-init.flex) compares exit status and
every output byte, accounting for the denied file and close operations in
checked mode. It verifies the file is absent after the checked run.

Without `FLEXSCRIPT_ARM64_KERNEL` the runner reports a guest execution skip.

### Source-to-image checks

The [ARM64 semantics runner](../scripts/test-arm64-semantics.flex) uses the
same 21 pure six-word functions as the [x86-64 suite](native-semantics.md).
The [operator checks](../compiler/proofs/arm64-semantics/operations.flex)
execute the production encoders for 64-bit constants and all 16 binary
operators. The proofs decode the resulting instructions, compare their
effects with the VM and constant folder for arbitrary word operands, and
cover division by zero and signed division overflow.

The separate [memory suite](native-safety.md#source-to-image-memory-checks)
checks loads and stores in both ABIs and validates the checked bounds decision.
The [loop suite](native-semantics.md#induction-over-a-linked-loop) proves a
countdown loop by induction. The [call suite](native-semantics.md#calls-and-inlining)
follows a second `BL` and checks argument registers X0 through X5, both frames
and both returns. All three support the same full-system guest setup.

The expression runner checks each raw and checked image separately. It follows the
linked call from the driver, reads the actual instruction words and generates
a verification problem for the [machine model](../compiler/proofs/arm64-semantics/machine.flex).
The proof checks each reachable instruction group, branch and return. For
every tuple of six word arguments, the result must match the source, the
stack and frame pointer must be restored and the return must reach the
caller's PC. Checked frames must also restore their original shadow depth.
An unsupported instruction, an invalid frame reference or an unverified
proof obligation fails the test.

The expression model uses a bounded frame and a single shadow row at an
arbitrary valid entry depth. The nested call uses two frames and two rows.
The model treats the checked `SDIV` and `MSUB` sequence as signed
remainder with truncation toward zero. It assumes the instruction group
semantics, a valid caller and the Linux mapping contract. It covers the
selected linked functions and their frame helpers. It does not establish
correctness for arbitrary programs or all possible compiler transformations.

Run one example and retain both generated proofs and their ELFs with

```sh
build/tools/test-arm64-semantics --case build/stage2 \
  tests/native-semantics/affine.flex --save-prefix build/affine
```

QEMU user mode can compare the raw programs with the restricted source
interpreter. To execute **both** variants, use the same kernel and emulator
settings as the checked tests. A [native guest init](../tests/arm64/semantic-init.flex)
compares each program's 512 output words with the interpreter vector in an
isolated Linux guest. Only the original programs execute. The negative
controls change the bytes presented to the verifier.

```sh
FLEXSCRIPT_ARM64_KERNEL=/path/to/Image \
FLEXSCRIPT_QEMU_SYSTEM_AARCH64=/path/to/qemu-system-aarch64 \
  build/tools/test-arm64-semantics build/stage2 --report build/arm64-guest-semantics.json
```

### Independent regression tests

For independent arithmetic and calling-convention checks, run the wider
regression suite.

```sh
python3 scripts/test-arm64.py build/flex-arm64 --report build/arm64-tests.json
```

The regression suite requires Python 3, `qemu-aarch64` or `qemu-aarch64-static`, `clang`, and
`ld.lld`. LLVM is used only as an independent ABI test oracle. On Debian/Ubuntu
these tools are available in `qemu-user`, `clang`, and `lld` packages.

Tests include existing language fixtures and invalid-source diagnostics, 5154
full-width arithmetic results checked against Python and the x86-64 backend,
register/stack arguments through 4096 parameters, large frames and long branches,
traps, file I/O, state arrays, word I/O, frontend/platform integration, ELF layout
and deterministic emission. An LLVM-assembled caller replaces the fixture's
`main` body, keeping the generated PIE startup and callee intact. It checks
stack arguments, preserved registers and stack alignment.

The raw Linux suite uses QEMU user mode. The full-system suite has been
exercised with 4, 16 and 64 KiB guest kernels. Physical ARM64 and FlexOS boot
verification remain separate milestones. Android has its own
[object and emulator tests](android.md).

References: [AAPCS64](https://github.com/ARM-software/abi-aa/blob/main/aapcs64/aapcs64.rst),
[QEMU user emulation](https://www.qemu.org/docs/master/user/main.html).
