// A byte-bounded recording of encoded samples. A record is a 48-byte
// header and a payload. Both may straddle the end. Nothing is pinned on
// the encoder side, and inserting a sample requires no allocations.
import "mux_boxes.flex";

// 0 capacity, 8 frame window, 16 oldest record, 24 occupied bytes,
// 32 evicted packets, 40..87 header scratch, 88..127 selection scratch,
// 128.. end circular data. The mux owns this mapping.
fn video_mux_replay(m,frames,bytes) {
    if m<=0 || load64(m+72) || frames<1 || frames>1000000 ||
       bytes<64 || bytes>536870912 {return 0;}
    let r=alloc(128+bytes);if r<=0 {return 0;}
    store64(r,bytes);store64(r+8,frames);store64(m+72,r);return 1;
}
fn vm_ring_free(m) {
    let r=load64(m+72);if r {syscall(11,r,128+load64(r),0,0,0,0);}
    return 0;
}
fn vm_ring_copy(r,offset,p,n,write) {
    let cap=load64(r);let at=offset%cap;let first=vid_min(n,cap-at);let base=r+128;
    if write {
        bytes_copy(base+at,p,first);
        if n>first {bytes_copy(base,p+first,n-first);}
    }else {
        bytes_copy(p,base+at,first);
        if n>first {bytes_copy(p+first,base,n-first);}
    }
    return p;
}
fn vm_record(r,offset) {return vm_ring_copy(r,offset,r+40,48,0);}
fn vm_ring_insert(r,t,p,n,duration,cts,key) {
    let cap=load64(r);let used=load64(r+24);let head=load64(r+16);
    let bytes=n+48;
    while used && used+bytes>cap {
        let q=vm_record(r,head);let evict=48+load64(q+8);
        used=used-evict;head=(head+evict)%cap;store64(r+32,load64(r+32)+1);
    }
    store64(r+16,head);
    // A packet larger than the ring is a gap. Discard its dependencies
    // and resume on a later IDR without affecting the main recording.
    if bytes>cap {store64(r+24,0);store64(r+32,load64(r+32)+1);return 0;}
    let q=r+40;store64(q,load64(t));store64(q+8,n);
    let dts=load64(t+32);
    if load64(t)==1 {dts=load64(t+40);cts=dts+(cts-load64(t+128))/load64(t+16);}
    store64(q+16,dts);store64(q+24,duration);store64(q+32,cts);store64(q+40,key);
    vm_ring_copy(r,head+used,q,48,1);vm_ring_copy(r,head+used+48,p,n,1);
    store64(r+24,used+bytes);return 1;
}
