// Verify the actual stores performed by nx_headers, including exact flags
// and extents. Only the model buffer address is fixed. The entry point,
// executable length, and initialized data length remain symbolic.
import "../native-layout.flex";
import "../native-validate.flex";
import "program-headers.flex";

fn elf_header_matches(p,entry,count) {
    return load64(p)==0x00010102464c457f && load64(p+8)==0
        && load64(p+16)==0x00000001003e0003 && load64(p+24)==entry
        && load64(p+32)==64 && load64(p+40)==0
        && load64(p+48)==0x0038004000000000 && load64(p+56)==count;
}
fn elf_check_loads(ph,end,size) {
    let rw=nx_page(end);
    let guard=nx_guard_address(size);
    return elf_check_load_records(ph,end-4096,rw,size-rw,guard+4096-rw);
}

requires writable_bytes(4096,288);
requires entry>=4096 && entry<end && end<=268435456;
requires size>=((end+4095)&(-4096))+8 && size<=268435456;
reads bytes(4096,288);
modifies bytes(4096,288);
ensures result==4096+288;
fn elf_prove_static_headers(entry,end,size) {
    let after=nx_headers(4096,entry,end,size,0);
    let header=elf_header_matches(4096,entry,4);
    let loads=elf_check_loads(4096+64,end,size);
    let stack=elf_segment_matches(4096+232,0x6474e551,6,0,0,0,16);
    assert header && loads && stack;
    let kind=nv_type(4096,size);
    let accepted=nv_stack(4096+232);
    assert (kind==3)==(size<=67108864) && accepted;
    return after;
}

requires writable_bytes(4096,512);
requires entry>=4096 && entry<end && end<=268435456;
requires size>=((end+4095)&(-4096))+4104 && size<=268435456;
reads bytes(4096,512);
modifies bytes(4096,512);
ensures result==4096+512;
fn elf_prove_dynamic_headers(entry,end,size) {
    let after=nx_headers(4096,entry,end,size,1);
    let rw=nx_page(end);
    let header=elf_header_matches(4096,entry,8);
    let phdr=elf_segment_matches(4096+64,6,4,64,448,448,8);
    let interp=elf_segment_matches(4096+120,3,4,512,28,28,1);
    let loads=elf_check_loads(4096+176,end,size);
    let table=elf_segment_matches(4096+344,2,6,rw,192,192,8);
    let relro=elf_segment_matches(4096+400,0x6474e552,4,rw,4096,4096,1);
    let stack=elf_segment_matches(4096+456,0x6474e551,6,0,0,0,16);
    assert header && phdr && interp && loads && table && relro && stack;
    let kind=nv_type(4096,size);
    let sealed=nv_relro(4096+344,rw);
    let accepted=nv_stack(4096+456);
    assert (kind==3)==(size<=67108864) && sealed && accepted;
    return after;
}

requires writable_bytes(4096,128);
reads bytes(4096,128);
modifies bytes(4096,128);
ensures result==4096+128;
fn elf_prove_import_symbols() {
    let after=nx_symbols(4096);
    let ok=nv_symbols(4096);
    assert ok;
    return after;
}

// Check the writer against the independent release-image reader. The
// targets must also agree with the code emitter's three negative symbols.
requires writable_bytes(4096,72);
requires rw>=8192 && rw<=268435456-4104 && !(rw&4095);
reads bytes(4096,72);
modifies bytes(4096,72);
ensures result==4096+72;
fn elf_prove_loader_targets(rw) {
    let after=nx_relocations(4096,rw);
    let matches=nv_relocations(4096,rw+256);
    let open=nx_target(-2,rw+4096,rw+4104,1);
    let symbol=nx_target(-3,rw+4096,rw+4104,1);
    let start=nx_target(-4,rw+4096,rw+4104,1);
    assert matches && load64(4096)==open && load64(4120)==symbol && load64(4144)==start;
    return after;
}

requires writable_bytes(4096,192);
reads bytes(4096,192);
modifies bytes(4096,192);
ensures result==4096+192;
fn elf_prove_binding() {
    let after=nx_dynamic(4096);
    let matches=nv_pie_tables(4096);
    assert matches && load64(4096+152)==8 && load64(4096+168)==0x08000001;
    return after;
}
