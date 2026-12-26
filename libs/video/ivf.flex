// Seekable AV1 IVF, constant-rate with one displayed frame per packet.
// The ordinary movie reader owns the resulting index and packet buffer.
import "av1_packet.flex";

// Preserve the whole OBU so seeking and decoding use a stable av1C
// record even after the first packet has been replaced.
fn vid_ivf_record(r,d,p,n) {
    let config=r+512;let seq=vid_av1_sequence_obu(d,p,n);
    if !seq {return 0;}
    let len=load64(d)+load64(d+40)-seq;
    store64(d+128,video_width(r));store64(d+136,video_height(r));
    if len>1048572 || !av1d_sequence_info(d,config,1) {return 0;}
    bytes_copy(config+4,seq,len);
    store64(r+112,config);store64(r+120,len+4);
    store64(d+160,config+4+(load64(d)-seq));store64(d+168,load64(d+40));
    return 1;
}
fn vid_read_ivf(fd,bytes,tmp) {
    if bytes<44 || bytes_load32(tmp+4)!=(32<<16) || !vid_tag(tmp+8,"AV01") {return 0;}
    let w=load8(tmp+12)|(load8(tmp+13)<<8);let h=load8(tmp+14)|(load8(tmp+15)<<8);
    let rate=bytes_load32(tmp+16);let scale=bytes_load32(tmp+20);let count=bytes_load32(tmp+24);
    if ((w|h)&1) || !video_bound(VIDEO_QTRLE,w,h) || !rate || !scale {return 0;}
    if count==4294967295 {count=0;}
    if count>1000000 || count>(bytes-32)/13 {return 0;}
    let r=alloc(512+1048576);if r<=0 {return 0;}
    store64(r,512+1048576);store64(r+8,fd);store64(r+24,rate);
    store64(r+48,VIDEO_AV1);store64(r+56,w);store64(r+64,h);
    let at=32;let i=0;let d=r+192;let step=1;
    while at<bytes {
        if bytes-at<12 || !vid_read_at(fd,at,tmp,12) {return vid_drop_index(r);}
        let n=bytes_load32(tmp);let stamp=load64(tmp+4);at=at+12;
        // A remuxer can use 1/24000 with a timestamp step of 1001
        // for the same movie we write as 1001/24000 with step one.
        // The first timestamp is zero. Infer the step once and require
        // it to remain constant, even when the count is unspecified.
        if i==1 {
            if stamp<1 || stamp>4294967295/scale {return vid_drop_index(r);}
            step=stamp;scale=scale*step;store64(load64(r+72)+32,scale);
        }
        if !n || n>bytes-at || stamp!=i*step || (count && i>=count) ||
           !vid_index_space(r,i+1) || !vid_grow(r+80,0,n,vid_packet_limit(r)) {return vid_drop_index(r);}
        let p=load64(r+80);
        if !vid_read_at(fd,at,p,n) || (!i && !vid_ivf_record(r,d,p,n)) {return vid_drop_index(r);}
        let kind=vid_av1_picture(d,p,n,0);
        if !kind || (!i && kind!=1) {return vid_drop_index(r);}
        let e=load64(r+72)+i*48;
        store64(e,at);store64(e+8,n);store64(e+16,i*scale);store64(e+24,i*scale);
        store64(e+32,scale);store64(e+40,kind==1);
        i=i+1;store64(r+32,i);at=at+n;
    }
    if !i || (count && count!=i) {return vid_drop_index(r);}
    store64(r+16,i*scale);return r;
}
