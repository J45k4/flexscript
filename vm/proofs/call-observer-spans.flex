import "../call-locals.flex";
import "call-local-spans.flex";
import "call-frame-memory.flex";

// Derive the pointwise argument-copy and zero-fill observer grants and
// separations directly from the backing VM allocations established at startup.
// Two-hop containment (backing buffer -> selected call span -> observed word)
// preserves the exact base expressions used by vm_enter and vm_copy_call_locals.

requires frames_size >= 40 && frames_size <= 40960;
requires stack_size >= 8 && stack_size <= 524288;
requires frame_offset >= 0 && frame_offset <= frames_size - 40;
requires arg_offset >= 0 && arg_length >= 0 && arg_length <= 32768 && arg_offset <= stack_size - arg_length;
requires disjoint_bytes(frames,frames_size,stack,stack_size);
ensures disjoint_bytes(frames+frame_offset,40,stack+arg_offset,arg_length);
lemma fn vm_call_frame_record_separate_from_arguments_raw(frames,frames_size,frame_offset,stack,stack_size,arg_offset,arg_length) {}

requires depth >= 0 && depth < 1024;
requires count >= 0 && count <= 4096;
requires sp >= 0 && sp <= 524288 && count*8 <= sp;
requires disjoint_bytes(frames,40960,stack,524288);
ensures disjoint_bytes(frames+depth*40,40,stack+(sp-count*8),count*8);
lemma fn vm_call_frame_record_separate_from_arguments(frames,stack,depth,sp,count) {
    assert depth*40 >= 0 && depth*40 <= 40920;
    assert count*8 >= 0 && count*8 <= 32768;
    vm_call_argument_bounds(sp,count*8);
    vm_call_frame_record_separate_from_arguments_raw(frames,40960,depth*40,stack,524288,sp-count*8,count*8);
}

requires span_length >= 8 && span_length <= 32768;
requires offset >= 0 && offset <= span_length - 8;
requires disjoint_bytes(other,other_length,span,span_length);
ensures disjoint_bytes(other,other_length,span+offset,8);
lemma fn vm_call_span_word_separate_right(other,other_length,span,span_length,offset) {}

requires span_length >= 8 && span_length <= 32768;
requires offset >= 0 && offset <= span_length - 8;
requires disjoint_bytes(span,span_length,other,other_length);
ensures disjoint_bytes(span+offset,8,other,other_length);
lemma fn vm_call_span_word_separate_left(span,span_length,offset,other,other_length) {}

requires count >= 1 && count <= 4096;
requires observed >= 0 && observed < count;
requires sp >= 0 && sp <= 524288 && count*8 <= sp;
requires writable_bytes(stack,524288);
ensures readable_bytes(stack+(sp-count*8)+observed*8,8);
lemma fn vm_call_observed_argument_readable(stack,sp,count,observed) {
    vm_call_argument_span(stack,sp,count);
    vm_call_local_offset(observed,count);
    vm_call_local_readable(stack+(sp-count*8),count*8,observed*8);
}

requires slots >= 1 && slots <= 4096;
requires observed >= 0 && observed < slots;
requires local_top >= 0 && local_top <= 8388608 && local_top + slots*8 <= 8388608;
requires writable_bytes(locals,8388608);
ensures readable_bytes(locals+local_top+observed*8,8);
lemma fn vm_call_observed_local_readable(locals,local_top,slots,observed) {
    vm_call_destination_span(locals,local_top,slots);
    vm_call_local_offset(observed,slots);
    vm_call_local_writable(locals+local_top,slots*8,observed*8);
}

requires depth >= 0 && depth < 1024;
requires count >= 1 && count <= 4096;
requires observed >= 0 && observed < count;
requires sp >= 0 && sp <= 524288 && count*8 <= sp;
requires disjoint_bytes(frames,40960,stack,524288);
ensures disjoint_bytes(frames+depth*40,40,stack+(sp-count*8)+observed*8,8);
lemma fn vm_call_observed_argument_separate_from_frame(frames,stack,depth,sp,count,observed) {
    vm_call_frame_record_separate_from_arguments(frames,stack,depth,sp,count);
    vm_call_local_offset(observed,count);
    vm_call_span_word_separate_right(frames+depth*40,40,stack+(sp-count*8),count*8,observed*8);
}

requires count >= 1 && count <= slots && slots <= 4096;
requires observed >= 0 && observed < count;
requires sp >= 0 && sp <= 524288 && count*8 <= sp;
requires local_top >= 0 && local_top <= 8388608 && local_top + slots*8 <= 8388608;
requires disjoint_bytes(stack,524288,locals,8388608);
ensures disjoint_bytes(stack+(sp-count*8)+observed*8,8,locals+local_top,slots*8);
lemma fn vm_call_observed_argument_separate_from_locals(stack,locals,sp,local_top,count,slots,observed) {
    vm_call_spans_separated(stack,locals,sp,local_top,count,slots);
    vm_call_local_offset(observed,count);
    vm_call_span_word_separate_left(stack+(sp-count*8),count*8,observed*8,locals+local_top,slots*8);
}

// Checked specification reader for an observed argument word from the backing
// operand stack buffer.
requires count >= 1 && count <= 4096;
requires observed >= 0 && observed < count;
requires sp >= 0 && sp <= 524288 && count*8 <= sp;
requires writable_bytes(stack,524288);
modifies nothing;
ensures result == load64(stack+(sp-count*8)+observed*8);
spec fn vm_observed_argument_word(stack,sp,count,observed) {
    proof {vm_call_observed_argument_readable(stack,sp,count,observed);}
    return load64(stack+(sp-count*8)+observed*8);
}

// Checked specification reader for an observed local slot from the backing
// local memory buffer.
requires slots >= 1 && slots <= 4096;
requires observed >= 0 && observed < slots;
requires local_base >= 0 && local_base <= 8388608 && local_base + slots*8 <= 8388608;
requires writable_bytes(locals,8388608);
modifies nothing;
ensures result == load64(locals+local_base+observed*8);
spec fn vm_observed_local_word(locals,local_base,slots,observed) {
    proof {vm_call_observed_local_readable(locals,local_base,slots,observed);}
    return load64(locals+local_base+observed*8);
}

// Checked active-floor capacity predicate derived directly from backing frame
// buffer ownership, avoiding an explicit selected active-floor read premise.
requires depth >= 1 && depth < 1024;
requires writable_bytes(frames,40960);
modifies nothing;
spec fn vm_call_floor_available(frames,depth,sp,arity) {
    proof {call_frame_floor_readable(frames,depth);}
    let floor = load64(frames+(depth-1)*40+24);
    return floor >= 0 && floor <= sp && arity*8 <= sp - floor;
}
