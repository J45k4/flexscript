// Store native IR literals in the writable pool. Ordinary writable literals
// retain per-site storage. Explicit shared mode interns identical byte strings.
global ni_literal_shared=0;
global ni_literal_entries=0;
global ni_literal_count=0;
global ni_literal_capacity=0;
global ni_literal_table=0;
global ni_literal_mask=0;
fn ni_literals_prepare() {
    let count=0;let pc=0;while pc<ni_size {if load64(ni_code+pc)==28 {count=count+1;}pc=pc+16;}
    ni_literal_capacity=count;ni_literal_count=0;
    let capacity=16;while capacity<count*2 {capacity=capacity*2;}
    ni_literal_mask=capacity-1;ni_literal_table=alloc(capacity*8);
    ni_literal_entries=alloc(count*32+32);
    if ni_literal_table<0 || ni_literal_entries<0 {fail("cannot allocate native literal pool");}return 0;
}
fn ni_literal_entry(arg) {
    let offset=arg&4294967295;let count=arg>>32;let hash=(offset*2654435761)&0xffffffff;
    if ni_literal_shared {hash=2166136261;let i=0;while i<count {hash=((hash^load8(vm_heap+offset+i))*16777619)&0xffffffff;i=i+1;}}
    let slot=hash&ni_literal_mask;let looking=1;
    while looking {
        let index=load64(ni_literal_table+slot*8);
        if !index {
            if ni_literal_count>=ni_literal_capacity {fail("native literal pool exceeds IR literal count");}
            index=ni_literal_count;ni_literal_count=index+1;let entry=ni_literal_entries+index*32;
            store64(entry,offset);store64(entry+8,count);store64(entry+24,hash);store64(ni_literal_table+slot*8,index+1);return index;
        }
        index=index-1;let entry=ni_literal_entries+index*32;
        if load64(entry+8)==count && load64(entry+24)==hash {
            if (!ni_literal_shared && load64(entry)==offset) || (ni_literal_shared && equal(vm_heap+offset,count,vm_heap+load64(entry),count)) {return index;}
        }slot=(slot+1)&ni_literal_mask;
    }return 0;
}
fn ni_literal_reference(arg) {
    // Pool entries survive a shorter branch replay. Only their code
    // references need to be recorded again at the new instructions.
    let index=ni_literal_entry(arg);
    let entry=ni_literal_entries+index*32;
    if !load64(entry+16) {
        let address=nx_copy(vm_heap+load64(entry),load64(entry+8));
        if nm_checked {address=nm_literal(address,load64(entry+8));}
        store64(entry+16,address);
    }
    if nm_checked {return immediate(load64(entry+16));}
    emit(72);emit(141);emit(5);
    return nx_ref(load64(entry+16));
}
