// Independent directed-edge check. Each undirected edge must occur
// exactly twice, in opposite directions, even across cube boundaries.
fn pc_point_equal(a,b) {
    return load64(a)==load64(b) && load64(a+8)==load64(b+8) && load64(a+16)==load64(b+16);
}
fn pc_point_less(a,b) {
    if load64(a)!=load64(b) { return load64(a)<load64(b); }
    if load64(a+8)!=load64(b+8) { return load64(a+8)<load64(b+8); }
    return load64(a+16)<load64(b+16);
}
fn pc_point_hash(p) {
    let v=(load64(p)*19349663)^(load64(p+8)*73856093)^(load64(p+16)*83492791);
    return v^(v>>17);
}
fn pc_closed(out,n) {
    let size=2; while size<n*6 { size=size*2; }
    let table=alloc(size*24);
    if table<=0 { return 0; }
    let unmatched=0; let ok=1; let i=0;
    while i<n*3 && ok {
        let p=out+(i/3)*80; let a=p+(i%3)*24; let b=p+((i+1)%3)*24;
        let sign=1;
        if pc_point_less(b,a) { let t=a; a=b; b=t; sign=-1; }
        let k=(pc_point_hash(a)*1009+pc_point_hash(b))&(size-1);
        let slot=table+k*24;
        while load64(slot) && (!pc_point_equal(a,load64(slot)) || !pc_point_equal(b,load64(slot+8))) {
            k=(k+1)&(size-1); slot=table+k*24;
        }
        if !load64(slot) {
            store64(slot,a); store64(slot+8,b); store64(slot+16,sign); unmatched=unmatched+1;
        } else {
            if load64(slot+16)!= -sign { ok=0; }
            store64(slot+16,0); unmatched=unmatched-1;
        }
        i=i+1;
    }
    syscall(11,table,size*24,0,0,0,0);
    return ok && !unmatched;
}
