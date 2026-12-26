// Native mux checks use the red Baseline and High fixtures from mp4.flex
// and pictures.flex. The output path is scratch, ending with a playable MP4.
import "../../scripts/lib/host.flex";
import "../../libs/video/mp4_write.flex";
import "../../libs/video/read.flex";

fn mux_reject(path,config,idr,p,n,key) {
    let m=video_mp4_mux_open(path,64,64,25,1,2,config,45);
    h_assert(m && video_mp4_sample(m,idr,42,1),"valid first IDR");
    h_assert(!video_mp4_sample(m,p,n,key),"accepted malformed access unit");
    h_assert(!video_mp4_sample(m,idr,42,1) && !video_mp4_mux_close(m),"sample error must stick");
    return 1;
}
fn mux_failures(path,c,idr,p) {
    h_assert(!video_mp4_sample(0,idr,42,1) && !video_mp4_mux_close(0) &&
             !video_mp4_mux_abort(0),"null mux");
    h_assert(!video_mp4_mux_open(0,64,64,25,1,2,c,45) &&
             !video_mp4_mux_open("",64,64,25,1,2,c,45) &&
             !video_mp4_mux_open(path,64,64,25,1,2,0,45),"path and configuration");
    h_assert(!video_mp4_mux_open(path,64,63,25,1,2,c,45) &&
             !video_mp4_mux_open(path,62,64,25,1,2,c,45),"SPS dimensions");
    h_assert(!video_mp4_mux_open(path,64,64,25,1,0,c,45) &&
             !video_mp4_mux_open(path,64,64,25,1,1000001,c,45) &&
             !video_mp4_mux_open(path,64,64,0,1,2,c,45) &&
             !video_mp4_mux_open(path,64,64,25,0,2,c,45) &&
             !video_mp4_mux_open(path,64,64,25,2147483648,2,c,45),"count and timing");
    let i=0;
    while i<45 {
        // A complete High record without the optional extension is valid.
        let short=video_mp4_mux_open(path,64,64,25,1,2,c,i);
        if i==41 {h_assert(short,"High without extension");video_mp4_mux_abort(short);}
        else {h_assert(!short,"short avcC");}
        i=i+1;
    }
    let bad=h_take(84);bytes_copy(bad,c,45);store8(bad+45,0);
    h_assert(!video_mp4_mux_open(path,64,64,25,1,2,bad,46),"trailing avcC byte");
    // Flip each field in the record and NAL headers, leaving the RBSPs intact.
    i=0;while i<45 {
        if i<=8 || (i>=32 && i<=35) || i>=41 {
            bytes_copy(bad,c,45);store8(bad+i,load8(bad+i)^1);
            h_assert(!video_mp4_mux_open(path,64,64,25,1,2,bad,45),"invalid avcC field");
        }
        i=i+1;
    }
    let m=video_mp4_mux_open(path,64,64,25,1,2,c,45);
    h_assert(m && !video_mp4_sample(m,p,14,0) && !video_mp4_mux_close(m),"first sample must be IDR");
    m=video_mp4_mux_open(path,64,64,25,1,2,c,45);
    h_assert(m && video_mp4_sample(m,idr,42,1) && !video_mp4_mux_close(m),"partial close");
    m=video_mp4_mux_open(path,64,64,25,1,1,c,45);
    h_assert(m && video_mp4_sample(m,idr,42,1) && !video_mp4_mux_abort(m),"explicit abort");
    m=video_mp4_mux_open(path,64,64,25,1,1,c,45);
    h_assert(m && video_mp4_sample(m,idr,42,1) && !video_mp4_sample(m,p,14,0) &&
             !video_mp4_mux_close(m),"frame overrun");
    mux_reject(path,c,idr,0,42,1);
    mux_reject(path,c,idr,idr,0,1);
    mux_reject(path,c,idr,idr,41,1);
    mux_reject(path,c,idr,idr,42,0);
    mux_reject(path,c,idr,idr,42,2);
    mux_reject(path,c,idr,p,14,1);
    mux_reject(path,c,idr,h_unhex("00000008419e427885ff09b9"),12,0); // B
    mux_reject(path,c,idr,h_unhex("000000020910"),6,1); // AUD only
    mux_reject(path,c,idr,h_unhex("000000026580"),6,1); // empty slice
    bytes_copy(bad,idr,42);bytes_copy(bad+42,idr,42);
    mux_reject(path,c,idr,bad,84,1); // two pictures
    mux_reject(path,c,idr,bad,43,1); // trailing byte
    bytes_copy(bad+42,p,14);mux_reject(path,c,idr,bad,56,1); // mixed IDR and P
    bytes_copy(bad+42,h_unhex("000000020910"),6);mux_reject(path,c,idr,bad,48,1); // late AUD
    vid_put32(bad+42,0);mux_reject(path,c,idr,bad,46,1);
    store8(bad+4,0xe5);mux_reject(path,c,idr,bad,42,1); // forbidden bit
    store8(bad+4,5);mux_reject(path,c,idr,bad,42,1); // IDR without reference flag
    store8(bad+4,0x67);mux_reject(path,c,idr,bad,42,1); // in-band SPS
    bytes_copy(bad,idr,42);store8(bad+6,4);mux_reject(path,c,idr,bad,42,1); // PPS id
    return 1;
}
fn mux_boxes(path) {
    let data=h_read(path);let movie=data+vid_u32(data);
    h_assert(vid_tag(data+4,"ftyp") && vid_tag(data+8,"isom") && vid_tag(movie+4,"moov"),"fast start");
    let media=movie+vid_u32(movie);
    h_assert(vid_tag(media+4,"mdat") && vid_u32(media)==1 &&
             vid_u64(media+8)==data+h_file_size-media,"extended mdat");
    let mdia=vid_child(vid_track(movie,"vide"),"mdia",8);
    let table=vid_child(vid_child(mdia,"minf",8),"stbl",8);
    let desc=vid_child(table,"stsd",102);let entry=desc+16;
    h_assert(desc>0 && vid_tag(entry+4,"avc1") && vid_u16(entry+82)==24,"avc1 entry");
    let color=vid_find(entry+86,entry+vid_u32(entry),"colr",19);
    h_assert(color>0 && vid_tag(color+8,"nclx") && vid_u16(color+12)==1 &&
             vid_u16(color+14)==1 && vid_u16(color+16)==1 && !load8(color+18),"BT.709 limited");
    let offsets=vid_child(table,"stco",20);let sync=vid_child(table,"stss",28);
    h_assert(offsets>0 && vid_u32(offsets+12)==1 && vid_u32(offsets+16)==media+16-data,"chunk offset");
    h_assert(sync>0 && vid_u32(sync+12)==3 && vid_u32(sync+16)==1 &&
             vid_u32(sync+20)==3 && vid_u32(sync+24)==4,"one-based sync samples");
    h_assert(!vid_child(table,"ctts",16),"unexpected composition offsets");
    return 1;
}
fn mux_high(path,c,idr,p) {
    let copy=h_slice(c,45);let name=h_slice(path,h_len(path));let packet=h_take(48);
    let m=video_mp4_mux_open(name,64,64,30000,1001,5,copy,45);h_assert(m,"High avcC");
    bytes_fill(copy,0,45);store8(name,0);
    let aud=h_unhex("000000020910");bytes_copy(packet,aud,6);bytes_copy(packet+6,idr,42);
    h_assert(video_mp4_sample(m,packet,48,1),"AUD and IDR");
    bytes_fill(packet,0,48);
    h_assert(video_mp4_sample(m,p,14,0) && video_mp4_sample(m,idr,42,1) &&
             video_mp4_sample(m,idr,42,1) && video_mp4_sample(m,p,14,0),"arbitrary sync positions");
    let old=video_open(path);
    h_assert(old && video_frames(old)==1 && video_close(old),"published before close");
    h_assert(video_mp4_mux_close(m),"complete close");mux_boxes(path);
    let r=video_open(path);
    h_assert(r && video_codec(r)==VIDEO_AVC && video_width(r)==64 && video_height(r)==64 &&
             video_frames(r)==5 && video_duration(r)==5005 && video_timescale(r)==30000,"track");
    h_assert(video_config_size(r)==45 && h_bytes(video_config(r),c,45),"owned avcC");
    let red=h_take(6144);bytes_fill(red,81,4096);bytes_fill(red+4096,90,1024);bytes_fill(red+5120,240,1024);
    let i=0;
    while i<5 {
        let key=i==0 || i==2 || i==3;let expected=p;let size=14;
        if key {expected=idr;size=42;}
        if !i {bytes_copy(packet,aud,6);bytes_copy(packet+6,idr,42);expected=packet;size=48;}
        h_assert(video_is_key(r,i)==key && video_dts(r,i)==1001*i &&
                 video_pts(r,i)==1001*i && video_sample_duration(r,i)==1001,"sample timing");
        let actual=video_packet(r,i);
        h_assert(actual && video_sample_size(r,i)==size && h_bytes(actual,expected,size),"packet bytes");
        let yuv=video_read_yuv(r);h_assert(yuv && h_bytes(yuv,red,6144),"decoded red");
        i=i+1;
    }
    h_assert(!video_read_yuv(r) && video_seek(r,4) && video_read_yuv(r),"end and seek");
    return video_close(r);
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"mp4_write scratch.mp4");let path=load64(argv+8);
    let baseline=h_unhex("0142c00affe100156742c00ada7b011000000300100000030320f1226a01000568ce0f2c80");
    let key=h_unhex("000000136588840bf118a00024731c0004436380009ad6");
    let m=video_mp4_mux_open(path,16,16,24,1,1,baseline,37);
    h_assert(m && video_mp4_sample(m,key,23,1) && video_mp4_mux_close(m),"single-frame Baseline");
    let r=video_open(path);h_assert(r && video_read_yuv(r) && video_close(r),"Baseline readback");
    let old=h_read(path);let n=h_file_size;
    let config=h_unhex("0164000affe100186764000aacd94426c044000003000400000300c83c48965801000668ebe3cb22c0fdf8f800");
    let idr=h_unhex("000000266588840033fffedf32f814cdc589cecc805c9e94c25c763716bf83028621f03eb790963f9081");
    let p=h_unhex("0000000a419a246c42bffe388dc0");
    mux_failures(path,config,idr,p);
    let after=h_read(path);h_assert(h_file_size==n && h_bytes(old,after,n),"failed writer replaced original");
    mux_high(path,config,idr,p);return 0;
}
