// Timestamped AVC/HEVC/AV1 + optional AAC-LC muxer for MP4 and fMP4.
// Configure tracks, start a file or stream, submit in decode order and
// close or abort exactly once. Times passed to video_mux_video are frame
// indices, audio durations are PCM samples per channel.
import "mux_fragments.flex";
import "replay_ring.flex";
import "hevc.flex";
import "av1_packet.flex";
import "aac.flex";

// Compatible with the AVC parser and vid_finish in mp4_write.flex.
// 0 allocation, 8 fd, 16 sink (0 unset, 1 atomic file, 2 borrowed fd,
// 3 owned TCP connection, 4 replay only), 24 sticky failure, 32 socket timeout in ms,
// 40 bytes sent, 48 fragment size in video frames, 56 fragment sequence,
// 64 payload position for ordinary files, 72 optional compressed replay ring,
// 80..112 AVC parameters, 120 codec, 128..8319 paths, 8320..8447 slice,
// 8448 video, 8608 audio, 8768 next missing PTS, 8776 pending PTS mask,
// 8784 syntax state, 8800 ASC, 8864 avcC/hvcC/av1C and optional syntax state.
fn vm_free_track(t) {
    if load64(t+56) {syscall(11,load64(t+56),load64(t+64),0,0,0,0);}
    if load64(t+80) {syscall(11,load64(t+80),load64(t+88),0,0,0,0);}
    return 0;
}
fn vm_finish(m,ok) {
    vm_ring_free(m);
    vm_free_track(vm_video(m));vm_free_track(vm_audio(m));
    let mode=load64(m+16);
    if mode==1 {return vid_finish(m,ok);}
    if mode==3 && tcp_close(load64(m+8))!=0 {ok=0;}
    syscall(11,m,load64(m),0,0,0,0);return ok;
}
fn video_mux_abort(m) {if m>0 {vm_finish(m,0);}return 0;}
fn video_mux_create(codec,w,h,rate,scale,frames,config,len) {
    if (codec!=VIDEO_AVC && codec!=VIDEO_HEVC && codec!=VIDEO_AV1) || !video_bound(VIDEO_QTRLE,w,h) ||
       ((w|h)&1) || rate<1 || rate>2147483647 || scale<1 || scale>4294967295 ||
       frames<0 || frames>1000000 || frames*scale>4294967295 ||
       config<=0 || len<6 || (codec!=VIDEO_AV1 && len<17) || len>1048576 {return 0;}
    let total=8864+((len+7)& -8);
    if codec==VIDEO_HEVC {total=total+HEVC_STATE_BYTES+len;}
    if codec==VIDEO_AV1 {total=total+320;}
    let m=alloc(total);if m<=0 {return 0;}
    store64(m,total);store64(m+120,codec);
    let v=vm_video(m);let c=m+8864;bytes_copy(c,config,len);
    store64(v,1);store64(v+8,rate);store64(v+16,scale);store64(v+24,frames*scale);
    store64(v+96,c);store64(v+104,len);store64(v+112,w);store64(v+120,h);
    if codec==VIDEO_AVC {
        if len>131085 || !vid_mp4_config(m,w,h,c,len) {return video_mux_abort(m);}
    }else if codec==VIDEO_AV1 {
        let d=m+total-320;store64(m+8784,d);
        if !vid_av1_config(d,c,len,w,h) {return video_mux_abort(m);}
        vid_put16(v+144,video_av1_primaries(d));vid_put16(v+146,video_av1_transfer(d));
        vid_put16(v+148,video_av1_matrix(d));store64(v+152,video_av1_full_range(d));
    }else {
        let b=m+total-len-HEVC_STATE_BYTES;store64(m+8784,b);
        store64(b+32,w);store64(b+40,h);
        if len<23 || !hevc_config(b,c,len,b+HEVC_STATE_BYTES) ||
           load64(b+240)!=4 {return video_mux_abort(m);}
        store64(v+144,hevc_is_hdr10(b));store64(v+152,hevc_full_range(b));
    }
    return m;
}
// Offset every composition time by the maximum decode lead and trim it
// with an edit. Unsigned ctts/trun entries avoid a one-frame A/V shift in
// players that handle negative offsets differently in fragmented media.
fn video_mux_reorder(m,lead) {
    if m<=0 || load64(m+16) || lead<0 || lead>16 {return 0;}
    let v=vm_video(m);let shift=lead*load64(v+16);
    if shift>2147483647 {return 0;}
    store64(v+128,shift);return 1;
}
fn video_mux_aac(m,config,len,bitrate,delay,samples) {
    if m<=0 || load64(m+16) || config<=0 || len<2 || len>64 || bitrate<0 ||
       bitrate>1152000 || delay<0 || delay>65535 || samples<0 || samples>1024000000-delay {return 0;}
    let a=vm_audio(m);if load64(a) {return 0;}
    let b=aac_open(config,len);if !b {return 0;}
    store64(a,2);store64(a+8,aac_rate(b));store64(a+16,1024);store64(a+24,samples);
    store64(a+96,m+8800);store64(a+104,len);bytes_copy(m+8800,config,len);
    store64(a+112,aac_channels(b));store64(a+120,bitrate);store64(a+128,delay);
    aac_close(b);return 1;
}
fn vm_start(m,fd,mode,fragment,timeout) {
    store64(m+8,fd);store64(m+16,mode);store64(m+32,timeout);store64(m+48,fragment);
    if fragment {return vm_init_segment(m);}
    let v=vm_video(m);let a=vm_audio(m);let offset=48;
    // Reserve room only when both final counts are known. With no count
    // we append moov on close. Neither layout moves existing media.
    if load64(v+24) && (!load64(a) || load64(a+24)) {
        let nv=load64(v+24)/load64(v+16);
        let na=(load64(a+24)+load64(a+128)+1023)/1024;
        let bound=vm_header_bound(m,nv,na);if !bound {return 0;}
        offset=offset+bound;
    }
    store64(m+64,offset);store64(m+40,offset);
    return syscall(8,fd,offset,0,0,0,0)==offset;
}
fn vm_output_allowed(m,path) {
    let a=vm_audio(m);
    if !load64(a+144) && !load64(a+152) {return 1;}
    let buf=alloc(144);if buf<=0 {return 0;}
    let result=syscall(262,-100,path,buf,0,0,0);
    let ok=result== -2 || (!result && (load64(buf)!=load64(a+144) || load64(buf+8)!=load64(a+152)));
    syscall(11,buf,144,0,0,0,0);return ok;
}
fn video_mux_file(m,path,fragment) {
    if m<=0 || load64(m+16) || fragment<0 || fragment>1000000 {return 0;}
    let n=file_atomic_len(path,4064);if n<=0 || !vm_output_allowed(m,path) {return 0;}
    bytes_copy(m+128,path,n+1);
    let fd=file_atomic_begin(m+128,m+4224);if fd<0 {return 0;}
    if !vm_start(m,fd,1,fragment,0) {store64(m+24,1);return 0;}
    return 1;
}
// A zero timeout selects a blocking file descriptor (pipe or stdout).
// With a positive timeout the fd must be a nonblocking connected socket.
// The caller retains ownership even on error.
fn video_mux_stream(m,fd,fragment,timeout) {
    if m<=0 || load64(m+16) || fd<0 || fragment<1 || fragment>1000000 ||
       timeout<0 || timeout>3600000 {return 0;}
    if !vm_start(m,fd,2,fragment,timeout) {store64(m+24,1);return 0;}
    return 1;
}
fn video_mux_connect(m,host,service,fragment,timeout) {
    if m<=0 || load64(m+16) || host<=0 || service<=0 || fragment<1 ||
       fragment>1000000 || timeout<1 || timeout>3600000 {return 0;}
    let fd=tcp_connect(host,service,timeout);if fd<0 {return 0;}
    if !vm_start(m,fd,3,fragment,timeout) {store64(m+24,1);return 0;}
    return 1;
}
fn video_mux_buffer(m) {
    if m<=0 || load64(m+16) || !load64(m+72) {return 0;}
    store64(m+16,4);return 1;
}
// Only seekable files need a full index. Live descriptors and the replay
// ring keep a rolling index and absolute 64-bit clocks.
fn vm_frame_limit(m) {
    if load64(m+16)>=2 {return VID_STREAM_FRAMES;}
    return 1000000;
}
fn vm_sample(m,t,p,n,duration,cts,key) {
    let count=load64(t+40);let span=load64(t+32)+duration;
    let end=load64(t+24);
    if end && load64(t)==2 {end=end+load64(t+128);}
    if end && span>end {return 0;}
    if load64(m+16)>=2 {
        if span>VID_STREAM_TICKS {return 0;}
    }else if count>=1000000 || span>4294967295 {return 0;}
    if load64(m+72) {vm_ring_insert(load64(m+72),t,p,n,duration,cts,key);}
    if load64(m+16)==4 {
        store64(t+32,span);store64(t+40,count+1);store64(t+136,duration);return 1;
    }
    let fragment=load64(m+48);
    // Keep at most 128 MiB of compressed data in flight. A large key
    // picture can end a fragment early without splitting an access unit.
    if fragment && (load64(t+48)>=1000000 ||
       load64(vm_video(m)+72)+load64(vm_audio(m)+72)+n>134217728) {
        if !vm_flush(m) {return 0;}
    }
    let i=load64(t+48);if !vid_grow(t+80,i*40,i*40+40,40000000) {return 0;}
    let e=vm_entry(t,i);store64(e,load64(m+40));store64(e+8,n);
    store64(e+16,duration);store64(e+24,cts);store64(e+32,key);
    if fragment {
        let used=load64(t+72);
        if !vid_grow(t+56,used,used+n,134217728) {return 0;}
        bytes_copy(load64(t+56)+used,p,n);store64(t+72,used+n);
    }else if !vm_write(m,p,n) {return 0;}
    store64(t+32,span);store64(t+40,count+1);store64(t+48,i+1);store64(t+136,duration);
    if fragment && load64(t)==1 && i+1>=fragment {return vm_flush(m);}
    return 1;
}
// The next missing timestamp plus a sliding bitset catches duplicate or
// missing display pictures without a stream-length timestamp allocation.
fn vm_timestamp(m,pts,key) {
    let cursor=load64(m+8768);let mask=load64(m+8776);
    if pts<cursor || pts>cursor+16 || pts>=vm_frame_limit(m) || (key && (mask || pts!=cursor)) {return 0;}
    let flag=1<<(pts-cursor);if mask&flag {return 0;}
    mask=mask|flag;
    while mask&1 {mask=mask>>1;cursor=cursor+1;}
    store64(m+8768,cursor);store64(m+8776,mask);return 1;
}
fn vm_picture(m,p,n,key) {
    if p<=0 || n<6 || n>67108864 || (key!=0 && key!=1) {return 0;}
    if load64(m+120)==VIDEO_AVC {
        return vid_mp4_access(m,p,n,key,load64(vm_video(m)+128)!=0);
    }
    if load64(m+120)==VIDEO_AV1 {return vid_av1_picture(load64(m+8784),p,n,1)==2-key;}
    let b=load64(m+8784);let slice=hevc_packet(b,p,n);let nal=load64(b+832);
    return slice && (load8(slice)&128) && ((nal==19 || nal==20)==key);
}
fn video_mux_video(m,p,n,key,pts) {
    if m<=0 || !load64(m+16) || load64(m+24) {return 0;}
    store64(m+24,1);
    let v=vm_video(m);let i=load64(v+40);let delta=load64(v+16);
    if (!i && !key) || !vm_timestamp(m,pts,key) || !vm_picture(m,p,n,key) {return 0;}
    let shift=load64(v+128);let cts=shift+(pts-i)*delta;
    if cts<0 || cts>2147483647 || (!shift && cts) || !vm_sample(m,v,p,n,delta,cts,key) {return 0;}
    store64(m+24,0);return 1;
}
fn video_mux_audio(m,p,n,duration) {
    if m<=0 || !load64(m+16) || load64(m+24) {return 0;}
    store64(m+24,1);let a=vm_audio(m);
    if !load64(a) || p<=0 || n<1 || n>768*load64(a+112) || duration<1 || duration>1024 ||
       (load64(a+40) && load64(a+136)!=1024) || !vm_sample(m,a,p,n,duration,0,1) {return 0;}
    store64(m+24,0);return 1;
}
fn vm_publish(m) {
    let v=vm_video(m);let a=vm_audio(m);let size=vm_header_bound(m,load64(v+48),load64(a+48));
    if !size {return 0;}
    let head=alloc(size+48);if head<=0 {return 0;}
    let movie=vm_file_type(head,load64(m+120),0);let q=vm_movie(m,movie,0);
    let ok=q!=0;let offset=load64(m+64);let fd=load64(m+8);
    if ok && offset==48 {ok=file_atomic_write(fd,movie,q-movie);q=movie;}
    else if ok {
        let pad=head+offset-16-q;
        if pad<8 {ok=0;}else {q=vid_box(q,"free",pad);}
    }
    if ok {
        vid_put32(q,1);bytes_copy(q+4,"mdat",4);vid_put64(q+8,load64(m+40)-offset+16);
        ok=!syscall(8,fd,0,0,0,0,0) && file_atomic_write(fd,head,offset);
    }
    syscall(11,head,size+48,0,0,0,0);return ok;
}
fn video_mux_close(m) {
    if m<=0 {return 0;}
    let v=vm_video(m);let a=vm_audio(m);
    if !load64(m+16) || load64(m+24) || !load64(v+40) || load64(m+8776) ||
       (load64(v+24) && load64(v+32)!=load64(v+24)) ||
       (load64(a) && (load64(a+32)<=load64(a+128) ||
       (load64(a+24) && load64(a+32)!=load64(a+24)+load64(a+128)))) {return video_mux_abort(m);}
    if load64(m+16)==4 {return vm_finish(m,1);}
    if load64(m+48) {return vm_finish(m,vm_flush(m));}
    return vm_finish(m,vm_publish(m));
}
