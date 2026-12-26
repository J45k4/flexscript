// Forward-only playback of the fragmented MP4 produced by mux.flex.
// Borrow a pipe, file or connected nonblocking socket. Keep the init movie,
// current fragment's index and one compressed packet. No seek or spool.
// Both output tracks have their own presentation clocks starting at zero.
import "read.flex";
import "../../lib/net.flex";

global VIDEO_LIVE_PICTURE=1;
global VIDEO_LIVE_SOUND=2;

// 0 fd, 8 timeout, 16 absolute byte offset, 24 end state, 32 box header,
// 48/64/80 moov, moof and packet buffer pairs, 96 mdat end, 104 sequence,
// 112 displayed pictures, 120 emitted audio samples, 128 event type,
// 136 data, 144 byte count, 152 PTS, 160 last audio packet duration,
// 168 exclusive decoder context when references exist only on device.
// Two 1792-byte tracks follow the header. Each starts with the 192-byte
// reader record, then selected trex row, delta, edit, expected duration
// and 8+24*64 bytes of fragment directory.
fn vl_video(s) {return s+192;}
fn vl_audio(s) {return s+1984;}
fn video_live_width(s) {return video_width(vl_video(s));}
fn video_live_height(s) {return video_height(vl_video(s));}
fn video_live_codec(s) {return video_codec(vl_video(s));}
fn video_live_depth(s) {return video_depth(vl_video(s));}
fn video_live_rate(s) {return video_timescale(vl_video(s));}
fn video_live_scale(s) {return load64(vl_video(s)+200);}
// The initialization movie may declare a fixed picture count. Zero
// denotes a live source whose length will only be known at EOF.
fn video_live_frames(s) {
    if s<=0 {return 0;}
    return load64(vl_video(s)+216)/video_live_scale(s);
}
fn video_live_audio_rate(s) {return video_timescale(vl_audio(s));}
fn video_live_channels(s) {
    if !video_live_audio_rate(s) {return 0;}
    return video_audio_channels(vl_audio(s));
}
fn video_live_data(s) {return load64(s+136);}
fn video_live_bytes(s) {return load64(s+144);}
fn video_live_pts(s) {return load64(s+152);}
fn video_live_timescale(s) {
    if load64(s+128)==VIDEO_LIVE_SOUND {return video_live_audio_rate(s);}
    return video_live_rate(s);
}
fn video_live_rgba(s) {
    if !s || load64(s+128)!=VIDEO_LIVE_PICTURE || !video_live_data(s) {return 0;}
    let v=vl_video(s);let w=video_width(v);let h=video_height(v);
    if !load64(v+136) {
        let p=alloc(w*h*4);if p<=0 {return 0;}
        store64(v+136,p);store64(v+144,w*h*4);
    }
    return vid_yuv_rgba(v,video_live_data(s),w,h,load64(v+136));
}
fn video_live_close(s) {
    if s>0 {
        let v=vl_video(s);let a=vl_audio(s);
        vid_reset_decoder(v);if load64(a+128) {aac_close(load64(a+128));}
        vid_free_entries(load64(v+72));vid_free_entries(load64(a+72));
        if load64(v+136) {syscall(11,load64(v+136),load64(v+144),0,0,0,0);}
        // This queue contains slots only. There are no permutation tables.
        store64(v+32,0);vid_drop_order(v);
        let b=s+48;
        while b<s+96 {
            if load64(b) {syscall(11,load64(b),load64(b+8),0,0,0,0);}
            b=b+16;
        }
        syscall(11,s,3776,0,0,0,0);
    }
    return 0;
}
// Return zero only at a clean boundary. A short packet or partial header
// is a failure even if its remaining bytes would have been discarded.
fn vl_read(s,p,n) {
    let fd=load64(s);let timeout=load64(s+8);let deadline=0;let left=n;
    if timeout {deadline=net_now()+timeout;}
    while left {
        let k=syscall(0,fd,p,left,0,0,0);
        if k>0 {p=p+k;left=left-k;}
        else if !k && left==n {return 0;}
        else if k==-11 && timeout {if !net_wait(fd,1,deadline) {return -1;}}
        else if k!=-4 {return -1;}
    }
    store64(s+16,load64(s+16)+n);return 1;
}
fn vl_box(s,slot,tag,limit) {
    let head=s+32;let status=vl_read(s,head,8);
    if status!=1 {return status;}
    let n=vid_u32(head);
    if !vid_tag(head+4,tag) || n<8 || !vid_grow(slot,0,n,limit) {return -1;}
    let p=load64(slot);bytes_copy(p,head,8);
    if vl_read(s,p+8,n-8)!=1 {return -1;}
    return 1;
}
fn vl_track(s,r,track,audio) {
    let table=vid_track_table(r,track,audio);
    if table<=0 || !vid_frag_tables(table) {return 0;}
    let row=vid_frag_defaults(load64(s+48),track,r+224);if !row {return 0;}
    let delta=vid_u32(load64(row+8)+20);if !delta {return 0;}
    let mdhd=vid_child(vid_child(track,"mdia",8),"mdhd",32);
    let span=vid_u32(mdhd+24);if load8(mdhd+8) {span=vid_u64(mdhd+32);}
    if span<0 || span>4294967295 {return 0;}
    let edit=vid_child(track,"edts",8);let start=0;
    if edit {
        let list=vid_child(edit,"elst",28);
        if list<=0 || vid_u32(list)!=28 || vid_u32(list+8) ||
           vid_u32(list+12)!=1 || vid_u32(list+24)!=65536 {return 0;}
        start=vid_u32(list+20);
        if start>2147483647 {return 0;}
    }
    store64(r+192,row);store64(r+200,delta);store64(r+208,start);store64(r+216,span);
    if audio {
        if delta!=1024 || start>65535 || (span && start>=span) {return 0;}
        let dec=aac_open(video_config(r),video_config_size(r));store64(r+128,dec);
        return dec && aac_rate(dec)==video_timescale(r) && aac_channels(dec)>=1 && aac_channels(dec)<=2;
    }
    if !vid_planar(r) || start%delta || start/delta>16 || span%delta || !video_decoder_ready(r) {return 0;}
    let q=alloc(416);if q<=0 {return 0;}
    store64(r+160,q);return 1;
}
fn video_live_open(fd,timeout) {
    if fd<0 || timeout<0 || timeout>3600000 {return 0;}
    let s=alloc(3776);if s<=0 {return 0;}
    store64(s,fd);store64(s+8,timeout);
    if vl_box(s,s+64,"ftyp",65536)!=1 || vid_u32(load64(s+64))<16 ||
       vl_box(s,s+48,"moov",33554432)!=1 {return video_live_close(s);}
    let movie=load64(s+48);let track=vid_track(movie,"vide");let sound=vid_track(movie,"soun");
    if !track || !vl_track(s,vl_video(s),track,0) || load64(vl_video(s)+224)!=1+(sound!=0) ||
       (sound && !vl_track(s,vl_audio(s),sound,1)) {return video_live_close(s);}
    return s;
}
fn vl_index(s,r,moof) {
    let prev=video_duration(r);store64(r+32,0);store64(r+40,0);
    if !vid_frag_movie(r,load64(s+64),r+224,load64(r+192),moof,load64(s+16),load64(s+96)) {return 0;}
    let end=video_duration(r);let expected=load64(r+216);
    return (!video_frames(r) || video_dts(r,0)==prev) && end<=VID_STREAM_TICKS && (!expected || end<=expected);
}
fn vl_complete(s) {
    let v=vl_video(s);let a=vl_audio(s);
    if !load64(s+112) || load64(s+112)*load64(v+200)!=video_duration(v) ||
       (load64(v+216) && load64(v+216)!=video_duration(v)) ||
       (video_codec(a) && (!load64(s+120) || (load64(a+216) && load64(a+216)!=video_duration(a)))) {return -1;}
    return 0;
}
fn vl_fragment(s) {
    let moof=load64(s+16);let status=vl_box(s,s+64,"moof",33554432);
    if !status {return vl_complete(s);}
    if status<0 {return -1;}
    let seq=vid_child(load64(s+64),"mfhd",16);
    if seq<=0 || vid_u32(seq+12)!=load64(s+104)+1 {return -1;}
    store64(s+104,vid_u32(seq+12));
    let p=s+32;
    if vl_read(s,p,8)!=1 || !vid_tag(p+4,"mdat") {return -1;}
    let n=vid_u32(p);if n<=8 || n>134217736 {return -1;}
    store64(s+96,load64(s+16)+n-8);
    let v=vl_video(s);let a=vl_audio(s);
    if !vl_index(s,v,moof) || (video_codec(a) && !vl_index(s,a,moof)) ||
       (!video_frames(v) && !video_frames(a)) {return -1;}
    return 1;
}
fn vl_present(s,p) {
    let i=load64(s+112);
    store64(s+136,p);store64(s+144,video_yuv_bytes(vl_video(s)));
    store64(s+152,i*video_live_scale(s));store64(s+112,i+1);return VIDEO_LIVE_PICTURE;
}
fn vl_picture(s,v,e,p,out,decode,ctx) {
    let pts=load64(e+24)-load64(v+208);let delta=load64(v+200);
    let index=pts/delta;let want=load64(s+112);
    if pts<0 || pts%delta || load64(e+32)!=delta || index<want || index>want+16 ||
       (!load64(e+16) && (!load64(e+40) || index)) {return -1;}
    let slot=0;let dst=out;
    if index!=want {
        if load64(s+168) {return -1;} // no CPU copies for container reordering
        let q=load64(v+160);
        if vid_release(q,index) {return -1;} // duplicate future PTS
        slot=vid_reserve(q,video_yuv_bytes(v));if !slot {return -1;}
        dst=load64(slot+8);
    }
    let picture=vid_decode_bytes(v,p,load64(e+8),dst,decode,ctx,slot);
    if !picture {return -1;}
    if slot {store64(slot,index+1);return 0;}
    return vl_present(s,picture);
}
fn vl_sound(s,a,e,p) {
    let at=load64(e+16);let n=load64(e+32);
    if n>1024 || (at && load64(s+160)!=1024) {return -1;}
    store64(s+160,n);
    let pcm=aac_decode(load64(a+128),p,load64(e+8));if !pcm {return -1;}
    let skip=load64(a+208)-at;
    if skip>=n {return 0;}
    if skip<0 {skip=0;}
    let stride=2*video_audio_channels(a);
    store64(s+136,pcm+skip*stride);store64(s+144,(n-skip)*stride);
    store64(s+152,load64(s+120));store64(s+120,load64(s+120)+n-skip);return VIDEO_LIVE_SOUND;
}
// Select the next packet by byte offset. The native writer packs the mdat
// without gaps. Zero output advances priming or queues a future B anchor.
fn vl_next(s,out,decode,ctx) {
    let v=vl_video(s);let a=vl_audio(s);let result=0;
    while !result {
        let held=vid_release(load64(v+160),load64(s+112));
        if held {return vl_present(s,vid_present_slot(v,held,out,decode,ctx));}
        let ve=vid_entry(v,load64(v+40));let ae=vid_entry(a,load64(a+40));
        if !ve && !ae {
            if load64(s+96) && load64(s+16)!=load64(s+96) {return -1;}
            let status=vl_fragment(s);if status!=1 {return status;}
        }else {
            let r=v;let e=ve;
            if !ve || (ae && load64(ae)<load64(ve)) {r=a;e=ae;}
            let n=load64(e+8);
            if load64(e)!=load64(s+16) || !vid_grow(s+80,0,n,67108864) ||
               vl_read(s,load64(s+80),n)!=1 {return -1;}
            store64(r+40,load64(r+40)+1);
            if r==v {result=vl_picture(s,r,e,load64(s+80),out,decode,ctx);}
            else {result=vl_sound(s,r,e,load64(s+80));}
        }
    }
    return result;
}
// Returns a picture, sound, 0 at clean EOF or -1 on failure. Event storage
// is borrowed until the next call or close. End/error states are sticky.
fn vl_next_into(s,out,decode,ctx) {
    if s<=0 {return -1;}
    if load64(s+24) {return load64(s+128);}
    if load64(s+168) && load64(s+168)!=ctx {return -1;}
    store64(s+136,0);store64(s+144,0);
    let event=vl_next(s,out,decode,ctx);store64(s+128,event);
    if event<=0 {store64(s+24,1);}
    return event;
}
fn video_live_next(s) {return vl_next_into(s,0,0,0);}
