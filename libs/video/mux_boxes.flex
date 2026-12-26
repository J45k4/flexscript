// ISO BMFF movie and sample tables shared between progressive and fragmented
// output. Box writers take zeroed storage. Sizes include the box header.
import "mp4_write.flex";
import "mp4.flex";

// Each track uses 160 bytes, followed separately by its owned configuration.
//   0 id (1 video, 2 audio), 8 timescale, 16 sample delta, 24 expected span
//  32 media duration submitted, 40 total samples, 48 buffered samples
//  56/64/72 fragment payload address/capacity/used
//  80/88 buffered sample index/capacity, 96/104 configuration/length
// 112/120 dimensions or channels/bitrate, 128 edit start in media ticks
// 136 last sample duration, 144/152 visual colour (AV1 nclx or HEVC HDR10 flag) and full range,
// or a WAV device and inode.
// Each 40-byte index entry has the file offset,
// byte size, duration, unsigned composition offset and sync flag.
fn vm_video(m) {return m+8448;}
fn vm_audio(m) {return m+8608;}
fn vm_entry(t,i) {return load64(t+80)+40*i;}
fn vm_end(box,tag,p) {return vid_box(box,tag,p-box);}
fn vm_file_type(p,codec,fragmented) {
    vid_box(p,"ftyp",32);bytes_copy(p+8,"isom",4);vid_put32(p+12,512);
    bytes_copy(p+16,"isomiso2avc1mp41",16);
    if codec==VIDEO_HEVC {bytes_copy(p+24,"hvc1",4);}
    if codec==VIDEO_AV1 {bytes_copy(p+24,"av01",4);}
    if fragmented {bytes_copy(p+8,"iso6",4);bytes_copy(p+16,"iso6",4);}
    return p+32;
}
fn vm_visual(p,t,codec) {
    let n=load64(t+104);let extra=8+n+19;let w=load64(t+112);let h=load64(t+120);
    let box=0;
    if codec==VIDEO_HEVC {
        box=vid_visual_entry(p,"hvc1",w,h,"HEVC Coding",11,24,extra);
        vid_box(box,"hvcC",n+8);
    }else if codec==VIDEO_AV1 {
        box=vid_visual_entry(p,"av01",w,h,"AV1 Coding",10,24,extra);
        vid_box(box,"av1C",n+8);
    }else {
        box=vid_visual_entry(p,"avc1",w,h,"AVC Coding",10,24,extra);
        vid_box(box,"avcC",n+8);
    }
    bytes_copy(box+8,load64(t+96),n);
    let color=box+8+n;vid_box(color,"colr",19);bytes_copy(color+8,"nclx",4);
    if codec==VIDEO_AV1 {bytes_copy(color+12,t+144,6);}
    else if load64(t+144) {
        vid_put16(color+12,9);vid_put16(color+14,16);vid_put16(color+16,9);
    }else {vid_put16(color+12,1);vid_put16(color+14,1);vid_put16(color+16,1);}
    store8(color+18,load64(t+152)<<7);
    return color+19;
}
fn vm_sound(p,t) {
    let rate=load64(t+8);let channels=load64(t+112);let bitrate=load64(t+120);
    let n=load64(t+104);let s=p+16;
    // The short length form is sufficient for our <=64 byte AAC-LC ASC.
    vid_box(p,"stsd",89+n);vid_put32(p+12,1);vid_box(s,"mp4a",73+n);
    vid_put16(s+14,1);vid_put16(s+24,channels);vid_put16(s+26,16);
    if rate<=65535 {vid_put32(s+32,rate<<16);}
    let es=s+36;vid_box(es,"esds",37+n);let q=es+12;
    store8(q,3);store8(q+1,23+n);vid_put16(q+2,2);
    store8(q+5,4);store8(q+6,15+n);store8(q+7,64);store8(q+8,21);
    vid_put16(q+10,768*channels);vid_put32(q+12,6*rate*channels);vid_put32(q+16,bitrate);
    store8(q+20,5);store8(q+21,n);bytes_copy(q+22,load64(t+96),n);
    store8(q+22+n,6);store8(q+23+n,1);store8(q+24+n,2);
    return q+25+n;
}
fn vm_sync(p,t,n) {
    let i=0;let count=0;let q=p+16;
    while i<n {
        if load64(vm_entry(t,i)+32) {q=vid_put32(q,i+1);count=count+1;}
        i=i+1;
    }
    vid_put32(p+12,count);return vm_end(p,"stss",q);
}
fn vm_composition(p,t,n) {
    let i=0;let count=0;let q=p+16;
    while i<n {
        let offset=load64(vm_entry(t,i)+24);let j=i+1;
        while j<n && load64(vm_entry(t,j)+24)==offset {j=j+1;}
        q=vid_put32(vid_put32(q,j-i),offset);count=count+1;i=j;
    }
    vid_put32(p+12,count);return vm_end(p,"ctts",q);
}
fn vm_tables(p,t,fragmented) {
    if fragmented {
        p=vid_box(p,"stts",16);p=vid_box(p,"stsc",16);
        p=vid_box(p,"stsz",20);return vid_box(p,"stco",16);
    }
    let n=load64(t+48);let delta=load64(t+16);let last=load64(t+136);
    let split=n>1 && last!=delta;
    vid_box(p,"stts",24+split*8);vid_put32(p+12,1+split);vid_put32(p+16,n-split);
    if n==1 {delta=last;}vid_put32(p+20,delta);p=p+24;
    if split {p=vid_put32(vid_put32(p,1),last);}
    if load64(t)==1 {
        p=vm_sync(p,t,n);
        if load64(t+128) {p=vm_composition(p,t,n);}
    }
    // A chunk per access unit allows interleaving in any submission order
    // and avoids a 4 GiB limit even if the final track is very short.
    vid_box(p,"stsc",28);vid_put32(p+12,1);vid_put32(p+16,1);
    vid_put32(p+20,1);vid_put32(p+24,1);p=p+28;
    let q=vid_box(p,"stsz",20+n*4);vid_put32(p+16,n);
    let end=vid_box(q,"co64",16+n*8);vid_put32(q+12,n);
    let i=0;
    while i<n {
        let e=vm_entry(t,i);
        vid_put32(p+20+4*i,load64(e+8));vid_put64(q+16+8*i,load64(e));i=i+1;
    }
    return end;
}
fn vm_span(t,fragmented) {
    if fragmented {return load64(t+24);}
    let span=load64(t+32);
    if load64(t)==2 {span=span-load64(t+128);}
    return span;
}
// Round from an absolute clock, never from accumulated per-frame deltas.
// With sound the movie timescale equals the PCM rate. An AAC edit then has
// an exact length even at fractional video rates and for a partial last AU.
fn vm_movie_ticks(t,hz,fragmented) {
    let span=vm_span(t,fragmented);let rate=load64(t+8);
    if rate==hz {return span;}
    return (span*hz+rate/2)/rate;
}
fn vm_track(p,t,codec,span,fragmented) {
    let id=load64(t);let trak=p;p=p+8;
    vid_box(p,"tkhd",92);vid_put32(p+8,3);vid_put32(p+20,id);vid_put32(p+28,span);
    vid_matrix(p+48);
    if id==2 {vid_put16(p+44,256);}
    else {vid_put32(p+84,load64(t+112)<<16);vid_put32(p+88,load64(t+120)<<16);}
    p=p+92;
    let start=load64(t+128);
    if start {
        vid_box(p,"edts",36);vid_box(p+8,"elst",28);vid_put32(p+20,1);
        vid_put32(p+24,span);vid_put32(p+28,start);vid_put32(p+32,65536);p=p+36;
    }
    let mdia=p;p=p+8;
    vid_box(p,"mdhd",32);vid_put32(p+20,load64(t+8));
    let duration=vm_span(t,fragmented);
    if id==2 && duration {duration=duration+start;}
    vid_put32(p+24,duration);vid_put16(p+28,0x55c4);p=p+32;
    vid_box(p,"hdlr",33);
    if id==2 {bytes_copy(p+16,"soun",4);}else {bytes_copy(p+16,"vide",4);}
    let minf=p+33;p=minf+8;
    if id==2 {p=vid_box(p,"smhd",16);}
    else {vid_put32(p+8,1);p=vid_box(p,"vmhd",20);}
    vid_box(p,"dinf",36);vid_box(p+8,"dref",28);vid_put32(p+20,1);
    vid_box(p+24,"url ",12);vid_put32(p+32,1);
    let stbl=p+36;p=stbl+8;
    if id==2 {p=vm_sound(p,t);}else {p=vm_visual(p,t,codec);}
    p=vm_tables(p,t,fragmented);
    vm_end(stbl,"stbl",p);vm_end(minf,"minf",p);vm_end(mdia,"mdia",p);
    return vm_end(trak,"trak",p);
}
fn vm_defaults(p,t) {
    vid_box(p,"trex",32);vid_put32(p+12,load64(t));vid_put32(p+16,1);
    vid_put32(p+20,load64(t+16));return p+32;
}
// A conservative upper bound with one ctts run and one sync entry per
// picture. The limit matches the reader's 32 MiB metadata ceiling.
fn vm_header_bound(m,video,audio) {
    let size=2048+load64(vm_video(m)+104)+video*16+audio*12;
    if load64(vm_video(m)+128) {size=size+8*video;}
    if size>33554432 {return 0;}
    return size;
}
fn vm_movie(m,movie,fragmented) {
    let v=vm_video(m);let a=vm_audio(m);let hz=load64(v+8);
    let sound=load64(a)!=0;if sound {hz=load64(a+8);}
    let video=vm_movie_ticks(v,hz,fragmented);let audio=0;
    if sound {audio=vm_movie_ticks(a,hz,fragmented);}
    let span=video;if audio>span {span=audio;}
    if span>4294967295 {return 0;}
    let p=movie+8;
    vid_box(p,"mvhd",108);vid_put32(p+20,hz);vid_put32(p+24,span);
    vid_put32(p+28,65536);vid_put16(p+32,256);vid_matrix(p+44);vid_put32(p+104,2+sound);
    p=vm_track(p+108,v,load64(m+120),video,fragmented);
    if sound {p=vm_track(p,a,0,audio,fragmented);}
    if fragmented {
        let mvex=p;p=vm_defaults(p+8,v);
        if sound {p=vm_defaults(p,a);}
        vm_end(mvex,"mvex",p);
    }
    return vm_end(movie,"moov",p);
}
