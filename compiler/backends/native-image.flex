import "../native-relocate.flex";

// The direct emitter replays functions for register selection and shorter
// branches. Keep writable bytes separate even on the first pass, and rewind
// the corresponding data and relocation cursors when code is regenerated.
global nx_data=0;
global nx_used=0;
global nx_refs=0;
global nx_count=0;
global nx_capacity=0;
global nx_entry=0;
global nx_dispatch=0;
global nx_failure=0;

fn nx_begin() {
    if !nx_data {
        nx_data=alloc(output_limit);
        if nx_data<0 {fail("cannot allocate native data");}
    }
    // A nonempty RW file mapping also works for programs with no globals.
    nx_used=8;store64(nx_data,0);nx_count=0;
    while output_size<4096 {emit(0);}
    return 0;
}
fn nx_reserve(n) {
    if n<0 || n>output_limit-nx_used {fail("native data exceeds output limit");}
    let start=nx_used;nx_used=nx_used+n;
    return start;
}
fn nx_copy(src,n) {
    let at=nx_reserve(n);
    net_copy(nx_data+at,src,n);
    return at;
}
fn nx_word(value) {
    let at=nx_reserve(8);
    store64(nx_data+at,value);
    return at;
}
fn nx_byte(value) {
    let at=nx_reserve(1);
    store8(nx_data+at,value);
    return at;
}
fn nx_ref(symbol) {
    // At most one four-byte displacement per four emitted bytes. Pack the
    // output site and signed symbol into one word and grow only as needed.
    if nx_count==nx_capacity {
        let cap=nx_grow_capacity(nx_capacity,output_limit);
        if !cap {fail("too many native relocations");}
        let p=alloc(cap*8);
        if p<0 {fail("cannot allocate native relocations");}
        if nx_capacity {
            net_copy(p,nx_refs,nx_capacity*8);
            syscall(11,nx_refs,nx_capacity*8,0,0,0,0);
        }
        nx_refs=p;nx_capacity=cap;
    }
    if symbol< -4 || symbol>=output_limit {fail("invalid native data symbol");}
    nx_count=nx_put_record(nx_refs,nx_capacity,nx_count,output_size,symbol);
    emit32(0);
    return 0;
}
fn nx_finish() {
    let code_end=output_size;
    let size=nx_file_size(code_end,nx_used,ffi_dynamic,output_limit);
    if !size {fail("native ELF exceeds output limit");}
    let base=nx_data_base(code_end,ffi_dynamic);
    if !nx_patch_records(output+4096,code_end-4096,base,size,ffi_dynamic,nx_refs,nx_count) {
        fail("invalid native data relocation");
    }
    // Replay can leave dead instructions in the output arena. Never expose
    // them as linker padding or initialized data in the executable.
    while output_size<base {emit(0);}
    net_copy(output+base,nx_data,nx_used);
    if ffi_dynamic {ffi_metadata(base-4096);}
    nx_headers(output,nx_entry,code_end,size,ffi_dynamic);
    output_size=size;
    return 0;
}
