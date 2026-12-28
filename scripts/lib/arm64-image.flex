// Read the emitted ARM64 ELF independently of the compiler backend.
import "native-harness.flex";

global ta_crossings=0;
fn ta_user_emulator() {
    let path=h_getenv("FLEXSCRIPT_QEMU_AARCH64");
    if path {return path;}
    path=h_executable("qemu-aarch64");
    if !h_exists(path) {path=h_executable("qemu-aarch64-static");}
    if h_exists(path) {return path;}
    h_print(1,"SKIP ARM64 raw execution (QEMU user emulator unavailable)\n");
    return 0;
}
fn ta_round(n) {return ((n+65535)/65536)*65536;}
fn ta_u32(p) {return load64(p)&0xffffffff;}
fn ta_put(p,word) {store64(p,(load64(p)&-4294967296)|word);return 0;}
fn ta_segment(file,size,index,flags) {
    let p=file+64+index*56;
    let off=load64(p+8);let bytes=load64(p+32);
    t_assert(load64(p)==(1|(flags<<32)) && load64(p+48)==65536,"bad PT_LOAD flags or alignment");
    t_assert(off>=0 && off%65536==0 && load64(p+16)==off && load64(p+24)==off &&
        off<size && bytes>0 && bytes<=size-off && load64(p+40)>=bytes,"bad PT_LOAD range or virtual address");
    return p;
}

// Independently decode all ADRP+ADD pairs, including the pair whose ADD
// crosses a 4 KiB architectural page. Every RET must follow a guard check.
fn ta_text(file,end,base,size) {
    let pc=65536;let frames=0;let saves=0;let returns=0;let guards=0;
    while pc<end {
        let p=file+pc;let op=ta_u32(p);
        if (op&0x9f000000)==0x90000000 {
            let reg=op&31;let add=ta_u32(p+4);
            h_assert(pc+8<=end && (add&0xffc003ff)==(0x91000000|(reg<<5)|reg),"malformed ADRP/ADD pair");
            let pages=(((op>>5)&0x7ffff)<<2)|((op>>29)&3);
            if pages>=1048576 {pages=pages-2097152;}
            let address=(pc/4096+pages)*4096+((add>>10)&4095);
            if reg==9 {
                h_assert(address==ta_round(size),"guard relocation missed the sealed page");
                guards=guards+1;
            }else {
                h_assert((reg==0 || reg==10) && address>=base && address<size,"static address outside data");
            }
            if pc%4096==4092 {ta_crossings=ta_crossings+1;}
        }
        if op==0xa9bf7bfd {frames=frames+1;}
        if op==0xf81f83a9 {
            h_assert(pc>=65548 && ta_u32(p-4)==0xf9400129 && (ta_u32(p-12)&0x9f00001f)==0x90000009,
                "frame does not save the process guard");
            saves=saves+1;
        }
        if op==0xd65f03c0 {
            h_assert(pc>=65584 && (ta_u32(p-48)&0x9f00001f)==0x90000009 &&
                load64(p-40)==0xf85f83aaf9400129 && load64(p-32)==0x540000a0eb09015f &&
                load64(p-24)==0xd2800bc8d2800fe0 && load64(p-16)==0xd4200000d4000001 &&
                load64(p-8)==0xa8c17bfd910003bf,"unguarded return or changed failure path");
            returns=returns+1;
        }
        pc=pc+4;
    }
    t_assert(frames>0 && frames==saves && returns>0 && guards==1+saves+returns,
        "guard coverage across startup, prologues and returns");
    return 0;
}
fn ta_headers(file,size) {
    t_assert(size>=131088 && load64(file)==0x10102464c457f && load64(file+16)==0x100b70003,
        "expected little-endian ELF64 ET_DYN EM_AARCH64");
    t_assert(load64(file+32)==64 && load64(file+48)==0x0038004000000000 &&
        load64(file+56)==0x0004000500400004,"unexpected ELF header sizes or counts");
    let ro=ta_segment(file,size,0,4);
    let rx=ta_segment(file,size,1,5);
    let rw=ta_segment(file,size,2,6);
    let stack=file+232;
    t_assert(load64(stack)==0x66474e551 && !load64(stack+32) && !load64(stack+40) &&
        load64(stack+48)==16,"expected non-executable PT_GNU_STACK");
    t_assert(!load64(ro+8) && load64(ro+32)==65536 && load64(ro+40)==65536,"bad read-only metadata");
    let end=65536+load64(rx+32);
    t_assert(load64(rx+8)==65536 && end%4==0 && load64(rx+32)==load64(rx+40) &&
        load64(file+24)==65536+16 && load64(file+24)<end,"bad RX extent or entry");
    let base=load64(rw+8);
    t_assert(base==ta_round(end) && base+load64(rw+32)==size && size-base>=16 &&
        base+load64(rw+40)==ta_round(size)+65536,"overlapping segments or missing zero-fill guard");
    let sh=load64(file+40);
    t_assert(sh>=288 && sh<=65536-320,"section table outside R mapping");
    let text=file+sh+64;let data=text+64;let bss=data+64;
    t_assert(load64(text+8)==6 && load64(text+16)==65536 && load64(text+24)==65536 &&
        load64(text+32)==end-65536 && load64(data+8)==3 && load64(data+16)==base &&
        load64(data+24)==base && load64(data+32)==size-base,"section/segment disagreement");
    t_assert(ta_u32(bss+4)==8 && load64(bss+8)==3 && load64(bss+16)==ta_round(size) &&
        load64(bss+32)==65536 && load64(bss+48)==65536,"expected dedicated guard in .bss");
    return rw;
}
// In the raw ABI every RET is a function return. Checked executables also
// contain runtime leaves, which use their own instruction validators.
fn ta_layout(file,size) {
    let rw=ta_headers(file,size);
    ta_text(file,65536+load64(file+152),load64(rw+8),size);
    return rw;
}
