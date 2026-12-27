// The native linker stores one 8-byte record per four-byte displacement.
import "native-layout.flex";

requires count>=0 && count<=67108864;
requires i>=0 && i<count;
ensures i*8>=0 && i*8<=count*8-8;
ensures i+1>0 && i+1<=count;
lemma fn nx_record_range(i,count) {
    assert i<=count-1;
    assert (i+1)*8==i*8+8;
    assert (i+1)*8<=count*8;
}

requires n>0 && n<=268435456-4096;
requires at>=4096 && at<=n+4096-4;
ensures at-4096>=0 && at-4096<=n-4;
ensures n>=4;
lemma fn nx_patch_range(at,n) {}

// Growing the packed reference table must leave space for the pending
// record. The largest image can have at most one site per four bytes.
fn nx_grow_capacity(cap,limit) {
    if cap<0 || cap>67108864 || limit<0 || limit>268435456 {return 0;}
    let next=cap*2;
    if !cap {next=4096;}
    if next>limit/4 {return 0;}
    return next;
}

requires capacity>0 && capacity<=67108864;
requires i>=0 && i<capacity;
requires writable_bytes(refs,capacity*8);
requires site>=4096 && site<=268435456;
requires symbol>= -4 && symbol<268435456;
reads bytes(refs+i*8,8);
modifies bytes(refs+i*8,8);
ensures result==i+1 && result<=capacity;
ensures (load64(refs+i*8)&0xffffffff)==site;
ensures (load64(refs+i*8)>>32)==symbol;
fn nx_put_record(refs,capacity,i,site,symbol) {
    proof {nx_record_range(i,capacity);}
    store64(refs+i*8,nx_record(site,symbol));
    return i+1;
}

// Zero means the packed record is invalid. No data, linkage or guard
// target in this format can reside at image offset zero.
fn nx_resolve_record(record,end,base,size,dynamic) {
    if !nx_site(nx_record_site(record),end) {return 0;}
    return nx_target(nx_record_symbol(record),base,size,dynamic);
}

// The code buffer starts at image offset 4096 and excludes all headers,
// padding and data. A record's site and target are both image offsets.
// No assumption about record contents is needed for memory safety. On
// rejection the caller discards the entire image, including prior patches.
requires n>0 && n<=268435456-4096;
requires size>=8200 && size<=268435456;
requires count>=0 && count<=67108864;
requires readable_bytes(refs,count*8);
requires writable_bytes(code,n);
reads bytes(refs,count*8),bytes(code,n);
modifies bytes(code,n);
ensures result==0 || result==1;
ensures count!=0 || result==1;
fn nx_patch_records(code,n,base,size,dynamic,refs,count) {
    let end=n+4096;
    let last=nx_guard_address(size);
    proof {assert last>=size && last<=268435456;}
    let i=0;
    invariant i>=0 && i<=count;
    invariant readable_bytes(refs,count*8);
    invariant writable_bytes(code,n);
    decreases count-i;
    while i<count {
        proof {nx_record_range(i,count);}
        let ref=load64(refs+i*8);
        let target=nx_resolve_record(ref,end,base,size,dynamic);
        if target<end || target>last {return 0;}
        let at=nx_record_site(ref);
        proof {
            nx_patch_range(at,n);
            assert target>=4096 && target<=268435456;
        }
        nx_store_disp(code+(at-4096),at,target);
        i=i+1;
    }
    return 1;
}
