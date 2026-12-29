// flexscript verify compiler/proofs/elf-validator.flex --no-trusted --defer-memory-aliases --circuit-gates=524287
// Exercise the production reader, with read permissions for each input
// record. The range lemmas below connect the variable offsets to the file.
import "../native-validate.flex";
import "../native-layout.flex";
import "program-headers.flex";

requires size<121 || size>67108864 || readable_bytes(bytes,size);
modifies nothing;
ensures !result || (size>=121 && size<=67108864 && bytes>0);
ensures !result || (result==2 || result==3);
ensures !result || (load64(bytes)==0x00010102464c457f && !load64(bytes+8));
ensures !result || load64(bytes+16)==(0x1003e0000|result);
ensures !result || (!load64(bytes+40) && load64(bytes+48)==0x0038004000000000);
fn nv_check_type(bytes,size) {return nv_type(bytes,size);}

// One program header spans exactly 56 bytes. Check agreement in both
// directions, including p_paddr and the full-width flags and alignment.
requires readable_bytes(ph,56);
modifies nothing;
ensures result==(load64(ph)==(kind|(flags<<32)) && load64(ph+8)==offset
    && load64(ph+16)==address && load64(ph+24)==address
    && load64(ph+32)==filesz && load64(ph+40)==memsz && load64(ph+48)==alignment);
fn nv_check_segment(ph,kind,flags,offset,address,filesz,memsz,alignment) {
    return nv_segment(ph,kind,flags,offset,address,filesz,memsz,alignment);
}

requires writable_bytes(p,56);
modifies bytes(p,56);
ensures result==1;
fn nv_check_writer_record(p,kind,flags,offset,file,memory,alignment) {
    let end=nx_phdr(p,kind,flags,offset,file,memory,alignment);
    proof {assert end==p+56;}
    return nv_segment(p,kind,flags,offset,offset,file,memory,alignment);
}

// Lengths and entry addresses originate in untrusted 64-bit fields.
// In particular no positive result can put RX and RW on the same page.
requires size>=121 && size<=67108864;
ensures !result || (n>0 && n<=size-4096 && entry>=4096 && entry<4096+n);
ensures !result || (result>=8192 && result<=size-8 && !(result&4095));
ensures !result || (result>=4096+n && result<4096+n+4096);
ensures !result || (entry<result && result+(size-result)==size);
ensures result || n<=0 || n>size-4096 || entry<4096 || entry>=4096+n || ((4096+n+4095)&-4096)>size-8;
fn nv_check_span(size,n,entry) {return nv_rw_offset(size,n,entry);}

requires data>=8 && data<=67108864;
ensures !(result&4095);
ensures result>=data+4096 && result<data+8192;
fn nv_check_guard(data) {return nv_rw_memory(data);}

// Check page rounding one hexadecimal digit at a time above bit 11.
// This links the writer's absolute end to the reader's relative extent.
requires size>=8200 && size<=67108864 && rw>=8192 && rw<=size-8;
requires (rw&4095)==0;
ensures (((size-rw+4095)&(-4096))+4096)==((size+4095)&(-4096))+4096-rw;
lemma fn elf_reader_extent(size,rw) {
    let relative=((size-rw+4095)&(-4096))+4096;
    let absolute=((size+4095)&(-4096))+4096-rw;
    assert (relative&4095)==0 && (absolute&4095)==0;
    assert (relative&0xffff)==(absolute&0xffff);
    assert (relative&0xfffff)==(absolute&0xfffff);
    assert (relative&0xffffff)==(absolute&0xffffff);
    assert (relative&0xfffffff)==(absolute&0xfffffff);
    assert relative==absolute;
}

// Check that the RX length used by nx_headers reconstructs both
// the data offset and the guard extent used by the independent reader.
requires entry>=4096 && entry<end && end<=67108864;
requires size>=((end+4095)&(-4096))+8 && size<=67108864;
ensures result==((end+4095)&(-4096));
fn elf_prove_load_geometry(entry,end,size) {
    let rw=nx_page(end);
    assert end<=rw && rw<=size-8 && !(rw&4095);
    assert end-4096>0 && end-4096<=size-4096;
    assert entry<4096+(end-4096);
    let at=nv_rw_offset(size,end-4096,entry);
    assert at==rw;
    proof {elf_reader_extent(size,rw);}
    let memory=nv_rw_memory(size-rw);
    let guard=nx_guard_address(size);
    assert memory==guard+4096-rw;
    return at;
}

// Check acceptance and rejection of arbitrary triples of PT_LOAD records
// against the writer's field specification. The geometry proof above ties
// the reader's offset and extent calculations to the writer's formulas.
requires size>=8200 && size<=67108864;
requires readable_bytes(ph,168);
modifies nothing;
ensures result==1;
fn elf_prove_load_decision(ph,size,entry) {
    // Separate the two geometry rejections before comparing all 21 fields.
    // This leaves a single, unguarded page offset for the file-size checks.
    let n=load64(ph+88);
    if n<=0 || n>size-4096 || entry<4096 || entry>=4096+n {
        let invalid=nv_loads(ph,size,entry);
        assert !invalid;
        return 1;
    }
    let at=(4096+n+4095)&-4096;
    if at>size-8 {
        let short_file=nv_loads(ph,size,entry);
        assert !short_file;
        return 1;
    }
    assert at>=8192;
    let rw=nv_loads(ph,size,entry);
    let data=size-at;
    let extent=nv_rw_memory(data);
    let matches=elf_check_load_records(ph,n,at,data,extent);
    if matches {
        assert rw==at;
        // Check the two writable sizes while the field comparisons and
        // the page calculation are both available on this path.
        assert load64(ph+144)==size-at;
        assert load64(ph+152)==(((size-at+4095)&-4096)+4096);
    }else {assert !rw;}
    return 1;
}

// Three adjacent PT_LOAD records. The flag words force R, RX and RW.
// The accepted writable file range ends exactly at EOF.
requires size>=8200 && size<=67108864;
requires readable_bytes(ph,168);
modifies nothing;
ensures !result || (result>=8192 && result<=size-8 && !(result&4095));
ensures !result || (load64(ph)==0x400000001 && load64(ph+56)==0x500000001 && load64(ph+112)==0x600000001);
ensures !result || (!load64(ph+8) && !load64(ph+16) && load64(ph+32)==4096 && load64(ph+40)==4096);
ensures !result || (load64(ph+64)==4096 && load64(ph+72)==4096 && load64(ph+88)==load64(ph+96));
ensures !result || (entry>=4096 && entry<4096+load64(ph+88));
ensures !result || (load64(ph+88)>0 && load64(ph+88)<=size-4096);
ensures !result || result==((4096+load64(ph+88)+4095)&-4096);
ensures !result || load64(ph+120)==result;
ensures !result || load64(ph+128)==result;
fn nv_check_loads(ph,size,entry) {
    let n=load64(ph+88);
    let at=nv_rw_offset(size,n,entry);
    let rw=nv_loads(ph,size,entry);
    if rw {assert rw==at;}
    return rw;
}

requires readable_bytes(ph,56);
modifies nothing;
ensures !result || (load64(ph)==0x66474e551 && !load64(ph+8) && !load64(ph+16)
    && !load64(ph+24) && !load64(ph+32) && !load64(ph+40) && load64(ph+48)==16);
fn nv_check_stack(ph) {return nv_stack(ph);}

// PT_DYNAMIC lies inside a page-sized PT_GNU_RELRO starting at RW.
requires readable_bytes(ph,112);
modifies nothing;
ensures !result || (load64(ph)==0x600000002 && load64(ph+8)==rw && load64(ph+16)==rw);
ensures !result || (load64(ph+32)==192 && load64(ph+40)==192 && load64(ph+48)==8);
ensures !result || (load64(ph+56)==0x46474e552 && load64(ph+64)==rw && load64(ph+72)==rw);
ensures !result || (load64(ph+88)==4096 && load64(ph+96)==4096 && load64(ph+104)==1);
fn nv_check_relro(ph,rw) {return nv_relro(ph,rw);}

// Exactly three 24-byte Rela records, eager binding, PIE, then DT_NULL.
requires readable_bytes(p,192);
modifies nothing;
ensures !result || (load64(p+96)==7 && load64(p+104)==720);
ensures !result || (load64(p+112)==8 && load64(p+120)==72 && load64(p+128)==9 && load64(p+136)==24);
ensures !result || (load64(p+144)==30 && load64(p+152)==8);
ensures !result || (load64(p+160)==0x6ffffffb && load64(p+168)==0x08000001);
ensures !result || (!load64(p+176) && !load64(p+184));
fn nv_check_dynamic(p) {return nv_pie_tables(p);}

requires readable_bytes(p,72);
modifies nothing;
ensures !result || (load64(p)==rw+256 && load64(p+8)==0x100000006 && !load64(p+16));
ensures !result || (load64(p+24)==rw+264 && load64(p+32)==0x200000006 && !load64(p+40));
ensures !result || (load64(p+48)==rw+272 && load64(p+56)==0x300000006 && !load64(p+64));
fn nv_check_relocations(p,rw) {return nv_relocations(p,rw+256);}

// The four little-endian words cover /lib64/ld-linux-x86-64.so.2 and NUL.
requires readable_bytes(p,28);
modifies nothing;
ensures !result || (load64(p)==0x6c2f343662696c2f && load64(p+8)==0x2d78756e696c2d64);
ensures !result || (load64(p+16)==0x732e34362d363878 && load64(p+20)==0x00322e6f732e3436);
fn nv_check_interp(p) {return nv_interp(p);}

requires readable_bytes(p,42);
modifies nothing;
ensures !result || (load64(p)==0x006e65706f6c6400 && load64(p+8)==0x5f5f006d79736c64);
ensures !result || (load64(p+16)==0x6174735f6362696c && load64(p+24)==0x006e69616d5f7472);
ensures !result || (load64(p+32)==0x2e6f732e6362696c && load64(p+34)==0x00362e6f732e6362);
fn nv_check_names(p) {return nv_names(p);}

requires readable_bytes(p,128);
modifies nothing;
ensures !result || (!load64(p) && !load64(p+8) && !load64(p+16));
ensures !result || (load64(p+24)==0x1200000001 && !load64(p+32) && !load64(p+40));
ensures !result || (load64(p+48)==0x1200000008 && !load64(p+56) && !load64(p+64));
ensures !result || (load64(p+72)==0x120000000e && !load64(p+80) && !load64(p+88));
ensures !result || (load64(p+96)==0x400000001 && load64(p+104)==1 && load64(p+112)==0x300000002 && !load64(p+120));
fn nv_check_symbols(p) {return nv_symbols(p);}

requires size>=8200 && size<=67108864;
requires rw>=8192 && rw<=size-4104 && !(rw&4095);
ensures rw<=size-4096;
ensures rw+192<=rw+256;
ensures rw+280<=rw+4096;
ensures rw+4096<=size-8;
lemma fn nv_check_dynamic_offsets(size,rw) {
    assert rw<=67108864-4104;
    assert rw+4104<=size;
}

requires readable_bytes(page,4096);
ensures readable_bytes(page,192);
ensures readable_bytes(page+256,24);
lemma fn nv_check_got(page) {}

requires size>=8200 && size<=67108864;
requires rw>=8192 && rw<=size-4104 && !(rw&4095);
requires readable_bytes(bytes,size);
ensures readable_bytes(bytes+544,42);
ensures readable_bytes(bytes+592,128);
ensures readable_bytes(bytes+720,72);
ensures readable_bytes(bytes+rw,4096);
ensures readable_bytes(bytes+rw,192);
ensures readable_bytes(bytes+rw+256,24);
lemma fn nv_check_dynamic_ranges(bytes,size,rw) {
    nv_check_dynamic_offsets(size,rw);
    assert readable_bytes(bytes+rw,4096);
    nv_check_got(bytes+rw);
}

requires size>=808 && size<=67108864;
requires readable_bytes(bytes,size);
ensures readable_bytes(bytes+size-224,224);
ensures readable_bytes(bytes+size-256,28);
ensures readable_bytes(bytes+size-416,160);
ensures readable_bytes(bytes+size-488,72);
ensures readable_bytes(bytes+size-616,128);
ensures readable_bytes(bytes+size-664,42);
lemma fn nv_check_legacy_ranges(bytes,size) {}
