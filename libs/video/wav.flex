// Seekable RIFF/WAVE PCM input. Decode at most 1024 sample frames into
// interleaved S16LE, including the 24-bit WAVs produced by cinema/audio.
import "mp4.flex";

fn video_wav_close(w) {
    if w>0 {syscall(3,load64(w),0,0,0,0,0);syscall(11,w,8320,0,0,0,0);}
    return 0;
}
fn video_wav_channels(w) {return load64(w+8);}
fn video_wav_rate(w) {return load64(w+16);}
fn video_wav_samples(w) {return load64(w+32);}
fn vw_fmt(w,p,n) {
    if n==17 || (n>=18 && vw_le16(p+16)>n-18) {return 0;}
    let code=vw_le16(p);let channels=vw_le16(p+2);
    let rate=bytes_load32(p+4);let bits=vw_le16(p+14);
    if code==65534 {
        // WAVE_FORMAT_EXTENSIBLE with the integer PCM subformat GUID.
        if n<40 || vw_le16(p+16)<22 ||
           !vw_le16(p+18) || vw_le16(p+18)>bits ||
           load64(p+24)!=0x0010000000000001 || load64(p+32)!=0x719b3800aa000080 {return 0;}
    }else if code!=1 {return 0;}
    if channels<1 || channels>2 || rate<1 || rate>768000 ||
       (bits!=8 && bits!=16 && bits!=24 && bits!=32) {return 0;}
    let stride=channels*bits/8;
    if vw_le16(p+12)!=stride || bytes_load32(p+8)!=rate*stride {return 0;}
    store64(w+8,channels);store64(w+16,rate);store64(w+24,bits/8);return 1;
}
fn vw_le16(p) {return load8(p)|(load8(p+1)<<8);}
fn video_wav_open(path) {
    if path<=0 {return 0;}
    let fd=syscall(2,path,0x80800,0,0,0,0);if fd<0 {return 0;}
    let w=alloc(8320);if w<=0 {syscall(3,fd,0,0,0,0,0);return 0;}
    store64(w,fd);let p=w+64;let size=syscall(8,fd,0,2,0,0,0);
    if size<12 || !vid_read_at(fd,0,p,12) || !vid_tag(p,"RIFF") ||
       !vid_tag(p+8,"WAVE") {return video_wav_close(w);}
    let end=bytes_load32(p+4)+8;
    if end<12 || end>size {return video_wav_close(w);}
    let pos=12;let count=0;let bytes=0;
    while pos<end {
        if end-pos<8 || count>=65536 || !vid_read_at(fd,pos,p,8) {return video_wav_close(w);}
        let n=bytes_load32(p+4);pos=pos+8;count=count+1;
        if n>end-pos {return video_wav_close(w);}
        if vid_tag(p,"fmt ") {
            if n<16 || load64(w+8) || !vid_read_at(fd,pos,p,vid_min(n,40)) ||
               !vw_fmt(w,p,n) {return video_wav_close(w);}
        }else if vid_tag(p,"data") {
            if !n || bytes {return video_wav_close(w);}
            store64(w+40,pos);bytes=n;
        }
        pos=pos+n;
        if pos<end {pos=pos+(n&1);}
    }
    let stride=load64(w+8)*load64(w+24);
    if !bytes || !stride || bytes%stride {return video_wav_close(w);}
    store64(w+32,bytes/stride);return w;
}
fn video_wav_read(w,count) {
    if w<=0 || count<1 || count>1024 || count>video_wav_samples(w)-load64(w+48) {return 0;}
    let bytes=load64(w+24);let samples=count*video_wav_channels(w);
    let p=w+128;let offset=load64(w+40);
    if !vid_read_at(load64(w),offset,p,samples*bytes) {return 0;}
    store64(w+40,offset+samples*bytes);store64(w+48,load64(w+48)+count);
    if bytes==1 {
        let i=samples;
        while i {i=i-1;store8(p+2*i+1,load8(p+i)^128);store8(p+2*i,0);}
    }else if bytes>2 {
        let i=0;
        while i<samples {
            let q=p+(i+1)*bytes-2;
            let v=vw_le16(q)+(load8(q-1)>>7);
            if v==32768 && load8(q+1)==127 {v=32767;}
            store8(p+2*i,v);store8(p+2*i+1,v>>8);i=i+1;
        }
    }
    return p;
}
