import "codec.flex";
import "mp4.flex";
import "audio.flex";
import "avc.flex";
import "hevc.flex";
import "av1_decode.flex";
import "av1_packet.flex";
import "hdr10_preview.flex";

// Opening a container only builds its index. Allocate decoder and frame
// buffers lazily so even unsupported bitstreams can be inspected.
fn video_open(path) {return video_read_open(path);}
fn vid_planar(r) {return video_codec(r)==VIDEO_AVC || video_codec(r)==VIDEO_HEVC || video_codec(r)==VIDEO_AV1;}
fn vid_reset_decoder(r) {
    let dec=load64(r+128);
    if dec {
        if video_codec(r)==VIDEO_HEVC {
            if load64(dec+1016) {syscall(11,load64(dec+1016),VH_INVERSE_BYTES,0,0,0,0);}
            hevc_close(dec);
        }
        else if video_codec(r)==VIDEO_AV1 {video_av1_decoder_close(dec);}
        else {avc_close(dec);}
        store64(r+128,0);
    }
    return 0;
}
// The first random access point may supply the only sequence header, or
// finalize coding tools after a muxer has written av1C (e.g. restoration
// in SVT-AV1). Validate both against the same profile, level, format and
// dimensions. Later headers must match the one used to size the decoder.
fn vid_av1_decoder(r,p,n,w,h) {
    if n<4 {return 0;}
    let e=vid_entry(r,0);
    if !e || !video_is_key(r,0) {return video_av1_decoder_open(p,n,w,h);}
    // Keep borrowed packet and configuration storage untouched.
    let len=vid_min(load64(e+8),1048576);let bytes=308+len;
    let d=alloc(bytes);if d<=0 {return 0;}
    let dec=0;
    if (n==4 || vid_av1_config(d,p,n,w,h)) && vid_read_at(load64(r+8),load64(e),d+308,len) {
        let seq=vid_av1_sequence_obu(d,d+308,len);
        if seq {
            bytes_copy(seq-4,p,4);
            dec=video_av1_decoder_open(seq-4,4+load64(d)+load64(d+40)-seq,w,h);
            if dec && n>4 && (video_av1_primaries(d)!=video_av1_primaries(dec) ||
                              video_av1_transfer(d)!=video_av1_transfer(dec) ||
                              video_av1_full_range(d)!=video_av1_full_range(dec) ||
                              video_av1_matrix(d)!=video_av1_matrix(dec)) {dec=video_av1_decoder_close(dec);}
        }else if n>4 {dec=video_av1_decoder_open(p,n,w,h);}
    }
    syscall(11,d,bytes,0,0,0,0);return dec;
}
fn video_decoder_ready(r) {
    if !r || video_codec(r)==VIDEO_AAC {return 0;}
    if !vid_planar(r) || load64(r+128) {return 1;}
    let w=video_width(r);let h=video_height(r);let p=video_config(r);let n=video_config_size(r);
    if (w|h)&1 {return 0;}
    let dec=0;
    if video_codec(r)==VIDEO_HEVC {dec=hevc_open(p,n,w,h);}
    else if video_codec(r)==VIDEO_AV1 {dec=vid_av1_decoder(r,p,n,w,h);}
    else {dec=avc_open(p,n,w,h);}
    store64(r+128,dec);return dec!=0;
}
fn video_depth(r) {
    if !video_decoder_ready(r) {return 0;}
    if video_codec(r)==VIDEO_HEVC {return hevc_depth(load64(r+128));}
    return 8;
}
fn video_yuv_bytes(r) {
    if !r || !vid_planar(r) {return 0;}
    let depth=video_depth(r);if !depth {return 0;}
    let n=video_width(r)*video_height(r)*3/2;
    if depth>8 {return n*2;}return n;
}
fn video_is_hdr10(r) {
    if r<=0 || video_codec(r)!=VIDEO_HEVC || video_depth(r)!=10 {return 0;}
    if load64(r+184) {return load64(r+184)==2;}
    return hevc_is_hdr10(load64(r+128));
}
// A custom decoder can return its own surface for an immediate frame.
// Pictures decoded ahead of display must be packed into the supplied
// queue slot so either the CPU or GPU reader can present them later. A
// decoder can also save a cache tag for use when the picture is released.
fn vid_decode_bytes(r,p,n,out,decode,ctx,slot) {
    let dec=load64(r+128);
    if decode {return ffi_call(decode,ctx,dec,p,n,out,slot);}
    if video_codec(r)==VIDEO_HEVC {return hevc_decode_into(dec,p,n,out,0,0);}
    if video_codec(r)==VIDEO_AV1 {
        let yuv=video_av1_decode(dec,p,n);
        if !yuv || !out {return yuv;}
        return bytes_copy(out,yuv,video_yuv_bytes(r));
    }
    return avc_decode_into(dec,p,n,out,0,0);
}
fn vid_decode_sample(r,i,out,decode,ctx,slot) {
    let p=video_packet(r,i);if !p {return 0;}
    return vid_decode_bytes(r,p,video_sample_size(r,i),out,decode,ctx,slot);
}
fn vid_present_slot(r,slot,out,decode,ctx) {
    let p=load64(slot+8);if !out {return p;}
    // A null packet requests a still-resident copy of a tagged picture.
    if decode && load64(slot+16) {
        let cached=ffi_call(decode,ctx,load64(r+128),0,0,out,slot);
        if cached {return cached;}
    }
    return bytes_copy(out,p,video_yuv_bytes(r));
}
fn vid_present(r,frame,out,decode,ctx) {
    let q=load64(r+160);if !q {return vid_decode_sample(r,frame,out,decode,ctx,0);}
    let target=video_sample_index(r,frame);let i=load64(q+16);
    if target<i {
        let slot=vid_release(q,target);if !slot {return 0;}
        return vid_present_slot(r,slot,out,decode,ctx);
    }
    while i<=target {
        let dst=out;let slot=0;
        if i!=target && video_frame_index(r,i)>frame {
            slot=vid_reserve(q,video_yuv_bytes(r));if !slot {return 0;}
            dst=load64(slot+8);
        }
        let p=vid_decode_sample(r,i,dst,decode,ctx,slot);if !p {return 0;}
        if i==target {store64(q+16,i+1);return p;}
        if slot {store64(slot,i+1);}
        i=i+1;store64(q+16,i);
    }
    return 0;
}
fn video_read_yuv(r) {return vid_read_into(r,0,0,0);}
fn vid_read_into(r,out,decode,ctx) {
    if !r || !vid_planar(r) || load64(r+40)>=video_frames(r) || !video_decoder_ready(r) {return 0;}
    let frame=load64(r+40);
    // A hardware-only AV1 DPB has no CPU pixels. Rebuild on the first
    // actual software read, never on a hardware seek or close.
    if !decode && video_codec(r)==VIDEO_AV1 && load64(load64(r+128)+4016) {
        if !video_seek(r,frame) || !video_decoder_ready(r) {return 0;}
    }
    let yuv=vid_present(r,frame,out,decode,ctx);
    if yuv {store64(r+40,frame+1);store64(r+152,0);}
    return yuv;
}
fn vid_component(v) {
    if v<0 {return 0;}if v>65535 {return 255;}return v>>8;
}
// Fixed-point BT.601 (default), BT.709 or BT.2020 NCL with nearest-neighbour chroma.
fn vid_yuv_lane(p,i,wide) {
    if !wide {return load8(p+i);}
    return load8(p+2*i)|(load8(p+2*i+1)<<8);
}
fn vid_rgb(l,red,green,blue,shift) {
    return 0xff000000|vid_component((l+red)>>shift)|
           (vid_component((l+green)>>shift)<<8)|(vid_component((l+blue)>>shift)<<16);
}
// One launch word also describes the CPU conversion. Five unsigned
// ten-bit coefficients followed by the black level and depth shift.
fn vid_yuv_params(r) {
    let dec=load64(r+128);let full=0;let matrix=0;let shift=0;
    if video_codec(r)==VIDEO_HEVC {
        full=hevc_full_range(dec);matrix=hevc_matrix(dec);shift=hevc_depth(dec)-8;
    }else if video_codec(r)==VIDEO_AV1 {
        full=video_av1_full_range(dec);matrix=video_av1_matrix(dec);
    }else {full=avc_full_range(dec);matrix=avc_matrix(dec);}
    if load64(r+184) {matrix=load64(r+168);full=load64(r+176);}
    let black=16;let gain=298;let rv=409;let gu=100;let gv=208;let bu=516;
    if full {
        black=0;gain=256;rv=359;gu=88;gv=183;bu=454;
        if matrix==1 {rv=403;gu=48;gv=120;bu=475;}
        if matrix==9 {rv=377;gu=42;gv=146;bu=482;}
    }else if matrix==1 {rv=459;gu=55;gv=136;bu=541;}
    else if matrix==9 {rv=430;gu=48;gv=167;bu=548;}
    return gain|(rv<<10)|(gu<<20)|(gv<<30)|(bu<<40)|(black<<50)|(shift<<56);
}
fn vid_yuv_rgba(r,p,w,h,dst) {
    if video_is_hdr10(r) {
        let slot=load64(r+128)+1016;
        if !load64(slot) {
            let table=alloc(VH_INVERSE_BYTES);if table<=0 {return 0;}
            vh_inverse_table(table);store64(slot,table);
        }
        return vh_preview(load64(slot),dst,p,w,h);
    }
    let params=vid_yuv_params(r);
    let gain=params&1023;let rv=(params>>10)&1023;let gu=(params>>20)&1023;
    let gv=(params>>30)&1023;let bu=(params>>40)&1023;
    let black=(params>>50)&63;let shift=params>>56;
    // Each 4:2:0 chroma sample supplies four neighbouring luma samples.
    // Share its three colour contributions across the entire square.
    let center=128<<shift;let bias=center-gain*(black<<shift);
    let size=w*h;let c=size;let y=0;
    while y<h {
        let at=y*w;let end=at+w;
        while at<end {
            let d=vid_yuv_lane(p,c,shift)-center;let e=vid_yuv_lane(p,c+size/4,shift)-center;
            let red=bias+rv*e;let green=bias-gu*d-gv*e;let blue=bias+bu*d;
            let q=dst+4*at;
            let a=vid_rgb(gain*vid_yuv_lane(p,at,shift),red,green,blue,shift);
            let b=vid_rgb(gain*vid_yuv_lane(p,at+1,shift),red,green,blue,shift);
            store64(q,a|(b<<32));
            a=vid_rgb(gain*vid_yuv_lane(p,at+w,shift),red,green,blue,shift);
            b=vid_rgb(gain*vid_yuv_lane(p,at+w+1,shift),red,green,blue,shift);
            store64(q+4*w,a|(b<<32));
            at=at+2;c=c+1;
        }
        y=y+2;
    }
    return dst;
}
fn video_read_frame(r) {
    if !r || load64(r+40)>=video_frames(r) || !video_decoder_ready(r) {return 0;}
    let w=video_width(r);let h=video_height(r);let codec=video_codec(r);
    if !load64(r+136) {
        let bytes=w*h*4;if !vid_planar(r) {bytes=bytes*2;}
        let data=alloc(bytes);if data<=0 {return 0;}
        store64(r+136,data);store64(r+144,bytes);store64(r+96,data);
        if !vid_planar(r) {store64(r+104,data+w*h*4);}
    }
    let dst=load64(r+96);
    if vid_planar(r) {
        let yuv=video_read_yuv(r);if !yuv {return 0;}
        if !vid_yuv_rgba(r,yuv,w,h,dst) {return 0;}
    }else {
        let i=load64(r+40);let packet=video_packet(r,i);let prev=0;
        if i {prev=load64(r+104);}
        if !packet || !video_decode(codec,w,h,packet,video_sample_size(r,i),prev,dst) {return 0;}
        store64(r+96,load64(r+104));store64(r+104,dst);store64(r+40,i+1);
    }
    store64(r+152,dst);return dst;
}
fn video_next(r) {return video_read_frame(r)!=0;}
fn video_pixels(r) {if !r {return 0;}return load64(r+152);}
// A sync sample may be an open-GOP I picture. Leading pictures that
// follow it in decode order can still depend on the preceding group.
// Restart only on IDR, where the reference buffer is explicitly cleared.
fn vid_is_idr(r,sample) {
    if !video_is_key(r,sample) || video_frame_index(r,sample)!=sample {return 0;}
    let p=video_packet(r,sample);if !p {return 0;}
    let end=p+video_sample_size(r,sample);let config=video_config(r);
    if video_codec(r)==VIDEO_AV1 {return vid_av1_picture(load64(r+128),p,end-p,0)==1;}
    let hevc=video_codec(r)==VIDEO_HEVC;let at=4;if hevc {at=21;}
    let width=1+(load8(config+at)&3);
    while end-p>width {
        let n=0;let i=0;
        while i<width {n=(n<<8)|load8(p);p=p+1;i=i+1;}
        if !n || n>end-p {return 0;}
        if hevc {
            let kind=(load8(p)>>1)&63;
            if kind<32 {return kind==19 || kind==20;}
        }else {
            let kind=load8(p)&31;
            if kind>=1 && kind<=5 {return kind==5;}
        }
        p=p+n;
    }
    return 0;
}

// Reconstruct the reference state before the requested display frame.
// Some MOV encoders flag dependent RPZA samples as independent.
fn video_seek(r,i) {return vid_seek_with(r,i,0,0);}
fn vid_seek_with(r,i,decode,ctx) {
    if !vid_entry(r,i) || !video_decoder_ready(r) {return 0;}

    let start=0;
    if vid_planar(r) {
        start=vid_min(i,video_sample_index(r,i));
        while start && !vid_is_idr(r,start) {start=start-1;}
        vid_restart_order(r,start);
        vid_reset_decoder(r);
    }
    store64(r+40,start);store64(r+152,0);
    while load64(r+40)<i {
        if vid_planar(r) {if !vid_read_into(r,0,decode,ctx) {return 0;}}
        else if !video_read_frame(r) {return 0;}
    }
    store64(r+152,0);return 1;
}
fn video_read_close(r) {
    if !r {return 0;}
    if video_codec(r)==VIDEO_AAC {return video_audio_close(r);}
    vid_reset_decoder(r);
    if load64(r+136) {syscall(11,load64(r+136),load64(r+144),0,0,0,0);}
    syscall(3,load64(r+8),0,0,0,0,0);
    vid_drop_index(r);return 1;
}
fn video_close(r) {return video_read_close(r);}
