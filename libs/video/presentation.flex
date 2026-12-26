// Compressed sample APIs stay in decode order. For reordered pictures
// retain both directions of the stable PTS permutation. The two tables
// double as merge-sort workspace during construction.
fn vid_make_order(r) {
    let n=video_frames(r);let i=1;
    while i<n && video_pts(r,i-1)<=video_pts(r,i) {i=i+1;}
    if i==n {return 1;}
    let q=alloc(416+16*n);if q<=0 {return 0;}
    let a=q+416;let b=a+n*8;
    i=0;while i<n {store64(a+8*i,i);i=i+1;}
    let width=1;
    while width<n {
        let start=0;
        while start<n {
            let mid=vid_min(start+width,n);let end=vid_min(start+2*width,n);
            let l=start;let h=mid;let dest=start;
            while dest<end {
                if h==end || (l<mid && video_pts(r,load64(a+8*l))<=video_pts(r,load64(a+8*h))) {
                    store64(b+8*dest,load64(a+8*l));l=l+1;
                }else {
                    store64(b+8*dest,load64(a+8*h));h=h+1;
                }
                dest=dest+1;
            }
            start=end;
        }
        let swap=a;a=b;b=swap;width=width*2;
    }
    i=0;while i<n {store64(b+8*load64(a+8*i),i);i=i+1;}
    store64(q,a);store64(q+8,b);store64(r+160,q);return 1;
}
fn video_sample_index(r,frame) {
    if !vid_entry(r,frame) {return -1;}
    let q=load64(r+160);if !q {return frame;}
    return load64(load64(q)+8*frame);
}
fn video_frame_index(r,sample) {
    if !vid_entry(r,sample) {return -1;}
    let q=load64(r+160);if !q {return sample;}
    return load64(load64(q+8)+8*sample);
}
fn video_frame_pts(r,frame) {return video_pts(r,video_sample_index(r,frame));}

// q+16 is the next compressed sample, q+24 the YUV buffer size.
// Each of 16 slots holds an index plus one (zero means free), a reusable
// CPU buffer and an optional cache tag. Tags never contain device pointers
// and are safe to discard or ignore if the decoder or GPU handle changes.
fn vid_reserve(q,bytes) {
    if bytes<=0 || (load64(q+24) && load64(q+24)!=bytes) {return 0;}
    let slot=q+32;
    while slot<q+416 && load64(slot) {slot=slot+24;}
    if slot>=q+416 || ((slot-q-32)/24+1)*bytes>268435456 {return 0;}
    let dst=load64(slot+8);
    if !dst {
        dst=alloc(bytes);if dst<=0 {return 0;}
        store64(slot+8,dst);store64(q+24,bytes);
    }
    store64(slot+16,0);return slot;
}
fn vid_release(q,i) {
    let slot=q+32;
    while slot<q+416 {
        if load64(slot)==i+1 {store64(slot,0);return slot;}
        slot=slot+24;
    }
    return 0;
}
fn vid_restart_order(r,sample) {
    let q=load64(r+160);
    if q {
        store64(q+16,sample);
        let slot=q+32;while slot<q+416 {store64(slot,0);slot=slot+24;}
    }
    return 1;
}
fn vid_drop_order(r) {
    let q=load64(r+160);if !q {return 0;}
    let slot=q+32;
    while slot<q+416 {
        if load64(slot+8) {syscall(11,load64(slot+8),load64(q+24),0,0,0,0);}
        slot=slot+24;
    }
    syscall(11,q,416+16*video_frames(r),0,0,0,0);return 0;
}
