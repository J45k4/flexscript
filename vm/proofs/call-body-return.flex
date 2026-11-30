import "../../compiler/program-state.flex";
import "../word-operations.flex";
import "operand-stack-invariant.flex";
import "older-frame-spans.flex";

// Arbitrary-length intra-callee execution between call entry and return.
// Covers fetch/bounds/metering plus LOAD_CONST (1), PUSH (2), LOCAL_GET (3),
// LOCAL_SET (4), BINARY (7), RETURN (9), JUMP/JZ/JNZ (10-12), BOOL/NEG/NOT/
// BITNOT (13-16), and safe traps (error 9 on invalid opcode or bounds, error 4
// on operand stack bounds, error 2 on division/remainder traps). Uses the
// production vm_push, vm_pop, vm_binary, and vm_return helpers directly.

global vm_acc=0;
global vm_steps=0;
global vm_fuel=10000000;

requires a == b && b == c;
ensures a == c;
lemma fn vm_word_eq_chain(a,b,c) {}

requires fuel0 >= 0 && fuel0 <= 1000000000000;
requires prev_fuel >= 1 && prev_fuel <= fuel0;
requires prev_steps >= 0 && prev_steps <= 0x7fffffffffffffff - prev_fuel;
requires (next_fuel == prev_fuel - 1 && next_steps == prev_steps + 1) || (next_fuel == prev_fuel && next_steps == prev_steps && next_error != 0);
ensures next_fuel >= 0 && next_fuel <= fuel0;
ensures next_steps >= 0 && next_steps <= 0x7fffffffffffffff - next_fuel;
ensures next_fuel < prev_fuel || (next_fuel == prev_fuel && next_error != 0);
lemma fn vm_fuel_steps_advance(fuel0,prev_fuel,prev_steps,next_fuel,next_steps,next_error) {}

requires x >= 0 && x <= 8421368;
requires c >= 0 && c <= 8388608;
requires x + 8 <= c;
ensures x <= c - 8 && x <= 8388600;
lemma fn vm_local_end_bound(x,c) {}

requires base >= 8 && base <= 8388608;
requires below >= 0 && below <= base - 8;
requires offset >= base && offset <= 8388600;
ensures offset >= 8 && below <= offset - 8;
lemma fn vm_local_caller_below_offset(below,base,offset) {}

requires floor >= 8 && floor <= 524288;
requires below >= 0 && below <= floor - 8;
requires sp >= floor && sp <= 524288;
ensures below <= sp - 8;
lemma fn vm_below_floor_is_below_sp(below,floor,sp) {}

requires a == b;
requires x >= 0 && x <= 8388600;
requires a >= 0 && a <= 8388608;
ensures (x > a - 8) == (x > b - 8);
lemma fn vm_same_base_guard(x,a,b) {}

requires a == b && a >= 1 && a <= 1024;
requires readable_bytes(frames,40960);
ensures readable_bytes(frames+(a-1)*40,32);
ensures load64(frames+(a-1)*40) == load64(frames+(b-1)*40);
ensures load64(frames+(a-1)*40+8) == load64(frames+(b-1)*40+8);
ensures load64(frames+(a-1)*40+16) == load64(frames+(b-1)*40+16);
ensures frame_saved_floor(frames,a) == frame_saved_floor(frames,b);
lemma fn vm_same_depth_frame_eq(frames,a,b) {
    frame_top_permission(frames,a);
    frame_top_permission(frames,b);
    assert (a-1)*40 == (b-1)*40;
}

requires offset >= 0 && offset <= 8388600;
requires writable_bytes(locals,8388608);
ensures writable_bytes(locals+offset,8);
lemma fn vm_local_slot_writable(locals,offset) {}

requires offset >= 0 && offset <= 8388600;
requires writable_bytes(locals,8388608);
ensures readable_bytes(locals+offset,8);
lemma fn vm_local_slot_readable(locals,offset) {}

requires offset >= 8 && offset <= 8388600;
requires below >= 0 && below <= offset - 8;
requires writable_bytes(locals,8388608);
ensures readable_bytes(locals+below,8);
ensures disjoint_bytes(locals+below,8,locals+offset,8);
lemma fn vm_local_write_separate_from_caller(locals,below,offset) {
    assert offset - below >= 8;
    assert disjoint_bytes(locals+below,8,0,0);
    assert disjoint_bytes(locals+offset,8,0,0);
    assert (locals+offset) - (locals+below) == offset - below;
    assert (locals+offset) - (locals+below) >= 8;
}

requires region_size >= 8 && region_size <= 8388608;
requires offset >= 0 && offset <= region_size - 8;
requires disjoint_bytes(region,region_size,other,other_size);
ensures disjoint_bytes(region+offset,8,other,other_size);
lemma fn vm_word_separate_from_region(region,region_size,offset,other,other_size) {}

requires region_size >= 8 && region_size <= 8388608;
requires offset >= 0 && offset <= region_size - 8;
requires disjoint_bytes(other,other_size,region,region_size);
ensures disjoint_bytes(region+offset,8,other,other_size);
lemma fn vm_word_separate_from_left_region(other,other_size,region,region_size,offset) {}

requires frames_size >= 32 && frames_size <= 40960;
requires offset >= 0 && offset <= frames_size - 32;
requires disjoint_bytes(frames,frames_size,other,other_size);
ensures disjoint_bytes(frames+offset,32,other,other_size);
lemma fn vm_frame_slice_separate_from_region(frames,frames_size,offset,other,other_size) {}

requires size >= 16 && size <= 268435456;
requires pc >= 0 && pc <= size - 16;
requires readable_bytes(code,size);
ensures readable_bytes(code+pc,16);
lemma fn vm_code_pair_readable(code,size,pc) {}

requires writable_bytes(address,8);
modifies bytes(address,8);
ensures load64(address) == value;
fn vm_store_local_word(address,value) {
    store64(address,value);
    return 0;
}

// Production pure-scalar and branch opcodes (1, 10-16) and invalid-opcode trap.
requires vm_error == 0;
modifies vm_acc,vm_pc,vm_error;
ensures vm_error == 0 || vm_error == 9;
fn vm_callee_pure_step(op,arg) {
    if op==1 {vm_acc=arg;}
    else if op==10 {vm_pc=arg;}
    else if op==11 {if !vm_acc {vm_pc=arg;}}
    else if op==12 {if vm_acc {vm_pc=arg;}}
    else if op==13 {vm_acc=vm_acc!=0;}
    else if op==14 {vm_acc=-vm_acc;}
    else if op==15 {vm_acc=!vm_acc;}
    else if op==16 {vm_acc=~vm_acc;}
    else {vm_error=9;}
    return 0;
}

// Production PUSH step (op == 2) preserving alignment, callee_floor,
// observed_frame, and any caller operand word observed_below <= callee_floor-8.
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_error == 0;
requires writable_bytes(vm_stack,524288);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_stack,524288);
requires callee_floor >= 0 && callee_floor <= vm_sp && (callee_floor & 7) == 0;
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below >= 0 && observed_below <= 524280;
modifies vm_sp,vm_error,bytes(vm_stack,524288);
ensures vm_sp >= callee_floor && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_error == 0 || vm_error == 4;
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
fn vm_callee_push_step(value,callee_floor,observed_frame,observed_below) {
    proof {
        operand_frame_word_readable(vm_frames,observed_frame);
        operand_stack_read_slot(vm_stack,observed_below);
        if observed_below <= callee_floor - 8 {
            vm_below_floor_is_below_sp(observed_below,callee_floor,vm_sp);
        }
    }
    if vm_sp >= 524288 {operand_push_full(value);return 0;}
    proof {
        operand_aligned_push_step(vm_sp);
        operand_stack_slot_permission(vm_stack,vm_sp);
        operand_word_separate_from_buffer(vm_frames,40960,observed_frame,vm_stack,524288,vm_sp);
        if observed_below <= callee_floor - 8 {
            operand_push_separate_from_below(vm_stack,observed_below,vm_sp);
        }
    }
    operand_push_slot(value);
    return 0;
}

// PUSH step with all three observer preservations (frame, caller stack, caller local).
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_error == 0;
requires writable_bytes(vm_stack,524288);
requires writable_bytes(vm_local_memory,8388608);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_stack,524288);
requires disjoint_bytes(vm_stack,524288,vm_local_memory,8388608);
requires callee_base >= 0 && callee_base <= 8388608;
requires callee_floor >= 0 && callee_floor <= vm_sp && (callee_floor & 7) == 0;
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below >= 0 && observed_below <= 524280;
requires observed_caller_local >= 0 && observed_caller_local <= 8388600;
modifies vm_sp,vm_error,bytes(vm_stack,524288);
ensures vm_sp >= callee_floor && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_error == 0 || vm_error == 4;
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
ensures observed_caller_local > callee_base - 8 || load64(vm_local_memory+observed_caller_local) == old(load64(vm_local_memory+observed_caller_local));
fn vm_callee_push_all_step(value,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local) {
    proof {
        vm_local_slot_readable(vm_local_memory,observed_caller_local);
        vm_word_separate_from_left_region(vm_stack,524288,vm_local_memory,8388608,observed_caller_local);
    }
    return vm_callee_push_step(value,callee_floor,observed_frame,observed_below);
}

// Guarded PUSH stage: executes only on op == 2 so the return join shares one
// entry-snapshot arm with the unchanged path.
requires op == 2 || op == 3 || op == 4;
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_error == 0;
requires writable_bytes(vm_stack,524288);
requires writable_bytes(vm_local_memory,8388608);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_stack,524288);
requires disjoint_bytes(vm_stack,524288,vm_local_memory,8388608);
requires callee_base >= 0 && callee_base <= 8388608;
requires callee_floor >= 0 && callee_floor <= vm_sp && (callee_floor & 7) == 0;
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below >= 0 && observed_below <= 524280;
requires observed_caller_local >= 0 && observed_caller_local <= 8388600;
modifies vm_sp,vm_error,bytes(vm_stack,524288);
ensures op == 2 || (vm_sp == old(vm_sp) && vm_error == 0);
ensures vm_sp >= callee_floor && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_error == 0 || vm_error == 4;
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
ensures observed_caller_local > callee_base - 8 || load64(vm_local_memory+observed_caller_local) == old(load64(vm_local_memory+observed_caller_local));
fn vm_callee_maybe_push_step(op,value,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local) {
    proof {
        operand_frame_word_readable(vm_frames,observed_frame);
        operand_stack_read_slot(vm_stack,observed_below);
        vm_local_slot_readable(vm_local_memory,observed_caller_local);
    }
    if op == 2 {
        vm_callee_push_all_step(value,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local);
        return 0;
    }
    return 0;
}

// Production binary word operator step (op == 7): pops within the active
// callee floor via production vm_pop, then evaluates production vm_binary.
requires vm_depth >= 1 && vm_depth <= 1024;
requires vm_error == 0;
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires writable_bytes(vm_stack,524288);
requires readable_bytes(vm_frames,40960);
requires callee_floor >= 0 && callee_floor <= vm_sp && (callee_floor & 7) == 0;
requires callee_floor == frame_saved_floor(vm_frames,vm_depth);
modifies vm_sp,vm_acc,vm_error;
ensures vm_sp >= callee_floor && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_error == 0 || vm_error == 2 || vm_error == 4 || vm_error == 9;
fn vm_callee_binary_op_step(arg,callee_floor) {
    let a=operand_pop_framed_buffer(callee_floor);
    if !vm_error {vm_acc=vm_binary(arg,a,vm_acc);}
    return 0;
}

// Production local-slot get/set step (op == 3 or op == 4) with the
// wraparound-safe offset guard. Never writes outside [vm_local_base, vm_local_top),
// preserving every caller local below vm_local_base.
requires op == 3 || op == 4;
requires vm_error == 0;
requires vm_local_base >= 0 && vm_local_base <= vm_local_top && vm_local_top <= 8388608;
requires (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
requires writable_bytes(vm_local_memory,8388608);
requires observed_caller_local >= 0 && observed_caller_local <= 8388600;
modifies vm_acc,vm_error,bytes(vm_local_memory,8388608);
ensures vm_error == 0 || vm_error == 9;
ensures (vm_error == 0) == (arg >= 0 && arg <= 4095 && vm_local_base+arg*8+8 <= vm_local_top);
ensures observed_caller_local > vm_local_base - 8 || load64(vm_local_memory+observed_caller_local) == old(load64(vm_local_memory+observed_caller_local));
fn vm_callee_local_step(op,arg,observed_caller_local) {
    proof {vm_local_slot_readable(vm_local_memory,observed_caller_local);}
    let offset=vm_local_base+arg*8;
    if arg<0 || arg>4095 || offset+8>vm_local_top {vm_error=9;return 0;}
    proof {
        assert arg*8 >= 0 && arg*8 <= 32760;
        assert offset >= vm_local_base && offset <= 8421368;
        vm_local_end_bound(offset,vm_local_top);
        vm_local_slot_writable(vm_local_memory,offset);
        if observed_caller_local <= vm_local_base - 8 {
            vm_local_caller_below_offset(observed_caller_local,vm_local_base,offset);
            vm_local_write_separate_from_caller(vm_local_memory,observed_caller_local,offset);
        }
    }
    let address=vm_local_memory+offset;
    if op==3 {vm_acc=load64(address);return 0;}
    vm_store_local_word(address,vm_acc);
    return 0;
}

// Local step with all three observer preservations and compact error summary.
requires op == 3 || op == 4;
requires vm_error == 0;
requires callee_base >= 0 && callee_base <= vm_local_top && vm_local_top <= 8388608;
requires vm_local_base == callee_base;
requires (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
requires callee_floor >= 0 && callee_floor <= 524288;
requires writable_bytes(vm_stack,524288);
requires writable_bytes(vm_local_memory,8388608);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_local_memory,8388608);
requires disjoint_bytes(vm_stack,524288,vm_local_memory,8388608);
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below >= 0 && observed_below <= 524280;
requires observed_caller_local >= 0 && observed_caller_local <= 8388600;
modifies vm_acc,vm_error,bytes(vm_local_memory,8388608);
ensures vm_error == 0 || vm_error == 9;
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
ensures observed_caller_local > callee_base - 8 || load64(vm_local_memory+observed_caller_local) == old(load64(vm_local_memory+observed_caller_local));
fn vm_callee_local_all_step(op,arg,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local) {
    proof {
        operand_frame_word_readable(vm_frames,observed_frame);
        vm_frame_word_separate_from_region(vm_frames,40960,observed_frame,vm_local_memory,8388608);
        operand_stack_read_slot(vm_stack,observed_below);
        vm_word_separate_from_region(vm_stack,524288,observed_below,vm_local_memory,8388608);
        vm_local_slot_readable(vm_local_memory,observed_caller_local);
        vm_same_base_guard(observed_caller_local,vm_local_base,callee_base);
    }
    return vm_callee_local_step(op,arg,observed_caller_local);
}

// Guarded LOCAL_GET/LOCAL_SET stage: executes only on op == 3 || op == 4 so
// the return join shares one entry-snapshot arm with the unchanged path.
requires op == 2 || op == 3 || op == 4;
requires op == 2 || vm_error == 0;
requires vm_error == 0 || vm_error == 4;
requires callee_base >= 0 && callee_base <= vm_local_top && vm_local_top <= 8388608;
requires vm_local_base == callee_base;
requires (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
requires callee_floor >= 0 && callee_floor <= 524288;
requires writable_bytes(vm_stack,524288);
requires writable_bytes(vm_local_memory,8388608);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_local_memory,8388608);
requires disjoint_bytes(vm_stack,524288,vm_local_memory,8388608);
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below >= 0 && observed_below <= 524280;
requires observed_caller_local >= 0 && observed_caller_local <= 8388600;
modifies vm_acc,vm_error,bytes(vm_local_memory,8388608);
ensures vm_error == 0 || vm_error == 4 || vm_error == 9;
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
ensures observed_caller_local > callee_base - 8 || load64(vm_local_memory+observed_caller_local) == old(load64(vm_local_memory+observed_caller_local));
fn vm_callee_maybe_local_step(op,arg,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local) {
    proof {
        operand_frame_word_readable(vm_frames,observed_frame);
        operand_stack_read_slot(vm_stack,observed_below);
        vm_local_slot_readable(vm_local_memory,observed_caller_local);
    }
    if op == 3 || op == 4 {
        vm_callee_local_all_step(op,arg,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local);
        return 0;
    }
    return 0;
}

// Memory-modifying callee opcodes (PUSH = 2, LOCAL_GET = 3, LOCAL_SET = 4).
// Chains the two mutually exclusive guarded stages sequentially so neither
// branch join combines two distinct non-entry memory havocs.
requires op == 2 || op == 3 || op == 4;
requires vm_error == 0;
requires writable_bytes(vm_stack,524288);
requires writable_bytes(vm_local_memory,8388608);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_stack,524288);
requires disjoint_bytes(vm_frames,40960,vm_local_memory,8388608);
requires disjoint_bytes(vm_stack,524288,vm_local_memory,8388608);
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires callee_base >= 0 && callee_base <= vm_local_top && vm_local_top <= 8388608;
requires vm_local_base == callee_base;
requires (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
requires callee_floor >= 0 && callee_floor <= vm_sp && (callee_floor & 7) == 0;
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below >= 0 && observed_below <= 524280;
requires observed_caller_local >= 0 && observed_caller_local <= 8388600;
modifies vm_acc,vm_sp,vm_error,bytes(vm_stack,524288),bytes(vm_local_memory,8388608);
ensures result == 0;
ensures vm_sp >= callee_floor && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_error == 0 || vm_error == 4 || vm_error == 9;
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
ensures observed_caller_local > callee_base - 8 || load64(vm_local_memory+observed_caller_local) == old(load64(vm_local_memory+observed_caller_local));
fn vm_callee_mem_step(op,arg,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local) {
    ghost let f0 = 0;
    ghost let b0 = 0;
    ghost let l0 = 0;
    proof {
        operand_frame_word_readable(vm_frames,observed_frame);
        operand_stack_read_slot(vm_stack,observed_below);
        vm_local_slot_readable(vm_local_memory,observed_caller_local);
        f0 = load64(vm_frames+observed_frame);
        b0 = load64(vm_stack+observed_below);
        l0 = load64(vm_local_memory+observed_caller_local);
    }
    vm_callee_maybe_push_step(op,vm_acc,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local);
    ghost let f1 = 0;
    ghost let b1 = 0;
    ghost let l1 = 0;
    proof {
        f1 = load64(vm_frames+observed_frame);
        b1 = load64(vm_stack+observed_below);
        l1 = load64(vm_local_memory+observed_caller_local);
    }
    vm_callee_maybe_local_step(op,arg,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local);
    proof {
        ghost let f2 = load64(vm_frames+observed_frame);
        vm_word_eq_chain(f2,f1,f0);
        if observed_below <= callee_floor - 8 {
            ghost let b2 = load64(vm_stack+observed_below);
            vm_word_eq_chain(b2,b1,b0);
        }
        if observed_caller_local <= callee_base - 8 {
            ghost let l2 = load64(vm_local_memory+observed_caller_local);
            vm_word_eq_chain(l2,l1,l0);
        }
    }
    return 0;
}

// Production RETURN step (op == 9) restoring the exact saved caller frame
// through frame_return_saved (production vm_return).
requires vm_depth >= 1 && vm_depth <= 1024;
requires vm_error == 0 && vm_finished == 0;
requires readable_bytes(vm_frames,40960);
requires readable_bytes(vm_frames+(vm_depth-1)*40,32);
requires saved_pc == load64(vm_frames+(vm_depth-1)*40);
requires saved_base == load64(vm_frames+(vm_depth-1)*40+8);
requires saved_top == load64(vm_frames+(vm_depth-1)*40+16);
requires callee_floor == frame_saved_floor(vm_frames,vm_depth);
requires saved_base >= 0 && saved_base <= saved_top && saved_top <= 8388608;
requires (saved_base & 7) == 0 && (saved_top & 7) == 0;
requires callee_floor >= 0 && callee_floor <= 524288 && (callee_floor & 7) == 0;
modifies vm_depth,vm_pc,vm_local_base,vm_local_top,vm_sp,vm_finished;
ensures result == 0 && vm_error == 0;
ensures vm_depth == old(vm_depth) - 1;
ensures vm_pc == saved_pc;
ensures vm_local_base == saved_base;
ensures vm_local_top == saved_top;
ensures vm_sp == callee_floor;
ensures vm_finished == (saved_pc == -1);
fn vm_callee_return_step(saved_pc,saved_base,saved_top,callee_floor) {
    return frame_return_saved();
}

// Non-memory-modifying callee opcodes (BINARY = 7, RETURN = 9, scalar/branch
// opcodes 1, 10-16, and invalid-opcode trap). Bridges unmodified callee_depth
// to vm_depth once and modifies no byte memory at all.
requires callee_depth >= 1 && callee_depth <= 1024;
requires vm_depth == callee_depth;
requires vm_error == 0 && vm_finished == 0;
requires writable_bytes(vm_stack,524288);
requires readable_bytes(vm_frames,40960);
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_local_base >= 0 && vm_local_base <= vm_local_top && vm_local_top <= 8388608;
requires (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
requires readable_bytes(vm_frames+(callee_depth-1)*40,32);
requires saved_pc == load64(vm_frames+(callee_depth-1)*40);
requires saved_base == load64(vm_frames+(callee_depth-1)*40+8);
requires saved_top == load64(vm_frames+(callee_depth-1)*40+16);
requires callee_floor == frame_saved_floor(vm_frames,callee_depth);
requires saved_base >= 0 && saved_base <= saved_top && saved_top <= 8388608;
requires (saved_base & 7) == 0 && (saved_top & 7) == 0;
requires callee_floor >= 0 && callee_floor <= vm_sp && (callee_floor & 7) == 0;
modifies vm_acc,vm_sp,vm_pc,vm_error,vm_depth,vm_local_base,vm_local_top,vm_finished;
ensures result == 0;
ensures vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_local_base >= 0 && vm_local_base <= vm_local_top && vm_local_top <= 8388608;
ensures (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
ensures vm_depth == callee_depth || (vm_depth == callee_depth-1 && vm_error == 0);
ensures vm_depth != callee_depth || (vm_local_base == old(vm_local_base) && vm_local_top == old(vm_local_top) && vm_sp >= callee_floor && vm_finished == 0);
ensures vm_depth == callee_depth || (vm_pc == saved_pc && vm_local_base == saved_base && vm_local_top == saved_top && vm_sp == callee_floor && vm_finished == (saved_pc == -1));
fn vm_callee_nonmem_step(op,arg,callee_depth,saved_pc,saved_base,saved_top,callee_floor) {
    proof {vm_same_depth_frame_eq(vm_frames,vm_depth,callee_depth);}
    if op==7 {vm_callee_binary_op_step(arg,callee_floor);return 0;}
    if op==9 {vm_callee_return_step(saved_pc,saved_base,saved_top,callee_floor);return 0;}
    vm_callee_pure_step(op,arg);
    return 0;
}

// Single step of the production interpreter dispatcher inside a callee frame.
// Preserves the shared VM state invariant, every frame word, caller operands
// below callee_floor, and caller locals below callee_base; on RETURN (op 9)
// restores the exact saved caller state via production vm_return.
requires callee_depth >= 1 && callee_depth <= 1024;
requires vm_depth == callee_depth;
requires vm_error == 0 && vm_finished == 0;
requires vm_fuel >= 1;
requires vm_steps >= 0 && vm_steps < 0x7fffffffffffffff;
requires output_size >= 16 && output_size <= 268435456 && (output_size & 15) == 0;
requires readable_bytes(output,output_size);
requires writable_bytes(vm_stack,524288);
requires writable_bytes(vm_local_memory,8388608);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_stack,524288);
requires disjoint_bytes(vm_frames,40960,vm_local_memory,8388608);
requires disjoint_bytes(vm_stack,524288,vm_local_memory,8388608);
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires callee_base >= 0 && callee_base <= vm_local_top && vm_local_top <= 8388608;
requires vm_local_base == callee_base;
requires (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
requires readable_bytes(vm_frames+(callee_depth-1)*40,32);
requires saved_pc == load64(vm_frames+(callee_depth-1)*40);
requires saved_base == load64(vm_frames+(callee_depth-1)*40+8);
requires saved_top == load64(vm_frames+(callee_depth-1)*40+16);
requires callee_floor == frame_saved_floor(vm_frames,callee_depth);
requires saved_base >= 0 && saved_base <= saved_top && saved_top <= 8388608;
requires (saved_base & 7) == 0 && (saved_top & 7) == 0;
requires callee_floor >= 0 && callee_floor <= vm_sp && (callee_floor & 7) == 0;
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below >= 0 && observed_below <= 524280;
requires observed_caller_local >= 0 && observed_caller_local <= 8388600;
modifies vm_acc,vm_sp,vm_pc,vm_fuel,vm_steps,vm_error,vm_depth,vm_local_base,vm_local_top,vm_finished,bytes(vm_stack,524288),bytes(vm_local_memory,8388608);
ensures result == 0;
ensures (vm_fuel == old(vm_fuel) - 1 && vm_steps == old(vm_steps) + 1) || (vm_fuel == old(vm_fuel) && vm_steps == old(vm_steps) && vm_error != 0);
ensures vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_local_base >= 0 && vm_local_base <= vm_local_top && vm_local_top <= 8388608;
ensures (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
ensures vm_depth == callee_depth || (vm_depth == callee_depth-1 && vm_error == 0);
ensures vm_depth != callee_depth || (vm_local_base == callee_base && vm_local_top == old(vm_local_top) && vm_sp >= callee_floor && vm_finished == 0);
ensures vm_depth == callee_depth || (vm_pc == saved_pc && vm_local_base == saved_base && vm_local_top == saved_top && vm_sp == callee_floor && vm_finished == (saved_pc == -1));
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
ensures observed_caller_local > callee_base - 8 || load64(vm_local_memory+observed_caller_local) == old(load64(vm_local_memory+observed_caller_local));
fn vm_callee_step(callee_depth,callee_base,saved_pc,saved_base,saved_top,callee_floor,observed_frame,observed_below,observed_caller_local) {
    proof {
        operand_frame_word_readable(vm_frames,observed_frame);
        operand_stack_read_slot(vm_stack,observed_below);
        vm_local_slot_readable(vm_local_memory,observed_caller_local);
    }
    if output_size<16 || vm_pc<0 || vm_pc>output_size-16 || (vm_pc&15)!=0 {vm_error=9;return 0;}
    proof {vm_code_pair_readable(output,output_size,vm_pc);}
    let op=load64(output+vm_pc);let arg=load64(output+vm_pc+8);
    vm_pc=vm_pc+16;vm_fuel=vm_fuel-1;vm_steps=vm_steps+1;
    if op==2 || op==3 || op==4 {
        vm_callee_mem_step(op,arg,callee_base,callee_floor,observed_frame,observed_below,observed_caller_local);
        return 0;
    }
    vm_callee_nonmem_step(op,arg,callee_depth,saved_pc,saved_base,saved_top,callee_floor);
    return 0;
}

// Arbitrary-length inductive execution inside a callee frame until RETURN
// (op 9), a VM trap (vm_error != 0), or fuel exhaustion (vm_fuel == 0).
requires callee_depth >= 1 && callee_depth <= 1024;
requires vm_depth == callee_depth;
requires vm_error == 0 && vm_finished == 0;
requires vm_fuel >= 0 && vm_fuel <= 1000000000000;
requires vm_steps >= 0 && vm_steps <= 0x7fffffffffffffff - vm_fuel;
requires output_size >= 16 && output_size <= 268435456 && (output_size & 15) == 0;
requires readable_bytes(output,output_size);
requires writable_bytes(vm_stack,524288);
requires writable_bytes(vm_local_memory,8388608);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_stack,524288);
requires disjoint_bytes(vm_frames,40960,vm_local_memory,8388608);
requires disjoint_bytes(vm_stack,524288,vm_local_memory,8388608);
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires callee_base >= 0 && callee_base <= vm_local_top && vm_local_top <= 8388608;
requires vm_local_base == callee_base;
requires (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
requires readable_bytes(vm_frames+(callee_depth-1)*40,32);
requires saved_pc == load64(vm_frames+(callee_depth-1)*40);
requires saved_base == load64(vm_frames+(callee_depth-1)*40+8);
requires saved_top == load64(vm_frames+(callee_depth-1)*40+16);
requires callee_floor == frame_saved_floor(vm_frames,callee_depth);
requires saved_base >= 0 && saved_base <= saved_top && saved_top <= 8388608;
requires (saved_base & 7) == 0 && (saved_top & 7) == 0;
requires callee_floor >= 0 && callee_floor <= vm_sp && (callee_floor & 7) == 0;
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below >= 0 && observed_below <= 524280;
requires observed_caller_local >= 0 && observed_caller_local <= 8388600;
modifies vm_acc,vm_sp,vm_pc,vm_fuel,vm_steps,vm_error,vm_depth,vm_local_base,vm_local_top,vm_finished,bytes(vm_stack,524288),bytes(vm_local_memory,8388608);
ensures result == 0;
ensures vm_fuel >= 0 && vm_fuel <= old(vm_fuel);
ensures vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_local_base >= 0 && vm_local_base <= vm_local_top && vm_local_top <= 8388608;
ensures (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
ensures vm_depth == callee_depth || (vm_depth == callee_depth-1 && vm_error == 0);
ensures vm_depth == callee_depth || (vm_pc == saved_pc && vm_local_base == saved_base && vm_local_top == saved_top && vm_sp == callee_floor && vm_finished == (saved_pc == -1));
ensures vm_depth != callee_depth || vm_error != 0 || vm_fuel == 0;
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
ensures observed_caller_local > callee_base - 8 || load64(vm_local_memory+observed_caller_local) == old(load64(vm_local_memory+observed_caller_local));
fn vm_execute_callee_body(callee_depth,callee_base,saved_pc,saved_base,saved_top,callee_floor,observed_frame,observed_below,observed_caller_local) {
    ghost let fuel0 = vm_fuel;
    ghost let callee_top = vm_local_top;
    ghost let saved_frame_word = 0;
    ghost let saved_below_word = 0;
    ghost let saved_caller_local_word = 0;
    proof {
        frame_stride_bounds(callee_depth);
        operand_frame_word_readable(vm_frames,observed_frame);
        saved_frame_word = load64(vm_frames+observed_frame);
        vm_frame_word_separate_from_region(vm_frames,40960,observed_frame,vm_stack,524288);
        vm_frame_word_separate_from_region(vm_frames,40960,observed_frame,vm_local_memory,8388608);
        vm_frame_slice_separate_from_region(vm_frames,40960,(callee_depth-1)*40,vm_stack,524288);
        vm_frame_slice_separate_from_region(vm_frames,40960,(callee_depth-1)*40,vm_local_memory,8388608);
        operand_stack_read_slot(vm_stack,observed_below);
        saved_below_word = load64(vm_stack+observed_below);
        vm_local_slot_readable(vm_local_memory,observed_caller_local);
        saved_caller_local_word = load64(vm_local_memory+observed_caller_local);
    }
    invariant vm_fuel >= 0 && vm_fuel <= fuel0;
    invariant vm_steps >= 0 && vm_steps <= 0x7fffffffffffffff - vm_fuel;
    invariant vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
    invariant vm_local_base >= 0 && vm_local_base <= vm_local_top && vm_local_top <= 8388608;
    invariant (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
    invariant vm_depth == callee_depth || (vm_depth == callee_depth-1 && vm_error == 0);
    invariant vm_depth != callee_depth || (vm_local_base == callee_base && vm_local_top == callee_top && vm_sp >= callee_floor && vm_finished == 0);
    invariant vm_depth == callee_depth || (vm_pc == saved_pc && vm_local_base == saved_base && vm_local_top == saved_top && vm_sp == callee_floor && vm_finished == (saved_pc == -1));
    invariant load64(vm_frames+observed_frame) == saved_frame_word;
    invariant observed_below > callee_floor - 8 || load64(vm_stack+observed_below) == saved_below_word;
    invariant observed_caller_local > callee_base - 8 || load64(vm_local_memory+observed_caller_local) == saved_caller_local_word;
    decreases vm_fuel, vm_error == 0;
    while !vm_finished && !vm_error && vm_depth == callee_depth && vm_fuel > 0 {
        ghost let prev_fuel = vm_fuel;
        ghost let prev_steps = vm_steps;
        ghost let prev_below = 0;
        ghost let prev_local = 0;
        proof {
            prev_below = load64(vm_stack+observed_below);
            prev_local = load64(vm_local_memory+observed_caller_local);
        }
        vm_callee_step(callee_depth,callee_base,saved_pc,saved_base,saved_top,callee_floor,observed_frame,observed_below,observed_caller_local);
        proof {
            vm_fuel_steps_advance(fuel0,prev_fuel,prev_steps,vm_fuel,vm_steps,vm_error);
            if observed_below <= callee_floor - 8 {
                ghost let next_below = load64(vm_stack+observed_below);
                vm_word_eq_chain(next_below,prev_below,saved_below_word);
            }
            if observed_caller_local <= callee_base - 8 {
                ghost let next_local = load64(vm_local_memory+observed_caller_local);
                vm_word_eq_chain(next_local,prev_local,saved_caller_local_word);
            }
        }
    }
    return 0;
}
