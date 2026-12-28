# Checked native Flexscript

Use `--native-safety checked` to compile a single-threaded Flexscript program
for [Linux x86-64](native-elf.md) or [Linux ARM64](arm64.md). The compiler
adds object bounds and lifetime checks, a software shadow stack, restricted
callbacks and a kernel syscall filter. It emits a static PIE that needs no
runtime library, dynamic loader or helper process. The default
`--native-safety raw` preserves the usual native ABI.

## Run a program

Start with [hello on x86-64](../examples/hello.flex). A checked program has no I/O
permissions by default. This build can write only to descriptor 1.

```sh
build/stage2 --native-safety checked --native-allow write:1 \
  examples/hello.flex -o build/hello-checked
build/hello-checked
```

For ARM64, use the [ARM64 example](../examples/arm64/hello.flex) and run
the result on a Linux ARM64 kernel with seccomp support. QEMU user mode
cannot install its filter. See [the full-system test](arm64.md#verification)
to exercise it on an x86-64 host.

```sh
build/stage2 --target linux-arm64 --native-safety checked --native-allow write:1 \
  examples/arm64/hello.flex -o build/hello-checked-arm64
```

In [checked-copy](../examples/checked-copy.flex), the shell opens one file
on descriptor 3. The compiled x86-64 program reads it in chunks and writes the
bytes to standard output. It cannot open paths itself.

```sh
build/stage2 --native-safety checked --native-allow read:3 --native-allow write:1 \
  examples/checked-copy.flex -o build/checked-copy
build/checked-copy 3<flexscript.md > build/copy.md
cmp flexscript.md build/copy.md
```

For networking, the launcher supplies an already connected descriptor.
The [x86-64 SSH fixture](../tests/native-safety/ssh.flex) uses `socket:N`, `clock`
and `random`. Its two processes authenticate, rekey and exchange a command,
output, stderr and exit status over a private Unix socket pair. The socket
grant covers the connected transport. Programs that perform name resolution,
open key files or connect to a server themselves require a different launcher
or the raw ABI.

The [host verification tests](../libs/ssh/tests/hosts.flex) can check
in-memory host records, names and public keys with no I/O grants. The
`--checked-objects` case places inputs at allocation boundaries. The default
raw test uses `mprotect` to create guard pages, which the checked policy denies.
The [crypto buffer tests](../libs/crypto/tests/buffers.flex) use the same
option for unaligned inputs, partial blocks, contexts, keys and output buffers.
The SSH test checks that the public key stays intact. The crypto test checks
all 171 bytes of its input buffer after the operations finish.

```sh
build/stage2 --native-safety checked libs/ssh/tests/hosts.flex -o build/hosts-checked
build/hosts-checked --checked-objects
FLEXSCRIPT_LIB="$PWD/libs" build/stage2 --native-safety checked \
  libs/crypto/tests/buffers.flex -o build/buffers-checked
build/buffers-checked --checked-objects
```

Repeat `--native-allow` for each permission. The [seccomp policy](native-seccomp.md)
lists the supported operations and describes what the launcher must enforce.
Startup needs Linux `getrandom`, `mprotect`, anonymous `mmap`,
`prctl(PR_SET_NO_NEW_PRIVS)` and `seccomp`. A successful startup installs
the filter before calling user code. The program cannot opt out at runtime.

## Memory

The compiler emits checks for `load8`, `load64`, `store8`, `store64` and
buffers passed to supported syscalls. A pointer is a positive 64-bit word
with an object ID above a 40-bit byte offset. Adding an offset within an
object works as usual. The private directory holds each object's native
base, byte length and kind. Translation checks that the ID was issued,
the object is live and the whole access fits. It subtracts the offset
before comparing the unsigned width, so a wrapping sum cannot grant access.

| Object | Usable bytes | Release |
| --- | --- | --- |
| `alloc(n)` | Exactly `n` zero-initialized bytes, including any bytes that cross a page boundary | `munmap` with the original handle and byte count |
| String literal | All source bytes including embedded zeroes, plus one final NUL | Process lifetime |
| `argv` | `8 * (argc + 1)` bytes, including the null sentinel | Process lifetime |
| Argument string | Its bytes and final NUL | Process lifetime |

Use `syscall(11, p, n, 0, 0, 0, 0)` on x86-64 and
`syscall(215, p, n, 0, 0, 0, 0)` on ARM64 to release an allocation.
Unaligned word operations are supported. A store returns the full source
word, including for `store8`. Literal sites remain writable. On the x86-64
IR pipelines, `--native-literals shared` lets identical literals share a
single handle. Environment entries and the Linux auxiliary vector lie
outside the argument vector.

Allocation accepts 1 through 4,294,967,295 bytes. Invalid sizes return
`-EINVAL` (−22). Kernel allocation errors are returned as negative errno
values. Always check for a positive result before use. Successful release
clears the directory entry. IDs are never reissued, even if Linux recycles
an address. A process has 4,194,303 IDs for its entire lifetime, including
literal sites and arguments. Exhaustion during guest allocation returns
`-ENOMEM` (−12). The directory and shadow records reserve 66 MiB of
anonymous virtual address space. Linux normally backs pages as they are
touched.

## Calls and failure behavior

Every generated Flexscript frame and checked callback adapter saves its
frame address, caller's frame pointer and return PC in a separate stack.
The return path compares all three before restoring the caller. The usual
sealed stack guard remains active. The shadow stack holds 65,536 frames.
The operating system's stack limit can be reached sooner, especially for
functions with many locals.

`native_callback(f)` requires a six-word Flexscript function. It yields an
integer token for the program's own `ffi_call`, `ffi_call_i32` and
`ffi_call_u32`. The dispatcher compares the entire token and branches
directly to a statically resolved target. No guest word serves as a machine
instruction address. Checked builds reject dynamic `ffi_open` and
`ffi_symbol` calls even in unused functions.

| Event | Program behavior |
| --- | --- |
| Missing grant, unknown syscall or disallowed scalar argument | Return `-EPERM` (−1) |
| Invalid pointer, overrun, use after release, mismatched release or failed `munmap` | Exit the process group with status 127 |
| Unknown callback, shadow stack mismatch or overflow, failed guard or startup check | Exit the process group with status 127 |
| Allowed read, write or socket operation | Return the Linux result, including short transfers and negative errors |

Zero-length read, write, send, receive and random requests pass a null
buffer to Linux. Their other arguments still have to be permitted.

## Scope

* The switch applies to native Flexscript source. On Linux x86-64 the
  `ir` and `registers` options select the same backend. `legacy-ir` and
  `direct` also support the checked ABI. Linux ARM64 uses its own backend
  with `--target linux-arm64` or `--target aarch64`. Other targets, other
  frontends and buffered word I/O are rejected.
* Checked builds select [reference lowering](lowering.md). Explicit hardware
  lowering is rejected. Code that depends on native memory addresses, direct
  machine calls, threads, custom mappings or dynamic FFI needs adaptation.
* Flexscript words are untyped integers. A program can construct a handle
  naming a different live object or a token naming another permitted
  callback. The checks apply to the ID and offset presented at use. They
  cannot establish pointer provenance or isolate mutually distrusting parts
  of one program.
* The compiler, launcher, generated runtime and kernel are trusted. A
  descriptor number conveys whatever resource the launcher placed there.
  The runtime provides no CPU deadline, memory quota or protection against
  inherited unsafe resources. The compiler's own imports and transforms
  are outside the executable's filter. Use an isolated build environment
  for untrusted source and apply resource limits at launch.
* These are software checks. The runtime helpers use ordinary native calls.
  No hardware shadow stack or whole-compiler security proof is assumed.

## Verification

After [building the tools](bootstrapping.md), run the suites from the
repository root. The Linux tests need permission to install seccomp and
use a local Unix socket pair.

```sh
build/tools/test-native-safety build/stage2
build/tools/test-proof-native-safety build/stage2
build/tools/test-proof-native-memory build/stage2
build/tools/test-proof-native-loops build/stage2
build/tools/test-proof-native-calls build/stage2
build/tools/test-proof-native-seccomp build/stage2
build/tools/test-proof-native-semantics build/stage2
build/tools/test-proof-native-semantics --checked build/stage2
build/tools/test-arm64-checked build/stage2
build/tools/test-arm64-checked-proof build/stage2
build/tools/test-arm64-semantics build/stage2
```

The [x86-64 ABI proofs](../compiler/proofs/native-safety.flex) run the
[production encoders](../compiler/native-safety-core.flex) with a bounded
byte writer and resolved state symbols. They check the instruction fields,
branch and call targets, object ID and range arithmetic, allocation and
release conditions, shadow record offsets and callback decisions.
The [startup proofs](../compiler/proofs/native-safety-init.flex) cover
the metadata reserve, literal records and argument walk. The
[I/O proofs](../compiler/proofs/native-safety-io.flex) check descriptor
comparisons, connected socket flags, the poll record, null and translated
buffers, clock size and random request routing. One
proof composes allocation, release and reallocation at the same native
address. The [runner](../scripts/test-proof-native-safety.flex) requires
concrete replays of deliberate changes to disposable source copies.

The [ARM64 profile](../compiler/proofs/arm64-checked.flex) checks the AArch64
encoders for the same object and callback representation, shadow records,
startup, buffer handling and policy rules. It also checks the two distinct
memory spans passed to `ppoll`. Both Linux targets share a
[classic BPF decoder](../compiler/proofs/seccomp-words.flex). The
[ARM64 runner](../scripts/test-arm64-checked.flex) can boot an isolated
Linux guest to check the assembled programs and extracted kernel filter.

The proofs model the indicated instruction effects and kernel results.
They assume zeroed anonymous mappings, valid mapping extents and the
specified Linux entry stack, including NUL-terminated arguments.
They do not model every compiler path or the OS. The
[execution tests](../scripts/test-native-safety.flex) also exercise real
linked images, including startup, denied calls, argument boundaries,
allocation exhaustion, invalid returns and descriptor handling.
See the [x86-64](native-semantics.md) and [ARM64](arm64.md#source-to-image-checks)
semantic suites for the subset checked from source through final ELF instructions.
The [loop suite](native-semantics.md#induction-over-a-linked-loop) also checks
one counted loop, including its back edge and termination, on both targets.
The [call suite](native-semantics.md#calls-and-inlining) checks a six-argument
call, the value kept live by its caller and the optimized inlined form.

### Source-to-image memory checks

The [memory runner](../scripts/test-proof-native-memory.flex) compiles
four six-argument functions, each performing one `load8`, `load64`,
`store8` or `store64`. It validates raw and checked images for all three
x86-64 pipelines and ARM64, for a total of 32 linked images. Each proof
executes the original source and models the machine instructions on
separate copies of a symbolic word with two neighboring bytes. It compares
the whole result, all ten observed bytes, the return address and the restored
frame. In particular a byte store must return its full input word and leave
the upper seven bytes intact.

For checked images the [model](../compiler/proofs/linked-memory/objects.flex)
represents a window at any valid offset of an issued live object. An additional
theorem reads the access width, bounds helper and failure target from the
linked image. It checks the permission decision for **every** 64-bit handle,
the next ID, a base and the length/tag word, assuming entry zero has a null
base. The range proof includes null, retired and unissued handles. It does
not assume the access fits. For raw images the caller must supply a valid
address. The proofs assume disjoint object, stack and runtime state and
the instruction semantics in the [x86-64](../compiler/proofs/linked-memory/x86.flex)
and [ARM64](../compiler/proofs/linked-memory/arm64.flex) decoders.

The [execution fixture](../tests/native-safety/words.flex) also compares
256 pairs of return values and resulting memory words per image against
the restricted interpreter. It checks the neighboring bytes during each
execution. Set `FLEXSCRIPT_ARM64_KERNEL` as in the
[ARM64 instructions](arm64.md#verification) to execute both ARM64 variants.
Without a guest kernel, the proofs still run and QEMU user mode can execute
the raw ARM64 programs. Eight controls alter only the verifier's input bytes
and require concrete failure replays. These include a one-byte bounds check
for an eight-byte load and a partial store that leaves the return value unchanged.

An independent arithmetic oracle can also exercise all four checked x86-64
pipeline selections with IR optimization on and off.

```sh
FLEX_COMPILER=build/stage2 python3 scripts/test-native-constants.py --checked
```
