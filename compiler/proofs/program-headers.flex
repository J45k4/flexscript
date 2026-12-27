// Shared field specification for the ELF writer and release reader. Check
// type and flags independently, including the normally unused p_paddr.
fn elf_segment_matches(p,kind,flags,off,file,memory,alignment) {
    return (load64(p)&0xffffffff)==kind && (load64(p)>>32)==flags
        && load64(p+8)==off && load64(p+16)==off && load64(p+24)==off
        && load64(p+32)==file && load64(p+40)==memory && load64(p+48)==alignment;
}
fn elf_check_load_records(ph,n,rw,data,extent) {
    let ro_ok=elf_segment_matches(ph,1,4,0,4096,4096,4096);
    let rx_ok=elf_segment_matches(ph+56,1,5,4096,n,n,4096);
    let rw_ok=elf_segment_matches(ph+112,1,6,rw,data,extent,4096);
    return ro_ok && rx_ok && rw_ok;
}
