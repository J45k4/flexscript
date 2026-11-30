import "../../call-frame.flex";

// OPEN: establish compiler/parser metadata ownership and function-record values
// from parsing through full optimizer worklist induction, and extend the
// intervening-bytecode call/return invariant to the remaining interpreter
// opcodes (nested recursive CALL 8, heap/global/indexed memory 5-6 and 21-22,
// host vm_builtin 17, vm_word_io 19-20) and wall-clock deadlines in vm_continue.
//
// Discharged in the passing VM proof gate (`scripts/test-proof-vm.flex`,
// `--no-trusted`):
// - Unified operand-stack and frame-return state-invariant transitions over
//   production `vm_push`, `vm_pop`, and `vm_return`
//   (`vm/proofs/operand-stack-invariant.flex`, 39/39).
// - Derivation of active-floor read grants (`vm_call_floor_available`) and all
//   selected call/observer spans directly from owned backing buffers
//   (`vm_frames`, `vm_stack`, `vm_local_memory`) without selected-span premises
//   (`vm/proofs/entry-state.flex` 16/16, `vp_entry_backing_and_return` 31/31,
//   `vm/proofs/call-observer-spans.flex` 23/23, `enter_zeroes_observed_local_owned`
//   29/29, `enter_copies_observed_argument_owned` 37/37).
// - Accepted call entry composed with arbitrary-length intra-callee execution
//   (fetch/bounds/metering, opcodes 1-4, 7, 9-16, safe traps) and return
//   (`vm/proofs/call-body-return.flex` 77/77 and `call_execute_and_return` /
//   `call_execute_and_return_caller_floor` 110/110), preserving aligned bounded
//   cursors, older frames, caller operands below floor, caller locals below
//   base, and active caller floor, together with hardened relative-offset local
//   bounds in `vm/runtime.flex` and concretely replayed mutation controls.
// - Complete capacity rejection under valid metadata and bounded state premises
//   with its error-only write frame.
//
// Earlier proof experiments and the monolithic framed-entry design follow.
// Malformed-header rejection moved to vm/proofs/call-entry.flex after moving
// opcode validation before arity and slot reads and recognizing conditions
// nested in the verifier's path conjunction. At that checkpoint the remaining
// root reached the 131072-gate limit while composing the whole accepted path.
// A diagnostic build that omitted eager probe congruence got past the
// metadata premises but still ran out of circuit capacity in vm_enter's
// local-copy loop. The production verifier retains congruence. Lazy alias
// refinement would need confirmed SAT replay and checked refutations.
// The extracted production vm_copy_call_locals now has a checked contract for
// memory safety, effect bounds and termination under explicit span premises.
// The gate also checks the exact production prefix through vm_call_capacity:
// under its metadata and cursor premises it returns the capacity decision on
// the loaded arity and slot count, with only the error flag writable.
// The VM gate checks the full production loop's exact output under the
// helper contract. Every arbitrary argument slot equals its source word at
// entry, and every arbitrary remaining slot contains zero. The caller's
// establishment of the helper premises and composition with the earlier
// frame and metadata proofs remain open. The experiments below record the
// earlier development of the loop contract.
// Previous measurements and candidate loop designs are retained below.
//
// Findings that constrain every formulation (reproduced in /tmp scratch runs
// on 2026-11-13, engine gate capacity 524288):
// - The verifier inlines the whole production body's circuit for every root,
//   so any root whose path passes the header check pays for the argument-copy
//   loop's circuit even when that loop is unreachable on the checked path.
// - Symbolic-length parent regions initially left subregion queries unresolved.
//   The same-snapshot containment rule now proves variable-length code-buffer
//   permissions in vm/proofs/call-entry.flex. The roots below still hit the
//   circuit limit while relating metadata observations, before the loop.
// - Address cancellation works for a shared single-symbolic base, not for a
//   shared two-term base (vm_stack+vm_sp+... vs vm_stack+vm_sp).
// - Address 0 is uninstantiable: any region containing it makes the
//   requirements inconsistent, and models pick zero otherwise.
// - Every global referenced anywhere in a contract (requires expressions
//   included) must be declared in that contract's reads clause.
// - Premises must exclude wraparound explicitly; the checker correctly
//   exhibits wrapped-span counterexamples otherwise.
// - The copy loop's symbolic-store iterations are unresolved under every
//   tried invariant set (bounds-only, relational, running pointers with
//   per-iteration permission facts, single-word offsets). Discharging the
//   loop needs an engine extension: checked loop summaries for symbolic
//   stores, or membership reasoning over loop-carried sums.
//
// Correction (2026-11-13, later probes): the earlier "root isolation" claim
// was a misdiagnosis. The step lemma with the assert-scaffolded shift
// (let e=d+8; assert e <= bound; assert d <= bound-8) verifies next to loops;
// the unscaffolded postcondition caps out alone as well. There is no
// cross-root degradation.
//
// The real remaining gap, isolated by probe-run5 and probe-sweepstep: inside
// loop-preservation queries the checker cannot perform constant-shift and
// product-shift identities, for example `d+8 <= c` implying `d <= c-8` (given
// the nonwrapping conjunct) and `(s-1)*8 == s*8-8`. Every other piece of the
// assembly has a standalone-proved shape:
// - slot_readable/slot_writable with the nonwrapping conjuncts and rest-bound
//   scaffolding (4/4 standalone; the scaffolded forms also verify next to
//   loops);
// - the sweep loop with a permission invariant on the exact store-address
//   term, established by a step lemma whose membership is a direct comparison
//   (probe-direct: 3/3, including the loop root);
// - the entry facts (base >= 0, base+count*8 == vm_sp) and the two-product
//   monotonicity facts (mono_a/b/d) outside loops.
// Two candidate engine extensions would close the gap: normalize `x+k <= c`
// to `x <= c-k` under the nonwrapping conjunct, and/or recognize the product
// shift `(s-1)*k == s*k-k` for constant k in the comparison paths. Both are
// bounded changes to the word-circuit comparison handling; neither has been
// changed yet.
//
// Refinement (2026-11-13, final probes): the write side is fully solved —
// probe-direct proves a sweep loop whose permission invariant is carried on
// the exact store-address term and established one step ahead by a lemma
// whose membership is a direct comparison (`requires i >= 0 && i <= 4095;
// ensures writable_bytes(buf+(i+1)*8,8)`; 3/3 with the loop root). The read
// side still needs one arithmetic fact per iteration: the next slot's
// containment `d+16 <= 524288` (or the constant-valued span sum
// `base+8*left <= 524288`, whose value never changes across the loop but
// whose shift-exactness the checker cannot yet see). Premises must also
// exclude product wraparound explicitly (`8*left` overflows for large left;
// bound the multiplier by a constant range as the proved sweep lemma does).
//
// Final architecture (2026-11-13, position-addressed lemmas): the base and
// count are entry constants and the position is the loop variable, so no
// quantity ever shifts inside the loop and every call-site check is an entry
// assert or a branch fact:
//   requires readable_bytes(stk,524288);
//   requires d0 >= 0 && d0 <= 524288 && cnt <= 8191 && d0+8*cnt <= 524288;
//   requires k >= 0 && k < cnt;
//   ensures readable_bytes(stk+d0+8*k,8);
// (the write counterpart over mem/w0/8388608), called as
//   read_at(vm_stack,vm_sp-count*8,count,i)
//   write_at(vm_local_memory,vm_local_base,slots,i)
// with the ensured addresses equal to the production address expressions.
// The loop invariant reduces to the position alone
// (`invariant i >= 0 && i <= slots;`), whose preservation is trivial. The
// lemma bodies proved their containment asserts once the premises bounded
// d0, w0 and cnt against wraparound.
//
// Remaining wall, measured: the copy root's own formula (the loop analysis
// over the four-term production load address plus two lemma calls and the
// branch) reaches ~167k SAT variables / ~524k clauses, and inside it even the
// entry asserts (`d0 >= 0`, the `d0+8*count == vm_sp` identity, the
// containment chain through a bound intermediate) exceed the 192M search
// budget, although every one of them is a standalone-proved shape. The two
// candidate engine changes are now: (a) the constant-shift/product-shift
// comparison rules, and (b) a smaller encoding for loop-analysis memory
// states (or per-loop query splitting) so the checker's own entry facts stay
// decidable inside the loop root's formula.
//
// CI status (2026-11-14): the bootstrap fix (the erased flattened bridge core,
// validated against the published 0.0.1 seed) landed as cf793a6 and the
// bootstrap step passes. The remaining CI failure is the proof-properties
// suite (committed in 7a453c1 from earlier sessions): pp_metadata_aliases'
// first query asks the solver to prove the subtraction associativity identity
// `(x-z)-y == (x-y)-z` by refuting `pw_equal(first,second)`; the query builds
// 3238 gates and the search exhausts 200M/502M work unresolved. The engine's
// canonicalizer reassociates `a-(b+c)` but not shared-minuend subtraction
// chains, and the add gates are operand-order-sensitive, so the two
// differently-associated forms never meet syntactically. Candidate fixes, in
// order of preference: (1) canonical commutative operand ordering in the
// adder (`pw_add_carry` sorting by word identity) plus a cycle-safe
// shared-minuend pull-out in `pw_subtract_at`; (2) restructuring the property
// to check the canonical form the engine does produce. Both need the full
// proof-suite battery re-run afterwards. The failure predates the 2026-11-13
// capacity raise (reproduced identically at 131072 gates).
//
// Separate standing diagnosis for the copy loop itself (unchanged): the
// position-addressed membership lemma's query builds 12,637 variables where
// the natural circuit is a few hundred (one distance adder, two comparisons,
// the region grant), and the transitivity through a rest-bound compound term
// exceeds the search budget even standalone. Slimming the membership-query
// encoding in `pb_member`/the region machinery remains the highest-leverage
// engine change for the call-entry loop; the position-addressed assembly is
// final otherwise.

// Acceptance state transition (framed): the composed entry theorem the plan's
// step 3 asks for. The postcondition set below is the design; the composed
// root still exceeds the circuit budget. The caller invariant stated here
// is the shared invariant initialization and the interpreter must establish
// and preserve: bounded aligned cursors, the host-owned frame buffer, the
// caller's operand span, the free local tail, and compiler-owned metadata.
requires index >= 0 && index < function_count && function_count >= 0;
requires vm_depth >= 1 && vm_depth <= 1023;
requires vm_error == 0;
requires readable_bytes(functions+index*32,32);
requires pc == load64(functions+index*32+16);
requires output_size >= 16 && pc >= 0 && pc <= output_size-16 && (pc & 15) == 0;
requires readable_bytes(output+pc,16);
requires load64(output+pc) == 18;
requires count == load64(functions+index*32+24);
requires slots == load64(output+pc+8);
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_local_base >= 0 && vm_local_base <= vm_local_top;
requires vm_local_top >= 0 && vm_local_top <= 8388608 && (vm_local_top & 7) == 0;
requires readable_bytes(vm_frames,40960);
requires writable_bytes(vm_frames,40960);
requires load64(vm_frames+(vm_depth-1)*40+24) >= 0 && load64(vm_frames+(vm_depth-1)*40+24) <= vm_sp;
requires readable_bytes(vm_stack,524288);
requires writable_bytes(vm_local_memory+vm_local_top,32768);
requires count >= 0 && count <= slots && slots <= 4096 && count*8 <= vm_sp-load64(vm_frames+(vm_depth-1)*40+24) && vm_local_top+slots*8 <= 8388608;
requires return_pc == -1 || (return_pc >= 0 && return_pc <= code_size && (return_pc & 15) == 0);
requires code_size >= 16 && (code_size & 15) == 0;
reads vm_depth,vm_error,vm_sp,vm_local_base,vm_local_top,vm_pc,vm_finished,function_count,functions,output,output_size,vm_stack,vm_frames,vm_local_memory,bytes(functions+index*32,32),bytes(output+pc,16),bytes(vm_frames,40960),bytes(vm_stack,524288);
modifies vm_depth,vm_error,vm_sp,vm_local_base,vm_local_top,vm_pc,bytes(vm_frames,40960),bytes(vm_local_memory+vm_local_top,32768);
ensures result == 1 && vm_error == 0;
ensures vm_finished == old(vm_finished);
ensures vm_depth == old(vm_depth)+1;
ensures vm_pc == pc+16;
ensures vm_sp == old(vm_sp)-count*8;
ensures vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_sp >= old(load64(vm_frames+(vm_depth-1)*40+24));
ensures vm_local_base == old(vm_local_top);
ensures vm_local_top == old(vm_local_top)+slots*8;
ensures vm_local_top <= 8388608 && (vm_local_top & 7) == 0;
ensures vm_local_base >= 0 && vm_local_base <= vm_local_top;
ensures load64(vm_frames+old(vm_depth)*40) == return_pc;
ensures load64(vm_frames+old(vm_depth)*40+8) == old(vm_local_base);
ensures load64(vm_frames+old(vm_depth)*40+16) == old(vm_local_top);
ensures load64(vm_frames+old(vm_depth)*40+24) == old(vm_sp)-count*8;
ensures load64(vm_frames+old(vm_depth)*40+32) == index;
ensures load64(vm_frames+(old(vm_depth)-1)*40+24) == old(load64(vm_frames+(vm_depth-1)*40+24));
ensures readable_bytes(vm_frames,40960);
ensures readable_bytes(vm_stack,524288);
ensures writable_bytes(vm_local_memory+vm_local_base,32768);
fn enter_accepts_framed(index,return_pc,pc,count,slots,code_size) {return vm_enter(index,return_pc);}
