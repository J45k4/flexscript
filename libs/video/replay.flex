// Save a decodable suffix of the circular buffer without re-encoding.
// The snapshot is synchronous and independent of the primary output.
// A file is published only after both selected tracks are complete.
import "mux.flex";

fn vrp_tick(v,a,i) {
    return (i*load64(v+16)*load64(a+8)+load64(v+8)/2)/load64(v+8)+load64(a+128);
}
// Keep the preceding AAC hop for overlap, even at a cut inside a packet.
// The new elst removes the overlap and any samples before the exact cut.
fn vrp_base(tick) {
    if tick<1024 {return 0;}
    return ((tick>>10)-1)<<10;
}
// r+88..127 holds the first video index, end index, first audible tick,
// exclusive end tick and first audio packet DTS. A snapshot taken mid-GOP
// stops at the last complete presentation group with available audio.
fn vrp_select(m,r) {
    let v=vm_video(m);let a=vm_audio(m);let frames=load64(v+40);
    let at=load64(r+16);let stop=at+load64(r+24);let sound=load64(a)!=0;
    let first_audio=0;
    if sound {
        let j=at;first_audio= -1;
        while j<stop && first_audio<0 {
            let e=vm_record(r,j);if load64(e)==2 {first_audio=load64(e+16);}
            j=j+48+load64(e+8);
        }
        if first_audio<0 {return 0;}
    }
    let start= -1;let end=0;let last= -1;
    while at<stop {
        let q=vm_record(r,at);at=at+48+load64(q+8);
        if load64(q)==1 {
            let i=load64(q+16);let pts=load64(q+32);
            if start<0 && load64(q+40) && i>=frames-load64(r+8) &&
               (!sound || vrp_base(vrp_tick(v,a,i))>=first_audio) {start=i;}
            if start>=0 {
                if pts>last {last=pts;}
                if last==i && (!sound || vrp_tick(v,a,i+1)<=load64(a+32)) {end=i+1;}
            }
        }
    }
    if start<0 || end<=start {return 0;}
    store64(r+88,start);store64(r+96,end);
    if sound {
        let first=vrp_tick(v,a,start);
        store64(r+104,first);store64(r+112,vrp_tick(v,a,end));store64(r+120,vrp_base(first));
    }
    return end-start;
}
fn video_mux_replay_frames(m) {
    if m<=0 || load64(m+24) || !load64(m+72) {return 0;}
    return vrp_select(m,load64(m+72));
}
fn vrp_emit(out,r,q,at) {
    let n=load64(q+8);let dts=load64(q+16);let duration=load64(q+24);
    let video=load64(q)==1;
    if video {
        if dts<load64(r+88) || dts>=load64(r+96) {return 1;}
    }else {
        if dts<load64(r+120) || dts>=load64(r+112) {return 1;}
        duration=vid_min(duration,load64(r+112)-dts);
    }
    let offset=(at+48)%load64(r);let p=r+128+offset;let temp=0;
    if n>load64(r)-offset {
        temp=alloc(n);if temp<=0 {return 0;}
        p=vm_ring_copy(r,offset,temp,n,0);
    }
    let ok=0;
    if video {ok=video_mux_video(out,p,n,load64(q+40),load64(q+32)-load64(r+88));}
    else {ok=video_mux_audio(out,p,n,duration);}
    if temp {syscall(11,temp,n,0,0,0,0);}
    return ok;
}
// A recording may still have no final directory entry. Compare the parent
// directories and basenames so ./take.mp4 cannot alias take.mp4 even then.
fn vrp_directory(path,n,scratch,out) {
    if !n {return !syscall(262,-100,".",out,0,0,0);}
    bytes_copy(scratch,path,n);store8(scratch+n,0);
    return !syscall(262,-100,scratch,out,0,0,0);
}
fn vrp_distinct(path,n,other) {
    let m=file_atomic_len(other,4064+31);if m<=0 {return 0;}
    let a=n;let b=m;
    while a && load8(path+a-1)!=47 {a=a-1;}
    while b && load8(other+b-1)!=47 {b=b-1;}
    if n-a!=m-b || bytes_common_prefix(path+a,other+b,n-a)!=n-a {return 1;}
    if a==b && bytes_common_prefix(path,other,a)==a {return 0;}
    let buf=alloc(4384);if buf<=0 {return 0;}
    let p=buf+4096;let q=p+144;
    let ok=vrp_directory(path,a,buf,p) && vrp_directory(other,b,buf,q) &&
           (load64(p)!=load64(q) || load64(p+8)!=load64(q+8));
    syscall(11,buf,4384,0,0,0,0);return ok;
}
// Return the complete but unpublished mux. The integrated encoder may
// still adjust its own parameter sets to the bitrate of this short cut.
fn vrp_snapshot(m,path) {
    let frames=video_mux_replay_frames(m);if !frames {return 0;}
    let n=file_atomic_len(path,4064);
    if n<=0 || !vm_output_allowed(m,path) || (load64(m+16)==1 &&
       (!vrp_distinct(path,n,m+128) || !vrp_distinct(path,n,m+4224))) {return 0;}
    let v=vm_video(m);let a=vm_audio(m);let r=load64(m+72);
    let out=video_mux_create(load64(m+120),load64(v+112),load64(v+120),load64(v+8),
                             load64(v+16),frames,load64(v+96),load64(v+104));
    if !out {return 0;}
    if !video_mux_reorder(out,load64(v+128)/load64(v+16)) ||
       (load64(a) && !video_mux_aac(out,load64(a+96),load64(a+104),load64(a+120),
                                   load64(r+104)-load64(r+120),load64(r+112)-load64(r+104))) ||
       !video_mux_file(out,path,0) {return video_mux_abort(out);}
    let at=load64(r+16);let end=at+load64(r+24);
    while at<end {
        let q=vm_record(r,at);
        if !vrp_emit(out,r,q,at) {return video_mux_abort(out);}
        at=at+48+load64(q+8);
    }
    return out;
}
fn video_mux_save(m,path) {return video_mux_close(vrp_snapshot(m,path));}
