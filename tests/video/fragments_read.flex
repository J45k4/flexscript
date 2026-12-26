// A two-track initialization movie and two fragments, built independently
// of the MP4 muxer. Use the fixed AVC High and AAC packets from pictures.flex.
import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

fn fr_track(trak,audio) {
    let p=trak+8;let rate=24000;let handler="vide";
    if audio {
        rate=48000;handler="soun";
        vid_box(p,"tkhd",92);vid_put32(p+8,3);vid_put32(p+20,21);
        vid_put16(p+44,256);vid_matrix(p+48);p=p+92;
        vid_box(p,"edts",44);vid_box(p+8,"elst",36);store8(p+16,1);
        vid_put32(p+20,1);vid_put64(p+24,2085);vid_put64(p+32,1024);vid_put32(p+40,65536);
        p=p+44;
    }else {
        vid_box(p,"tkhd",104);vid_put32(p+8,0x01000003);vid_put32(p+28,7);
        vid_matrix(p+60);vid_put32(p+96,64<<16);vid_put32(p+100,64<<16);p=p+104;
    }
    let mdia=p;p=p+8;vid_box(p,"mdhd",32);vid_put32(p+20,rate);p=p+32;
    vid_box(p,"hdlr",33);bytes_copy(p+16,handler,4);let minf=p+33;p=minf+8;
    if audio {p=vid_box(p,"smhd",16);}else {vid_put32(p+8,1);p=vid_box(p,"vmhd",20);}
    vid_box(p,"dinf",36);vid_box(p+8,"dref",28);vid_put32(p+20,1);
    vid_box(p+24,"url ",12);vid_put32(p+32,1);
    let stbl=p+36;p=stbl+8;
    if audio {
        vid_box(p,"stsd",91);vid_put32(p+12,1);p=p+16;
        vid_box(p,"mp4a",75);vid_put16(p+14,1);vid_put16(p+24,2);
        vid_put16(p+26,16);vid_put32(p+32,rate<<16);vid_box(p+36,"esds",39);
        bytes_copy(p+48,h_unhex("0319001500041140150000000001f4000001f40005021190060102"),27);p=p+75;
    }else {
        p=vid_visual_entry(p,"avc1",64,64,"AVC Coding",10,24,53);
        let config=h_unhex("0164000affe100186764000aacd94426c044000003000400000300c83c48965801000668ebe3cb22c0fdf8f800");
        vid_box(p,"avcC",53);bytes_copy(p+8,config,45);p=p+53;
    }
    p=vid_box(p,"stts",16);p=vid_box(p,"stsc",16);p=vid_box(p,"stsz",20);
    if audio {p=vid_box(p,"co64",16);}else {p=vid_box(p,"stco",16);}
    vid_box(stbl,"stbl",p-stbl);vid_box(minf,"minf",p-minf);
    vid_box(mdia,"mdia",p-mdia);return vid_box(trak,"trak",p-trak);
}
fn fr_header(data) {
    let movie=vid_box(data,"ftyp",20);bytes_copy(data+8,"iso6",4);bytes_copy(data+16,"iso6",4);
    let p=movie+8;vid_box(p,"mvhd",108);vid_put32(p+20,48000);vid_put32(p+28,65536);
    vid_put16(p+32,256);vid_matrix(p+44);vid_put32(p+104,22);
    p=fr_track(fr_track(p+108,0),1);
    vid_box(p,"mvex",72);vid_box(p+8,"trex",32);vid_put32(p+20,21);vid_put32(p+24,1);
    p=p+40;vid_box(p,"trex",32);vid_put32(p+12,7);vid_put32(p+16,1);
    vid_put32(p+20,1000);vid_put32(p+24,42);vid_put32(p+28,0x01010000);
    return vid_box(movie,"moov",p+32-movie);
}
fn fr_fragment(data,moof,i) {
    vid_box(moof+8,"mfhd",16);vid_put32(moof+20,i+1);
    let traf=moof+24;let p=traf+8;
    vid_box(p,"tfhd",16);vid_put32(p+8,0x20000);vid_put32(p+12,7);p=p+16;
    vid_box(p,"tfdt",20);store8(p+8,1);vid_put64(p+12,4294967296+5000*i);p=p+20;
    // The first IDR uses trex and first_sample_flags. The next IDR sets
    // every per-sample field, overriding the non-sync track default.
    let offset=p+16;vid_put32(p+12,1);
    if i {
        vid_box(p,"trun",36);vid_put32(p+8,0x01000f01);vid_put32(p+20,1000);
        vid_put32(p+24,42);vid_put32(p+28,0x02000000);p=p+36;
    }else {
        vid_box(p,"trun",24);vid_put32(p+8,5);vid_put32(p+20,0x02000000);p=p+24;
    }
    let tail=p;vid_box(p,"trun",52);vid_put32(p+8,0x01000a01);vid_put32(p+12,4);
    vid_put32(p+20,14);vid_put32(p+24,3000);vid_put32(p+28,12);
    vid_put32(p+36,12);vid_put32(p+40,-2000);vid_put32(p+44,12);vid_put32(p+48,-1000);
    p=vid_box(traf,"traf",p+52-traf);
    // Audio uses an absolute tfhd base and a v0 tfdt. Only the last
    // fragment overrides the default sample duration.
    traf=p;p=traf+8;let base=p+16;
    vid_box(p,"tfhd",40);vid_put32(p+8,0x3b);vid_put32(p+12,21);vid_put32(p+24,1);
    vid_put32(p+28,1024);vid_put32(p+32,6);vid_put32(p+36,0x02000000);p=p+40;
    vid_box(p,"tfdt",16);vid_put32(p+12,2048*i);p=p+16;
    vid_box(p,"trun",16+8*i);vid_put32(p+12,2);
    if i {vid_put32(p+8,0x100);vid_put32(p+16,1024);vid_put32(p+20,37);}
    p=vid_box(traf,"traf",p+16+8*i-traf);vid_box(moof,"moof",p-moof);
    if i {vid_box(p,"mdat",0);p=p+8;}
    else {vid_box(p,"mdat",1);vid_put64(p+8,16+92+12);p=p+16;}
    vid_put32(offset,p-moof);vid_put32(tail+16,p+42-moof);
    let idr=h_unhex("000000266588840033fffedf32f814cdc589cecc805c9e94c25c763716bf83028621f03eb790963f9081");
    bytes_copy(p,idr,42);p=p+42;
    bytes_copy(p,h_unhex("0000000a419a246c42bffe388dc000000008419e427885ff09b9"),26);p=p+26;
    bytes_copy(p,h_unhex("00000008019e617442bf0c3800000008019e636a42bf0c39"),24);p=p+24;
    vid_put64(base,p-data);bytes_copy(p,h_unhex("21100000001c21100000001c"),12);return p+12;
}
fn fr_audio(path,expected) {
    let a=video_audio_open(path);
    h_assert(a && video_frames(a)==4 && video_duration(a)==3109 && video_audio_samples(a)==expected,"AAC priming");
    h_assert(video_audio_rate(a)==48000 && video_audio_channels(a)==2,"AAC description");
    let zero=h_zero(h_take(4096),4096);let count=0;
    while count<expected {
        let pcm=video_audio_read(a);let n=vid_min(1024,expected-count);
        h_assert(pcm && video_audio_count(a)==n && h_bytes(zero,pcm,4*n),"AAC block");
        count=count+n;h_assert(video_audio_position(a)==count,"PCM position");
    }
    h_assert(!video_audio_read(a) && video_audio_seek(a,1023) && video_audio_read(a) &&
             video_audio_count(a)==1 && video_audio_position(a)==1024,"AAC rewind into first block");
    h_assert(video_audio_seek(a,expected-1) && video_audio_read(a) && video_audio_count(a)==1,"AAC tail");
    return video_audio_close(a);
}
fn fr_native(path) {
    let data=h_zero(h_take(4096),4096);let moof=fr_header(data);
    let next=fr_fragment(data,moof,0);let n=fr_fragment(data,next,1)-data;
    h_assert(file_atomic_save(path,data,n),"save native fragments");
    let r=video_open(path);
    h_assert(r && video_frames(r)==10 && video_duration(r)==10000 && video_timescale(r)==24000,"fragment index");
    let i=0;
    while i<10 {
        let sample=i/5*5+load8("03241"+i%5)-48;let stamp=4294967296+i*1000;
        h_assert(video_sample_index(r,i)==sample && video_frame_index(r,sample)==i &&
                 video_frame_pts(r,i)==stamp && video_dts(r,i)==stamp,"64-bit DTS and signed CTS");
        h_assert(video_is_key(r,i)==(i%5==0) && video_sample_duration(r,i)==1000,"trex and first flags");
        let frame=video_read_yuv(r);h_assert(frame && load8(frame)==81 && load8(frame+4096)==90,"B picture");i=i+1;
    }
    h_assert(!video_read_yuv(r) && video_seek(r,8) && video_next(r) && video_seek(r,1) && video_next(r),"seek across moof");
    video_close(r);fr_audio(path,2085);
    // Replace the second run's data_offset with first_sample_flags.
    // Without an explicit offset it must resume immediately after the IDR.
    let run=moof+24+8+16+20+24;let saved=vid_u32(run+16);
    vid_put32(run+8,0x01000a04);vid_put32(run+16,0x01010000);
    h_assert(file_atomic_save(path,data,n),"save implicit continuation");r=video_open(path);
    h_assert(r && video_seek(r,4) && video_next(r),"implicit continuation");video_close(r);
    vid_put32(run+8,0x01000a01);vid_put32(run+16,saved);
    let audio=vid_track(data+20,"soun");let edit=vid_child(vid_child(audio,"edts",8),"elst",36);
    vid_put64(edit+16,2051);h_assert(file_atomic_save(path,data,n),"short edit");fr_audio(path,2051);
    vid_put64(edit+16,0);h_assert(file_atomic_save(path,data,n),"unknown duration");fr_audio(path,2085);
    h_assert(file_atomic_save(path,data,n-1) && !video_audio_open(path),"truncated last AAC block");
    h_assert(file_atomic_save(path,data,next-data+vid_u32(next)) && !video_open(path),"missing mdat");
    h_assert(file_atomic_save(path,data,n),"save complete file");return 0;
}

// Interop mode emits the public packet metadata followed by each payload.
fn fr_dump(path,audio) {
    let r=0;if audio {r=video_audio_open(path);}else {r=video_open(path);}
    h_assert(r,"open fragments");
    let row=h_take(40);let i=0;
    store64(row,video_frames(r));store64(row+8,video_timescale(r));store64(row+16,video_duration(r));
    h_assert(h_write(1,row,24)==24,"track metadata");
    while i<video_frames(r) {
        let p=video_packet(r,i);let size=video_sample_size(r,i);
        store64(row,size);store64(row+8,video_dts(r,i));store64(row+16,video_pts(r,i));
        store64(row+24,video_sample_duration(r,i));store64(row+32,video_is_key(r,i));
        h_assert(p && h_write(1,row,40)==40 && h_write(1,p,size)==size,"packet");i=i+1;
    }
    video_close(r);return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==2 || argc==3,"fragments_read FILE [audio|video]");
    if argc==2 {return fr_native(load64(argv+8));}
    return fr_dump(load64(argv+8),h_equal(load64(argv+16),"audio"));
}
