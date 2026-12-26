// Single-track, constant-rate QuickTime. One contiguous chunk with an
// extended-size mdat means even a >4 GiB movie needs only one stco entry.
import "codec.flex";
import "../io/atomic.flex";

fn vid_box(p,tag,size) {
    vid_put32(p,size);bytes_copy(p+4,tag,4);return p+size;
}
fn vid_matrix(p) {
    vid_put32(p,65536);vid_put32(p+16,65536);vid_put32(p+32,1073741824);
    return p+36;
}
// Both QuickTime and MP4 use a VisualSampleEntry. Return the start of
// any codec-specific boxes following the fixed 86 bytes.
fn vid_visual_entry(p,tag,w,h,name,n,depth,extra) {
    vid_box(p,"stsd",102+extra);vid_put32(p+12,1);
    let s=p+16;vid_box(s,tag,86+extra);vid_put16(s+14,1);
    vid_put16(s+32,w);vid_put16(s+34,h);
    vid_put32(s+36,72<<16);vid_put32(s+40,72<<16);vid_put16(s+48,1);
    store8(s+50,n);bytes_copy(s+51,name,n);vid_put16(s+82,depth);vid_put16(s+84,65535);
    return p+102;
}
fn vid_description(p,codec,w,h) {
    if codec==VIDEO_RPZA {return vid_visual_entry(p,"rpza",w,h,"Apple Video",11,16,0);}
    return vid_visual_entry(p,"rle ",w,h,"Animation",9,32,0);
}
// Lay out the common track and tables in a zeroed buffer. The caller
// supplies the stsd and stss regions, sizes and absolute chunk offset.
fn vid_movie_layout(out,w,h,rate,scale,frames,language,desc_bytes,sync_bytes) {
    let duration=frames*scale;let p=out+8;
    vid_box(p,"mvhd",108);vid_put32(p+20,rate);vid_put32(p+24,duration);
    vid_put32(p+28,65536);vid_put16(p+32,256);vid_matrix(p+44);vid_put32(p+104,2);
    let trak=p+108;p=trak+8;
    vid_box(p,"tkhd",92);vid_put32(p+8,3);vid_put32(p+20,1);vid_put32(p+28,duration);
    vid_matrix(p+48);vid_put32(p+84,w<<16);vid_put32(p+88,h<<16);
    let mdia=p+92;p=mdia+8;
    vid_box(p,"mdhd",32);vid_put32(p+20,rate);vid_put32(p+24,duration);
    vid_put16(p+28,language);p=p+32;
    vid_box(p,"hdlr",33);bytes_copy(p+16,"vide",4);
    let minf=p+33;p=minf+8;
    vid_box(p,"vmhd",20);vid_put32(p+8,1);p=p+20;
    vid_box(p,"dinf",36);vid_box(p+8,"dref",28);vid_put32(p+20,1);
    vid_box(p+24,"url ",12);vid_put32(p+32,1);
    let stbl=p+36;let desc=stbl+8;p=desc+desc_bytes;
    vid_box(p,"stts",24);vid_put32(p+12,1);vid_put32(p+16,frames);vid_put32(p+20,scale);p=p+24;
    p=p+sync_bytes;
    vid_box(p,"stsc",28);vid_put32(p+12,1);vid_put32(p+16,1);
    vid_put32(p+20,frames);vid_put32(p+24,1);p=p+28;
    vid_box(p,"stsz",20+frames*4);vid_put32(p+16,frames);
    p=p+20+frames*4;
    vid_box(p,"stco",20);vid_put32(p+12,1);p=p+20;
    vid_box(stbl,"stbl",p-stbl);vid_box(minf,"minf",p-minf);
    vid_box(mdia,"mdia",p-mdia);vid_box(trak,"trak",p-trak);vid_box(out,"moov",p-out);
    return desc;
}
fn vid_movie_sizes(out,frames,offset) {
    let stco=out+vid_u32(out)-20;vid_put32(stco+16,offset);
    return stco-frames*4;
}
fn vid_movie(out,codec,w,h,rate,scale,interval,frames,sizes) {
    let keys=1+(frames-1)/interval;
    let desc=vid_movie_layout(out,w,h,rate,scale,frames,0,102,16+keys*4);
    let p=vid_description(desc,codec,w,h)+24; // skip stts
    vid_box(p,"stss",16+keys*4);vid_put32(p+12,keys);p=p+16;
    let i=0;while i<frames {p=vid_put32(p,i+1);i=i+interval;}
    bytes_copy(vid_movie_sizes(out,frames,36),sizes,frames*4);
    return vid_u32(out);
}

// Writer owns the paths, compressed packet, previous frame, size table
// and movie header. The output path changes only on a complete close.
fn video_mov_open(path,codec,w,h,rate,scale,interval,frames) {
    let bound=video_bound(codec,w,h);let len=file_atomic_len(path,4064);
    if !bound || len<1 || frames<1 || frames>1000000 || interval<1 || interval>1000000 ||
       rate<1 || rate>2147483647 || scale<1 || scale>4294967295/frames {return 0;}
    if bound<36 {bound=36;} // Also holds the file preamble.
    let total=128+8192+bound+w*h*4+1024+frames*12;
    let v=alloc(total);if v<=0 {return 0;}
    let dest=v+128;let temp=dest+4096;bytes_copy(dest,path,len+1);
    let fd=file_atomic_begin(dest,temp);
    if fd<0 {syscall(11,v,total,0,0,0,0);return 0;}
    store64(v,total);store64(v+8,fd);store64(v+16,codec);store64(v+24,w);store64(v+32,h);
    store64(v+40,rate);store64(v+48,scale);store64(v+56,interval);store64(v+64,frames);
    store64(v+80,16);store64(v+88,bound);
    let p=temp+4096;vid_box(p,"ftyp",20);bytes_copy(p+8,"qt  ",4);bytes_copy(p+16,"qt  ",4);
    vid_put32(p+20,1);bytes_copy(p+24,"mdat",4);vid_put64(p+28,0);
    if !file_atomic_write(fd,p,36) {
        file_atomic_finish(dest,temp,fd,0);syscall(11,v,total,0,0,0,0);return 0;
    }
    return v;
}
fn video_mov_frame(v,rgba) {
    if !v || load64(v+96) {return 0;}
    let i=load64(v+72);store64(v+96,1);
    if i>=load64(v+64) || rgba<=0 {return 0;}
    let w=load64(v+24);let h=load64(v+32);let bound=load64(v+88);
    let packet=v+8320;let last=packet+bound;let prev=0;
    if i%load64(v+56) {prev=last;}
    let n=video_encode(load64(v+16),w,h,rgba,prev,packet,bound);
    if !n || !file_atomic_write(load64(v+8),packet,n) {return 0;}
    bytes_copy(last,rgba,w*h*4);vid_put32(last+w*h*4+4*i,n);
    store64(v+80,load64(v+80)+n);store64(v+72,i+1);store64(v+96,0);return 1;
}
fn vid_finish(v,ok) {
    let result=file_atomic_finish(v+128,v+4224,load64(v+8),ok);
    syscall(11,v,load64(v),0,0,0,0);return result;
}
fn video_mov_abort(v) {if v {vid_finish(v,0);}return 0;}
fn video_mov_close(v) {
    if !v {return 0;}
    let frames=load64(v+64);
    if load64(v+96) || load64(v+72)!=frames {return video_mov_abort(v);}
    let w=load64(v+24);let h=load64(v+32);let fd=load64(v+8);
    let sizes=v+8320+load64(v+88)+w*h*4;let header=sizes+frames*4;
    let n=vid_movie(header,load64(v+16),w,h,load64(v+40),load64(v+48),load64(v+56),frames,sizes);
    if !file_atomic_write(fd,header,n) {return video_mov_abort(v);}
    vid_put64(header,load64(v+80));
    return vid_finish(v,syscall(8,fd,28,0,0,0,0)==28 && file_atomic_write(fd,header,8));
}
