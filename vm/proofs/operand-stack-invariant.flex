import "operand-stack.flex";
import "frame-state.flex";

// Unified operand-stack and frame-return state-invariant transitions.
// These roots operate directly on the production vm_push, vm_pop, and
// vm_return helpers under complete buffer ownership and the shared cursor,
// alignment, and active-floor invariant established by initialization and
// call entry.

requires offset >= 0 && offset <= 524280;
requires writable_bytes(stack,524288);
ensures readable_bytes(stack+offset,8);
lemma fn operand_stack_read_slot(stack,offset) {}

requires cursor >= 8 && cursor <= 524288;
requires writable_bytes(stack,524288);
modifies nothing;
ensures result == load64(stack+(cursor-8));
spec fn operand_top_word(stack,cursor) {
    proof {operand_stack_read_slot(stack,cursor-8);}
    return load64(stack+(cursor-8));
}

requires depth >= 1 && depth <= 1024;
requires readable_bytes(frames,40960);
modifies nothing;
spec fn frame_floor_aligned(frames,depth,cursor) {
    proof {frame_top_permission(frames,depth);}
    let floor = load64(frames+(depth-1)*40+24);
    return floor >= 0 && floor <= cursor && (floor & 7) == 0;
}

requires cursor >= 0 && cursor <= 524288 && (cursor & 7) == 0;
requires floor >= 0 && floor <= cursor && (floor & 7) == 0;
requires cursor > floor;
ensures cursor >= 8;
ensures floor <= cursor-8;
ensures ((cursor-8) & 7) == 0;
lemma fn operand_aligned_pop_step(cursor,floor) {
    assert (cursor & 7) == 0;
    assert (floor & 7) == 0;
    assert cursor >= floor + 8;
}

requires cursor >= 0 && cursor < 524288 && (cursor & 7) == 0;
ensures cursor <= 524280;
ensures cursor + 8 <= 524288;
ensures ((cursor + 8) & 7) == 0;
lemma fn operand_aligned_push_step(cursor) {}

requires depth >= 1 && depth <= 1024;
requires readable_bytes(frames,40960);
ensures readable_bytes(frames+(depth-1)*40+24,8);
lemma fn operand_active_floor_readable(frames,depth) {
    proof {frame_top_permission(frames,depth);}
}

requires size_a >= 8 && size_a <= 40960;
requires size_b >= 8 && size_b <= 524288;
requires off_a >= 0 && off_a <= size_a-8;
requires off_b >= 0 && off_b <= size_b-8;
requires disjoint_bytes(a,size_a,b,size_b);
ensures disjoint_bytes(a+off_a,8,b+off_b,8);
lemma fn operand_word_separate_from_buffer(a,size_a,off_a,b,size_b,off_b) {}

requires cursor >= 8 && cursor <= 524280;
requires below >= 0 && below <= cursor-8;
requires writable_bytes(stack,524288);
ensures readable_bytes(stack+below,8);
ensures disjoint_bytes(stack+below,8,stack+cursor,8);
lemma fn operand_push_separate_from_below(stack,below,cursor) {
    assert cursor - below >= 8;
    assert disjoint_bytes(stack+below,8,0,0);
    assert disjoint_bytes(stack+cursor,8,0,0);
    assert (stack+cursor) - (stack+below) == cursor - below;
    assert (stack+cursor) - (stack+below) >= 8;
}

requires offset >= 0 && offset <= 40952;
requires readable_bytes(frames,40960);
ensures readable_bytes(frames+offset,8);
lemma fn operand_frame_word_readable(frames,offset) {}

// Unframed production vm_pop from full stack-buffer ownership.
requires vm_depth == 0;
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_error == 0;
requires writable_bytes(vm_stack,524288);
modifies vm_sp,vm_error;
ensures vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures (old(vm_sp) > 0) == (vm_error == 0);
ensures old(vm_sp) == 0 || (vm_error == 0 && vm_sp == old(vm_sp)-8 && result == old(operand_top_word(vm_stack,vm_sp)));
ensures old(vm_sp) > 0 || (vm_error == 4 && vm_sp == old(vm_sp) && result == 0);
fn operand_pop_unframed_buffer() {
    if !vm_sp {return operand_pop_empty();}
    proof {
        operand_aligned_pop_step(vm_sp,0);
        operand_stack_read_slot(vm_stack,vm_sp-8);
    }
    return operand_pop_root();
}

// Framed production vm_pop from full stack and frame buffer ownership.
requires vm_depth >= 1 && vm_depth <= 1024;
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_error == 0;
requires writable_bytes(vm_stack,524288);
requires readable_bytes(vm_frames,40960);
requires floor >= 0 && floor <= vm_sp && (floor & 7) == 0;
requires floor == frame_saved_floor(vm_frames,vm_depth);
modifies vm_sp,vm_error;
ensures vm_sp >= floor && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures (old(vm_sp) > floor) == (vm_error == 0);
ensures old(vm_sp) <= floor || (vm_error == 0 && vm_sp == old(vm_sp)-8 && result == old(operand_top_word(vm_stack,vm_sp)));
ensures old(vm_sp) > floor || (vm_error == 4 && vm_sp == old(vm_sp) && result == 0);
fn operand_pop_framed_buffer(floor) {
    proof {operand_active_floor_readable(vm_frames,vm_depth);}
    if vm_sp <= floor {return operand_pop_frame_empty();}
    proof {
        operand_aligned_pop_step(vm_sp,floor);
        operand_stack_read_slot(vm_stack,vm_sp-8);
    }
    return operand_pop_frame();
}

// Separate functional equalities so modular callers substitute vm_sp,
// vm_error, and result directly without introducing fresh branch variables.
requires vm_depth == 0;
requires vm_sp == 0;
modifies vm_error;
ensures result == 0;
ensures vm_error == 4;
fn operand_pop_empty_step() {return operand_pop_empty();}

requires vm_depth >= 1 && vm_depth <= 1024;
requires vm_sp >= 0 && vm_sp <= 524288;
requires readable_bytes(vm_frames+(vm_depth-1)*40+24,8);
requires load64(vm_frames+(vm_depth-1)*40+24) >= vm_sp;
modifies vm_error;
ensures result == 0;
ensures vm_error == 4;
fn operand_pop_frame_empty_step() {return operand_pop_frame_empty();}

requires vm_depth == 0;
requires vm_sp >= 8 && vm_sp <= 524288;
requires vm_error == 0;
requires readable_bytes(vm_stack+(vm_sp-8),8);
modifies vm_sp,vm_error;
ensures vm_sp == old(vm_sp)-8;
ensures vm_error == 0;
ensures result == old(load64(vm_stack+(vm_sp-8)));
fn operand_pop_root_step() {return operand_pop_root();}

requires vm_depth >= 1 && vm_depth <= 1024;
requires vm_sp >= 8 && vm_sp <= 524288;
requires vm_error == 0;
requires readable_bytes(vm_frames+(vm_depth-1)*40+24,8);
requires load64(vm_frames+(vm_depth-1)*40+24) >= 0 && load64(vm_frames+(vm_depth-1)*40+24) <= vm_sp-8;
requires readable_bytes(vm_stack+(vm_sp-8),8);
modifies vm_sp,vm_error;
ensures vm_sp == old(vm_sp)-8;
ensures vm_error == 0;
ensures result == old(load64(vm_stack+(vm_sp-8)));
fn operand_pop_frame_step() {return operand_pop_frame();}

// Unified production vm_pop across both unframed (depth 0) and framed
// (depth 1..1024) states from full backing-buffer ownership.
requires vm_depth >= 0 && vm_depth <= 1024;
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_error == 0;
requires writable_bytes(vm_stack,524288);
requires readable_bytes(vm_frames,40960);
requires vm_depth == 0 || frame_floor_aligned(vm_frames,vm_depth,vm_sp);
modifies vm_sp,vm_error;
ensures vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_depth == 0 || vm_sp >= old(load64(vm_frames+(vm_depth-1)*40+24));
ensures vm_error == 0 || vm_error == 4;
ensures vm_error == 0 || (vm_sp == old(vm_sp) && result == 0);
ensures vm_error != 0 || vm_sp == old(vm_sp)-8;
ensures vm_error != 0 || result == old(operand_top_word(vm_stack,vm_sp));
ensures (vm_error == 0) == ((vm_depth == 0 && old(vm_sp) > 0) || (vm_depth != 0 && old(vm_sp) > old(load64(vm_frames+(vm_depth-1)*40+24))));
fn operand_pop_buffer() {
    let floor = 0;
    if vm_depth {
        proof {operand_active_floor_readable(vm_frames,vm_depth);}
        floor = load64(vm_frames+(vm_depth-1)*40+24);
    }
    let out = 0;
    if vm_sp <= floor {
        if !vm_depth {out = operand_pop_empty_step();}
        else {out = operand_pop_frame_empty_step();}
    } else {
        proof {
            operand_aligned_pop_step(vm_sp,floor);
            operand_stack_read_slot(vm_stack,vm_sp-8);
        }
        if !vm_depth {out = operand_pop_root_step();}
        else {out = operand_pop_frame_step();}
    }
    return out;
}

// Unified production vm_push under the shared state invariant. Preserves
// alignment, active-floor ordering, every frame word, and every stack word
// below the incoming cursor (including all caller operands below the floor).
requires vm_depth >= 0 && vm_depth <= 1024;
requires vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
requires vm_error == 0;
requires writable_bytes(vm_stack,524288);
requires readable_bytes(vm_frames,40960);
requires disjoint_bytes(vm_frames,40960,vm_stack,524288);
requires floor >= 0 && floor <= vm_sp && (floor & 7) == 0;
requires (vm_depth == 0 && floor == 0) || (vm_depth != 0 && floor == frame_saved_floor(vm_frames,vm_depth));
requires observed_frame >= 0 && observed_frame <= 40952;
requires observed_below == -1 || (observed_below >= 0 && observed_below <= vm_sp-8);
modifies vm_sp,vm_error,bytes(vm_stack,524288);
ensures result == 0 || result == 1;
ensures (old(vm_sp) < 524288) == (result == 1);
ensures result == 0 || (vm_error == 0 && vm_sp == old(vm_sp)+8);
ensures result == 0 || load64(vm_stack+old(vm_sp)) == old(value);
ensures result != 0 || (vm_error == 4 && vm_sp == old(vm_sp));
ensures vm_sp >= floor && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_depth == 0 || frame_saved_floor(vm_frames,vm_depth) == floor;
ensures load64(vm_frames+observed_frame) == old(load64(vm_frames+observed_frame));
ensures observed_below == -1 || load64(vm_stack+observed_below) == old(load64(vm_stack+observed_below));
fn operand_push_invariant(value,floor,observed_frame,observed_below) {
    proof {
        operand_frame_word_readable(vm_frames,observed_frame);
        if observed_below != -1 {
            operand_stack_read_slot(vm_stack,observed_below);
        }
    }
    if vm_sp >= 524288 {return operand_push_full(value);}
    proof {
        operand_aligned_push_step(vm_sp);
        operand_stack_slot_permission(vm_stack,vm_sp);
        operand_word_separate_from_buffer(vm_frames,40960,observed_frame,vm_stack,524288,vm_sp);
        if vm_depth {
            frame_stride_bounds(vm_depth);
            operand_word_separate_from_buffer(vm_frames,40960,(vm_depth-1)*40+24,vm_stack,524288,vm_sp);
        }
        if observed_below != -1 {
            operand_push_separate_from_below(vm_stack,observed_below,vm_sp);
        }
    }
    return operand_push_slot(value);
}

// Unified production vm_return across all valid depths 1..1024, preserving
// the shared cursor, alignment, metadata-bounds, and active-floor invariant.
requires vm_depth >= 1 && vm_depth <= 1024;
requires readable_bytes(vm_frames,40960);
requires vm_depth == 1 || frame_floor_chain(vm_frames,vm_depth);
requires vm_depth == 1 || (frame_saved_floor(vm_frames,vm_depth-1) & 7) == 0;
requires vm_error == 0 && vm_finished == 0;
requires code_size >= 16 && (code_size & 15) == 0;
requires load64(vm_frames+(vm_depth-1)*40) == -1 || (load64(vm_frames+(vm_depth-1)*40) >= 0 && load64(vm_frames+(vm_depth-1)*40) <= code_size && (load64(vm_frames+(vm_depth-1)*40) & 15) == 0);
requires load64(vm_frames+(vm_depth-1)*40+8) >= 0 && load64(vm_frames+(vm_depth-1)*40+8) <= load64(vm_frames+(vm_depth-1)*40+16);
requires (load64(vm_frames+(vm_depth-1)*40+8) & 7) == 0;
requires load64(vm_frames+(vm_depth-1)*40+16) <= 8388608 && (load64(vm_frames+(vm_depth-1)*40+16) & 7) == 0;
requires load64(vm_frames+(vm_depth-1)*40+24) >= 0 && load64(vm_frames+(vm_depth-1)*40+24) <= 524288 && (load64(vm_frames+(vm_depth-1)*40+24) & 7) == 0;
modifies vm_depth,vm_pc,vm_local_base,vm_local_top,vm_sp,vm_finished;
ensures result == 0 && vm_error == 0;
ensures vm_depth == old(vm_depth)-1 && vm_depth >= 0 && vm_depth <= 1023;
ensures vm_pc == old(load64(vm_frames+(vm_depth-1)*40));
ensures vm_local_base == old(load64(vm_frames+(vm_depth-1)*40+8));
ensures vm_local_top == old(load64(vm_frames+(vm_depth-1)*40+16));
ensures vm_sp == old(load64(vm_frames+(vm_depth-1)*40+24));
ensures vm_local_base >= 0 && vm_local_base <= vm_local_top && vm_local_top <= 8388608;
ensures (vm_local_base & 7) == 0 && (vm_local_top & 7) == 0;
ensures vm_sp >= 0 && vm_sp <= 524288 && (vm_sp & 7) == 0;
ensures vm_depth == 0 || frame_floor_aligned(vm_frames,vm_depth,vm_sp);
ensures vm_pc == -1 || (vm_pc >= 0 && vm_pc <= code_size && (vm_pc & 15) == 0);
ensures vm_finished == (vm_pc == -1);
fn frame_return_invariant(code_size) {
    return frame_return_buffer();
}
