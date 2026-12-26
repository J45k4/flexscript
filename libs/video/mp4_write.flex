// Video-only MP4. One avc1 description and a single chunk of
// length-prefixed access units in decode and display order. No B pictures.
import "mov.flex";
import "avc.flex";

// Writer layout in bytes. Share the allocation, fd and paths with vid_finish.
// 16/24 maximum/written frames, 32 sync count, 40 extended mdat size,
// 48 stss, 56 stsz entries, 64 payload offset (zero for recording), 72 sticky failure,
// 80 macroblocks, 88 PPS id, 96 frame_num bits, 104 POC bits, 112 delta flag.
// 120 owned avcC payload, 128/4224 destination/temp, 8320 slice scratch,
// 8448 width, height, rate, scale, config length, 8488 file header and tables.

// Validate the record framing as well as the actual SPS and PPS. Reuse
// the native parameter parser without allocating any decoded pictures.
fn vid_mp4_config(v,w,h,p,n) {
    if load8(p)!=1 || load8(p+4)!=0xff || load8(p+5)!=0xe1 {return 0;}
    let s=vid_u16(p+6);
    if s<4 || s>n-13 || !(load8(p+8)&96) || !load8(p+7+s) ||
       bytes_common_prefix(p+1,p+9,3)!=3 || (load8(p+2)&3) || !load8(p+3) ||
       load8(p+8+s)!=1 {return 0;}
    let k=vid_u16(p+9+s);let end=11+s+k;
    if k<2 || end>n || !(load8(p+11+s)&96) || !load8(p+end-1) {return 0;}
    // High profile can include the 4:2:0, 8-bit extension with no SPS ext.
    if end!=n && (load8(p+1)!=100 || n-end!=4 || vid_u32(p+end)!=0xfdf8f800) {return 0;}
    let b=alloc(16384+n);if b<=0 {return 0;}
    store64(b+32,w);store64(b+40,h);
    let ok=avc_config(b,p,n,b+16384);
    if ok {
        store64(v+80,load64(b+48)*load64(b+56));store64(v+88,load64(b+104));
        store64(v+96,load64(b+80));store64(v+104,load64(b+88));store64(v+112,load64(b+3952));
    }
    syscall(11,b,16384+n,0,0,0,0);return ok;
}

// Only inspect the slice prefix through picture identity. The caller owns
// the compressed macroblock data. Keep at most 64 bytes of unescaped syntax.
fn vid_mp4_slice(v,p,n,key,next,reorder) {
    let b=v+8320;let k=vid_min(n,64);
    // Avoid ending a partial prefix at an emulation prevention byte.
    if n>64 && !vid_u16(p+61) && load8(p+63)==3 {k=63;}
    if !avc_rbsp(b,b+32,p,k) {return 0;}
    let first=avc_ue(b);let t=avc_ue(b);
    if (!next && first) || first<next || first>=load64(v+80) {return 0;}
    // Only the timestamped muxer accepts B slices. Neither inter type
    // is legal in an IDR. Reject SP, SI and reserved slice types.
    if t!=2 && t!=7 && (key || (t!=0 && t!=5 && !(reorder && (t==1 || t==6)))) {return 0;}
    if avc_ue(b)!=load64(v+88) {return 0;}
    let num=avc_bits(b,load64(v+96));let id=0;
    if key {id=avc_ue(b);if num || id>65535 {return 0;}}
    let poc=avc_bits(b,load64(v+104));let delta=0;
    if load64(v+104) && load64(v+112) {delta=avc_se(b);}
    if avc_error(b) || load64(b+16)-load64(b+8)<2 {return 0;}
    if next {
        if num!=load64(b+96) || id!=load64(b+104) ||
           poc!=load64(b+112) || delta!=load64(b+120) {return 0;}
    }else {
        store64(b+96,num);store64(b+104,id);store64(b+112,poc);store64(b+120,delta);
    }
    return first+1;
}
fn vid_mp4_access(v,packet,bytes,key,reorder) {
    let p=packet;let end=p+bytes;let next=0;let ref=0;let done=0;
    while p<end {
        if end-p<5 {return 0;}
        let n=vid_u32(p);p=p+4;
        if !n || n>end-p {return 0;}
        let h=load8(p);let t=h&31;let reference=(h&96)!=0;
        if h&128 {return 0;}
        if t==1 || t==5 {
            if done || (t==5)!=key || (key && !reference) || (next && ref!=reference) {return 0;}
            ref=reference;next=vid_mp4_slice(v,p+1,n-1,key,next,reorder);
            if !next {return 0;}
        }else {
            // avc1 carries the parameter sets exclusively in avcC.
            if reference {return 0;}
            if t==9 {if p!=packet+4 || n!=2 || (load8(p+1)&31)!=16 {return 0;}}
            else if t==6 {if next || n<4 || load8(p+n-1)!=0x80 {return 0;}}
            else if t==12 {
                if !next || n<2 || load8(p+n-1)!=0x80 {return 0;}done=1;
            }else if t==10 || t==11 {
                if !next || n!=1 || (t==11 && p+n!=end) {return 0;}done=1;
            }else {return 0;}
        }
        p=p+n;
    }
    return next!=0;
}

fn vid_mp4_header(v,params,frames,config) {
    let w=load64(params);let h=load64(params+8);
    let rate=load64(params+16);let scale=load64(params+24);let len=load64(params+32);
    let head=v+8488;let movie=vid_box(head,"ftyp",32);
    bytes_copy(head+8,"isom",4);vid_put32(head+12,512);bytes_copy(head+16,"isomiso2avc1mp41",16);
    // Reserve room for every frame to be an IDR. Unused stss capacity
    // becomes a free box so the first sample never has to move.
    let extra=8+len+19;
    let desc=vid_movie_layout(movie,w,h,rate,scale,frames,0x55c4,102+extra,24+4*frames);
    let avcc=vid_visual_entry(desc,"avc1",w,h,"AVC Coding",10,24,extra);
    let color=vid_box(avcc,"avcC",8+len);bytes_copy(avcc+8,config,len);
    let timing=vid_box(color,"colr",19);bytes_copy(color+8,"nclx",4);
    vid_put16(color+12,1);vid_put16(color+14,1);vid_put16(color+16,1);store8(color+18,0);
    let mdat=movie+vid_u32(movie);vid_put32(mdat,1);bytes_copy(mdat+4,"mdat",4);
    let offset=mdat+16-head;
    store64(v+16,frames);store64(v+40,16);store64(v+48,timing+24);
    store64(v+56,vid_movie_sizes(movie,frames,offset));store64(v+64,offset);store64(v+120,avcc+8);
    return offset;
}

// config starts at configurationVersion, with one SPS/PPS and four-byte
// NAL lengths. At most 11 fixed bytes, two 16-bit lengths of payload and
// a four-byte High extension. Open takes a copy of both path and config.
fn video_mp4_mux_open(path,w,h,rate,scale,frames,config,len) {
    return vid_mp4_begin(path,w,h,rate,scale,frames,config,len,0);
}
fn video_mp4_mux_record(path,w,h,rate,scale,config,len) {
    if scale<1 {return 0;}
    let limit=vid_min(1000000,4294967295/scale);
    return vid_mp4_begin(path,w,h,rate,scale,limit,config,len,1);
}
fn vid_mp4_begin(path,w,h,rate,scale,frames,config,len,recording) {
    let n=file_atomic_len(path,4064);
    if n<1 || !video_bound(VIDEO_QTRLE,w,h) || ((w|h)&1) ||
       frames<1 || frames>1000000 || rate<1 || rate>2147483647 ||
       scale<1 || scale>4294967295/frames || config<=0 || len<17 || len>131085 {return 0;}
    let total=8488+1024+len+8*frames;
    let v=alloc(total);if v<=0 {return 0;}
    if !vid_mp4_config(v,w,h,config,len) {syscall(11,v,total,0,0,0,0);return 0;}
    let dest=v+128;bytes_copy(dest,path,n+1);
    let fd=file_atomic_begin(dest,v+4224);
    if fd<0 {syscall(11,v,total,0,0,0,0);return 0;}
    store64(v,total);store64(v+8,fd);
    let offset=48;let p=v+8448;
    store64(p,w);store64(p+8,h);store64(p+16,rate);store64(p+24,scale);store64(p+32,len);
    if recording {
        // Leave just ftyp and the extended mdat header before the payload.
        // Reserve virtual memory for sample indices, never for movie data.
        store64(v+120,p+40);bytes_copy(p+40,config,len);
        store64(v+16,frames);store64(v+40,16);
        store64(v+48,p+40+len);store64(v+56,p+56+len+4*frames);
    }else {offset=vid_mp4_header(v,p,frames,config);}
    if syscall(8,fd,offset,0,0,0,0)!=offset {return vid_finish(v,0);}
    return v;
}
// A failed sample poisons the writer. Finish once with close or abort
// even on failure. Only the complete, successful close replaces path.
fn video_mp4_sample(v,packet,bytes,key) {
    if v<=0 || load64(v+72) {return 0;}
    let i=load64(v+24);store64(v+72,1);
    if i>=load64(v+16) || packet<=0 || bytes<6 || bytes>67108864 ||
       (key!=0 && key!=1) || (!i && !key) || !vid_mp4_access(v,packet,bytes,key,0) ||
       !file_atomic_write(load64(v+8),packet,bytes) {return 0;}
    vid_put32(load64(v+56)+4*i,bytes);
    if key {
        let keys=load64(v+32);
        vid_put32(load64(v+48)+16+4*keys,i+1);store64(v+32,keys+1);
    }
    store64(v+40,load64(v+40)+bytes);store64(v+24,i+1);store64(v+72,0);return 1;
}
fn video_mp4_mux_abort(v) {if v>0 {vid_finish(v,0);}return 0;}
fn vid_mp4_sync(sync,keys,frames) {
    let pad=vid_box(sync,"stss",16+4*keys);vid_put32(sync+12,keys);
    return vid_box(pad,"free",8+4*(frames-keys));
}
// A recording has no frame count until close. Build only the final tables,
// put moov after the last sample, then fill the first 48 bytes. The media
// itself stays in place even for multi-gigabyte recordings.
fn vid_mp4_trailer(v,frames) {
    let bytes=8488+1024+load64(v+8448+32)+8*frames;
    let tmp=alloc(bytes);if tmp<=0 {return 0;}
    let n=vid_mp4_header(tmp,v+8448,frames,load64(v+120));
    let head=tmp+8488;let sync=load64(tmp+48);let keys=load64(v+32);
    bytes_copy(sync+16,load64(v+48)+16,4*keys);vid_mp4_sync(sync,keys,frames);
    bytes_copy(vid_movie_sizes(head+32,frames,48),load64(v+56),4*frames);
    vid_put64(head+n-8,load64(v+40));
    let fd=load64(v+8);
    let ok=file_atomic_write(fd,head+32,n-48) && !syscall(8,fd,0,0,0,0,0) &&
           file_atomic_write(fd,head,32) && file_atomic_write(fd,head+n-16,16);
    syscall(11,tmp,bytes,0,0,0,0);return ok;
}
fn video_mp4_mux_close(v) {
    if v<=0 {return 0;}
    let frames=load64(v+24);
    if load64(v+72) || !frames {return video_mp4_mux_abort(v);}
    if !load64(v+64) {return vid_finish(v,vid_mp4_trailer(v,frames));}
    if frames!=load64(v+16) {return video_mp4_mux_abort(v);}
    vid_mp4_sync(load64(v+48),load64(v+32),frames);
    let fd=load64(v+8);let head=v+8488;let n=load64(v+64);
    vid_put64(head+n-8,load64(v+40));
    return vid_finish(v,!syscall(8,fd,0,0,0,0,0) && file_atomic_write(fd,head,n));
}
