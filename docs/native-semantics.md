# Checking native code against Flexscript source

The [native semantics runner](../scripts/test-proof-native-semantics.flex)
checks a concrete Linux x86-64 compilation for **every tuple of six 64-bit words**.
It takes the source of a pure leaf function and its linked machine code, then
proves that the value returned in RAX equals the source result. It also checks
the return address, stack position and callee-saved registers. The theorem
applies to the emitted bytes of this compilation. A compiler change produces a
new verification problem.

The expression suite has 21 source functions and three x86-64 pipelines. Per ABI,
it checks 63 source-to-image equivalences, verifies the corresponding source
functions, runs 21 static roots and eight production projection roots, and
compares 32,256 full-width results from native execution with the interpreter.
That gives 155 positive proof roots per run, including the repeated source
checks. The JSON report counts harness assertions, which also cover the
fixture layout, verifier output, result vectors and failure controls.

The [ARM64 suite](arm64.md#source-to-image-checks) uses the same source
functions and interpreter vectors. A [separate memory suite](native-safety.md#source-to-image-memory-checks)
checks loads, stores, adjacent bytes and access decisions in linked x86-64
and ARM64 programs. The [loop](#induction-over-a-linked-loop) and
[call](#calls-and-inlining) checks exercise control flow across iterations
and stack frames.

Together these suites check 216 linked images. Each of the 21 expressions,
four memory operations, one loop and one call compiles in eight configurations
across the three x86-64 pipelines, ARM64 and the two ABIs. With the ARM64
guest enabled, execution also compares 110,592 complete output words with
the restricted interpreter. These counts include separate compilations of
the same source. They describe the coverage of this suite.

## Run the checks

Use a Linux x86-64 host that can run executables in the temporary directory.
The [checked ABI](native-safety.md) also needs permission to install its
seccomp filter. From the project root, build a current compiler once with
the existing seed, then build the test runner.

```sh
d=build/native-safety/semantics
mkdir -p "$d"
export TMPDIR="$PWD/$d"
build/stage2 compiler/main.flex -o "$d/compiler"
build/stage2 scripts/test-proof-native-semantics.flex -o "$d/test"
"$d/test" "$d/compiler" --report "$d/raw.json"
"$d/test" --checked "$d/compiler" --report "$d/checked.json"
```

Each invocation compiles every fixture with `--native-pipeline direct`,
`legacy-ir` and `ir`. The `registers` option is an alias for `ir`.
The default run uses the ordinary raw callback ABI.
The optional `--checked` run adds `--native-safety checked --native-allow write:1`
to compile the native test program. Its driver writes a single result vector
to standard output. The seed can run the raw checks even if it predates the
checked ABI.

Both runs use `verify --no-trusted` for every proof, including negative
controls. This verifier policy is independent of the native executable's
choice of ABI. The runner checks the named roots, the relevant call closures
and the absence of trusted external assumptions. It rejects vacuous and
partial results and abstract countermodels. It allows at least
900 seconds per verifier invocation. `FLEXSCRIPT_PROOF_TIMEOUT_MS` can extend
that timeout. The solver limits stay fixed.

To check one local example, provide a file beginning with
`fn subject(x,y,z,a,b,c)`. Use a self-contained, side-effect-free function
with six word parameters. The runner executes native code from the file, so
use test inputs you control.

```sh
"$d/test" --case "$d/compiler" tests/native-semantics/affine.flex
"$d/test" --checked --case "$d/compiler" tests/native-semantics/branch.flex \
  --save-prefix "$d/branch"
```

This runs the common emitter and instruction-fetch proofs and validates all
three pipelines for the requested file. The optional prefix retains each
verified image and its generated proof, for example `branch-direct.elf` and
`branch-direct.flex`. The proof imports the machine model by absolute path
from the current checkout. The full suite also checks the IR producer
projections and replays deliberate faults. To run just the static proof file
or recheck a retained proof, use the same verifier flags.

```sh
"$d/compiler" verify compiler/proofs/native-semantics.flex \
  --no-trusted --defer-memory-aliases --circuit-gates=524287 \
  --circuit-words=131072 --budget=800000000
"$d/compiler" verify "$d/branch-direct.flex" \
  --no-trusted --defer-memory-aliases --circuit-gates=524287 \
  --circuit-words=131072 --budget=800000000
```

## From source to linked bytes

The [fixtures](../tests/native-semantics) are ordinary Flexscript functions.
For example, the [affine case](../tests/native-semantics/affine.flex) computes
a local from a sum, multiplication, shift and subtraction, then chooses a
return expression with a signed comparison. The [driver](../tests/native-semantics/driver.flex)
takes the function's address with `native_callback(subject)` and invokes it
through `ffi_call`. This keeps the compiled function separately accessible
even when the optimizer would inline an ordinary call.

1. The [validator](../compiler/proofs/native-semantics/validate.flex) calls
   the production [ELF validator](../compiler/native-validate.flex), checks
   the static PIE layout and follows the linked calls or dispatcher branch
   to the leaf. The startup call to the driver supplies the leaf's upper
   bound. An unexpected layout fails the run.
2. It copies the original function into the proof input, adding only
   `reads nothing;` and `pure;`. The checker verifies those properties as
   a separate root. The equivalence postcondition calls this same function.
   There is no separate handwritten specification for each expression.
3. The proof input contains a read-only table of actual aligned little-endian
   words indexed by image offsets. A missing word sets a failure flag that
   the proof must show stays clear. The instruction-fetch theorem checks
   byte and unaligned word reads against Flexscript loads at all eight
   alignments, with both adjacent words arbitrary.
4. The runner supplies a finite schedule. The [decoder](../compiler/proofs/native-semantics/decode.flex)
   and [machine model](../compiler/proofs/native-semantics/machine.flex)
   fetch the bytes at the current PC inside the proof. Each step must have
   the expected status and successor. Conditional transfers split on the
   actual successor and check both arms. Every reachable return must pass
   the guard and return through the wrapper, preserving RBP, RBX and R12–R15.
   A known PC or argument is substituted only after proving equality.
5. The runner also compares the executable's entire 4,096-byte output with
   an unoptimized restricted interpreter run of the same source. The
   interpreter driver calls `subject` directly. Its 512 cases include all
   pairs from a 16-word boundary set and 256 deterministic mixed-word
   tuples. These executions test the binding and the model against hardware.
   The universal claim comes from the proof.

The supported source examples include wrapping arithmetic, the low word of
a variable product, signed division and remainder by eight, bitwise operations,
masked variable shifts, constants at sign-extension boundaries, equality,
all signed order comparisons, nested expressions, local reassignment,
short-circuit logic and early returns. The long-branch fixture forces a near
conditional jump.

The [variable quotient](../tests/native-semantics/quotient.flex) and
[variable remainder](../tests/native-semantics/residue.flex) cases also
exercise CQO and IDIV. Their source substitutes a divisor of one for zero
and for the overflowing pair `INT64_MIN / -1`. Every other divisor reaches
IDIV unchanged. The model requires RDX:RAX to be the sign extension of the
64-bit dividend and rejects both exceptions. The normal path computes the
signed quotient and remainder with truncation toward zero.

The validator accepts forward-only control flow with at most eight nested
conditional transfers and 256 expanded model steps. It bounds stack use
to 256 bytes below the established leaf frame, including
saved registers and transient helper calls. Unknown instructions, unsupported
addressing modes or a failed proof reject the case. A correct translation
can also exceed the solver budget. For example, an alternative checked
quotient with two early returns exhausted the budget during development.

## Entry and exit assumptions

The model uses image-relative PCs and stack offsets. It assumes a valid
mapped image, a writable and disjoint stack, an initialized stable guard,
an ordinary caller continuation, and no concurrent interference. It treats
unconstrained scratch registers and unused stack contents as arbitrary.
Data moves inside the leaf can read incoming argument slots and aligned
frame locals. Stores are confined to locals and bounded stack operations.

* In raw mode the theorem starts at the System V callback trampoline with
  the six words in RDI, RSI, RDX, RCX, R8 and R9. The proof checks the
  driver's RIP-relative callback address, the trampoline's pushes, the
  call displacement, both frames and the return sequence.
* In checked mode it starts at the checked `ffi_call` adapter with its six
  stacked arguments and the single callback token `0x40000000`. The
  [checked model](../compiler/proofs/native-semantics/checked.flex) checks
  the driver's token literal, the adapter's argument loads, the full-width
  token comparison, the dispatcher target and the linked shadow helpers,
  including their private-data references and failure edges. It summarizes
  the exact helper bodies using two consecutive free records in an initialized
  private directory. For every initial depth from 0 through 65,534 the
  proof checks the selected indices, frame words, saved return addresses
  and restored depth. A separate theorem relates each relative slot to
  its absolute depth and byte offset inside the 65,536-record table.
  The private state must be distinct from the guest stack and code.
  The loader, directory initialization and failure stub execution are
  outside this theorem.

## Composable producer checks

The [static roots](../compiler/proofs/native-semantics.flex) call the production
`native_binary` emitter and execute its emitted bytes. All 16 cached binary
operations agree with the constant folder and the VM on normal inputs.
These roots check the retained left operand in R11, unchanged stack and
frame pointers, and preservation of the other data registers except RAX
and RCX. Division and remainder also use RDI for the divisor and RDX for
the high word and remainder. A separate root checks that both exceptional
operand classes reach a decoded IDIV, the model rejects it, the VM reports
an arithmetic error and the folder declines the operation. This check stops
at the instruction that would fault.

The cached IMUL root states the low product in encoded destination/source
order, `y*x`. The full source product fixture checks `(x*y)+z` directly.
An uncached two-operation root proves `x<(y-z)` while preserving a pending
stack word. A separate flag theorem derives all six observed signed and
equality conditions from ZF, SF and OF for arbitrary subtraction operands,
including overflow.

The [IR projection](../compiler/proofs/native-semantics/projection.flex)
takes the production operand, frame and branch functions from the checkout
at run time. The [eight roots](../compiler/proofs/native-semantics/operands.flex)
check nested register operands, SETcc and MOVZX in R11B, a subtraction,
multiplication and shift chain, two simultaneous spills and reloads at
RBP−120 and RBP−128, and patched JGE instructions for every signed rel8
and rel32 displacement. The branch proofs establish the successor PC.
They make no claim that an arbitrary displacement has a valid target.

For the near jump the projection adds contracts and loop invariants to
the production `emit32` and `patch32` loops. The two writer roots check
the four-byte field at offset five, first reserving zeros and then writing
the displacement. The negative-handle path inside `patch32` is excluded
because this site is nonnegative. The short branch exercises the production
replay patcher separately. Excluded paths and fatal diagnostics set an
error flag. The proofs require that no such path is taken.

## Induction over a linked loop

The [loop runner](../scripts/test-proof-native-loops.flex) checks a separate
[countdown function](../tests/native-semantics/countdown.flex) on x86-64
with the direct, legacy IR and register IR pipelines, and on ARM64. Each
target runs in both raw and checked modes.

```sh
build/tools/test-proof-native-loops build/stage2 --report build/loops.json
```

For arbitrary input words, the function adds one to `y` on each iteration
until the low 63 bits of `x` have counted down to zero. Addition wraps at
64 bits. The [validator](../compiler/proofs/linked-loop.flex) locates the
conditional exit and the backward branch in each linked image. It proves
that the machine counter and accumulator agree with the source variables
at the first loop head and after each iteration. On x86-64 they occupy RBX
and R12. On ARM64 they occupy two stack slots. The induction preserves
the state required for return, including saved registers, guard words and
any shadow records. The remaining count is nonnegative and strictly
decreases. At zero the same decoded condition must take the exit. The
return path must restore the caller and produce the source result.

The proof covers every count from zero through 2⁶³−1. For the execution
comparison only, the driver selects counts from zero through 63 before
calling the function. Each image produces 512 complete words. The ARM64
images use the [same guest setup](arm64.md#verification) as the memory suite.
The runner also requires concrete replays for an inverted exit at count
zero and a changed back edge at count one. This check is specific to the
countdown fixture and its loop invariant.

## Calls and inlining

The [call runner](../scripts/test-proof-native-calls.flex) compiles
[two functions](../tests/native-semantics/call.flex) with the same eight
configurations. The caller saves `(x+y)^c`, calls `fold(a,z,c,y,b,x)`
and subtracts the saved value from the result.

```sh
build/tools/test-proof-native-calls build/stage2 --report build/calls.json
```

The verifier checks both source functions as pure roots. A third root
compares the linked result with the original caller for arbitrary six-word
inputs. For an ordinary call the [validator](../compiler/proofs/linked-call.flex)
follows the actual call instruction. The caller and callee use the same
byte memory. Rebinding the frame origin preserves the caller's live local.
The proof checks all six arguments, the inner result against `fold`, the
return PC and stack position, then resumes the original caller.

* The direct and legacy IR x86-64 images pass the six arguments on the
  stack. The proof checks the relative `CALL`, callee-saved registers
  and removal of exactly 48 argument bytes. Checked images use three
  shadow rows for the adapter, caller and callee. The incoming depth
  ranges from 0 through 65,533.
* The register IR x86-64 images inline `fold`. The ordinary expression
  model checks the resulting instruction sequence against the same
  two-function source. The checked adapter and caller use two shadow rows.
* The ARM64 images pass the arguments in X0 through X5. The proof follows
  `BL`, checks both saved link registers and verifies both returns. In
  checked mode it also checks the shadow helper targets and restores
  every valid incoming depth from 0 through 65,534.

Each image has one negative control. The runner changes one byte in the
verifier's copy of the image while retaining the original schedule. It
requires the two source roots to pass and the equivalence failure to
replay with six distinct arguments. The controls cover call displacements,
shadow entry, argument placement, stack cleanup and inlined arithmetic.

## Failure controls and limits

The [controls](../compiler/proofs/native-semantics/controls.flex) change
linked bytes in the verifier's input while keeping the original schedule.
They test wrong arithmetic, argument selection, signed conditions, branch
offsets, register restoration, a guard offset, an unknown opcode, callback
linkage, stale RDX before IDIV, the remainder result register and checked
shadow and dispatch instructions. For the wrong remainder register the
negative control fixes `x=-17` and `y=5` so that returning the quotient
gives −3 instead of −2. The corresponding positive proof covers all inputs.

Other controls leave the bytes intact. They reverse the source operands,
move the scheduled starting PC by one byte or allow only one free shadow
record. The last case must replay at depth 65,535. The production projection
also checks that a wrong MOVZX destination or reloading both operands from
the same spill slot changes the result.

The raw expression suite requires 19 concrete replays and its checked run requires
11. Both counts include the two projection faults and an incorrect argument
cached in R11 by a modified legacy IR image. Each fault must produce
the expected failed obligation and a concrete replay in the intended root.
A timeout, parser error or resource limit fails the test. The changed
executables are never run.

The verifier, its source semantics, the harness extracting linked words,
the partial x86-64 and ARM64 semantics and the exact helper summaries are part of the
trust boundary. `--no-trusted` excludes trusted proof declarations. It does
not certify these components, the compiler's parser, every optimizer pass,
the entire driver, Linux, or the hardware. This validation covers concrete
compiled functions and specific production helper paths. General memory,
arbitrary loops and calls, OS handling of division traps, the
complete ISA and whole-program confinement remain outside its scope.
