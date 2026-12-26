// Stream an initialization segment followed by moof/mdat pairs. No seeking,
// file-size prediction or unbounded buffering. Both traf boxes use the start
// of their moof as the base, so the stream can be piped or sent over TCP.
import "mux_boxes.flex";
import "../../lib/net.flex";

fn vm_write(m,p,n) {
    if !n {return 1;}
    let fd=load64(m+8);let timeout=load64(m+32);let ok=0;
    if timeout {ok=tcp_write(fd,p,n,net_now()+timeout);}
    else {ok=file_atomic_write(fd,p,n);}
    if !ok {store64(m+24,1);return 0;}
    store64(m+40,load64(m+40)+n);return 1;
}
fn vm_init_segment(m) {
    let n=32+vm_header_bound(m,0,0);let head=alloc(n);if head<=0 {return 0;}
    let movie=vm_file_type(head,load64(m+120),1);let end=vm_movie(m,movie,1);
    let ok=end && vm_write(m,head,end-head);
    syscall(11,head,n,0,0,0,0);return ok;
}
fn vm_run(p,t,offset) {
    let n=load64(t+48);if !n {return p;}
    let video=load64(t)==1;let cts=video && load64(t+128);
    let traf=p;p=p+8;
    vid_box(p,"tfhd",16);vid_put32(p+8,0x20000);vid_put32(p+12,load64(t));p=p+16;
    let dts=load64(t+32)-(n-1)*load64(t+16)-load64(t+136);
    vid_box(p,"tfdt",20);store8(p+8,1);vid_put64(p+12,dts);p=p+20;
    let run=p;
    vid_put32(p+8,0x301+video*1024+cts*2048);vid_put32(p+12,n);
    vid_put32(p+16,offset);p=p+20;
    let i=0;
    while i<n {
        let e=vm_entry(t,i);p=vid_put32(vid_put32(p,load64(e+16)),load64(e+8));
        if video {
            let flags=0x1010000;if load64(e+32) {flags=0x2000000;}
            p=vid_put32(p,flags);
            if cts {p=vid_put32(p,load64(e+24));}
        }
        i=i+1;
    }
    vm_end(run,"trun",p);return vm_end(traf,"traf",p);
}
fn vm_reset_run(t) {
    store64(t+48,0);store64(t+72,0);return 1;
}
fn vm_flush(m) {
    let v=vm_video(m);let a=vm_audio(m);let nv=load64(v+48);let na=load64(a+48);
    if !nv && !na {return 1;}
    if load64(m+56)>=4294967295 {return 0;}
    let vb=load64(v+72);let ab=load64(a+72);
    let header=24+64*((nv!=0)+(na!=0))+nv*(12+4*(load64(v+128)!=0))+na*8;
    let p=alloc(header+8);if p<=0 {return 0;}
    let seq=load64(m+56)+1;
    vid_box(p,"moof",header);vid_box(p+8,"mfhd",16);vid_put32(p+20,seq);
    let q=vm_run(p+24,v,header+8);q=vm_run(q,a,header+8+vb);
    vid_box(q,"mdat",8+vb+ab);
    let ok=q==p+header && vm_write(m,p,header+8) &&
           vm_write(m,load64(v+56),vb) && vm_write(m,load64(a+56),ab);
    syscall(11,p,header+8,0,0,0,0);
    if !ok {return 0;}
    store64(m+56,seq);vm_reset_run(v);vm_reset_run(a);return 1;
}
fn video_mux_flush(m) {
    if m<=0 || !load64(m+16) || load64(m+24) || !load64(m+48) {return 0;}
    if !vm_flush(m) {store64(m+24,1);return 0;}
    return 1;
}
