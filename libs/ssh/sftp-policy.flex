// Bounds shared by the tree walker, request scheduler and source checks.
import "sftp-packet.flex";

fn sf_options(recursive,resume,depth) {
    return (recursive==0 || recursive==1) && (resume==0 || resume==1)
        && depth>=1 && depth<=16;
}
// -1 is the only sentinel for an absent destination. A present file
// (including a zero-byte one) always needs explicit permission to resume.
fn sf_prefix(resume,existing,size) {
    if size<0 {return -1;}
    if existing== -1 {return 0;}
    if resume!=1 || existing<0 || existing>size {return -1;}
    return existing;
}
fn sf_charge(left,size) {
    if size<0 || size>left {return -1;}
    return left-size;
}
fn sf_node_type(flags,mode,size) {
    let kind=mode&0xf000;
    if !(flags&4) {return -1;}
    if kind==0x4000 || (kind==0x8000 && (flags&1) && size>=0) {return kind;}
    return -1;
}
fn sf_allow_node(source,dest,recursive,resume,level) {
    if dest && (resume!=1 || source!=dest) {return 0;}
    if source==0x8000 {return 1;}
    return source==0x4000 && recursive==1 && level>=0 && level<32;
}
fn sf_dirent_size(p,n) {
    if n<20 {return 0;}
    let record=load8(p+16)|(load8(p+17)<<8);
    if record<20 || record>n {return 0;}
    return record;
}
fn sf_child_size(parent,n) {
    if parent<1 || parent>4095 || n<1 || n>255 || n>4094-parent {return 0;}
    return parent+1+n;
}
fn sf_dot(p,n) {
    return (n==1 || n==2) && load8(p)==46 && (n==1 || load8(p+1)==46);
}
pure;
fn sf_name_byte(c) {return c>=32 && c!=47 && c!=92 && c!=127;}
requires n>=0 && n<=32768 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (n>=1 && n<=255 && !(n==1 && load8(p)==46)
    && !(n==2 && load8(p)==46 && load8(p+1)==46));
ensures !result || (sf_name_byte(load8(p)) && sf_name_byte(load8(p+n-1)));
fn sf_component(p,n) {
    if n<1 || n>255 || sf_dot(p,n) {return 0;}
    let i=0;
    invariant i>=0 && i<=n;
    invariant !i || (sf_name_byte(load8(p)) && sf_name_byte(load8(p+i-1)));
    decreases n-i;
    while i<n {
        if !sf_name_byte(load8(p+i)) {return 0;}
        i=i+1;
    }
    return 1;
}

// The scheduler asks for a free slot with -1, outside the wire range.
// An invalid reply (ID zero) can never match an unused or retired slot.
requires depth>=1 && depth<=16 && slots>0 && readable_bytes(slots,512);
reads bytes(slots,512);
modifies nothing;
ensures !result || (result>=slots && result-slots<=32*(depth-1) && ((result-slots)&31)==0);
ensures !result || (id== -1 && load64(result)==0)
    || (id>=1 && id<=0xffffffff && load64(result)==id);
fn sf_slot(slots,depth,id) {
    if id< -1 || !id || id>0xffffffff {return 0;}
    let target=id;if id== -1 {target=0;}
    let i=0;
    invariant i>=0 && i<=depth;
    decreases depth-i;
    while i<depth {
        let q=slots+i*32;
        if load64(q)==target {return q;}
        i=i+1;
    }
    return 0;
}
fn sf_pipe_id(c,writing) {
    let kind=sw_get8(c);
    let id=sw_get32(c);
    if !sw_ok(c) || (kind!=101 && (writing || kind!=103)) {return 0;}
    return id;
}
// Compute a short DATA retry within the original request, never past
// its right edge. Reject zero progress and unrepresentable offsets.
fn sf_retry(at,want,got) {
    if want<1 || want>32768 || got<1 || got>=want || at<0
        || at>0x7fffffffffffffff-want {return -1;}
    return at+got;
}
