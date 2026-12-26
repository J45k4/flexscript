// H.264 Constrained Baseline and High, one short-term reference. Submit
// VA parameters plus the same packed SPS and PPS used by the MP4 mux.
import "vcn_params.flex";
import "avc_high_headers.flex";

fn vcn_sequence(s,e,level) {
    // VAEncSequenceParameterBufferH264 (1132 bytes).
    let seq=e+1536;let w=load64(e+48);let h=load64(e+56);
    let gop=video_encoder_interval(s);let high=video_encoder_codec(s)==VIDEO_HIGH;
    store8(seq+1,level);bytes_store32(seq+4,gop);bytes_store32(seq+8,gop);
    bytes_store32(seq+12,1);bytes_store32(seq+20,1);
    hsa_u16_le(seq+24,(w+15)/16);hsa_u16_le(seq+26,(h+15)/16);
    // 4:2:0 progressive, direct_8x8, 4-bit frame_num, POC 2 or 8-bit POC 0.
    let fields=37|(2<<10);if high {fields=37|(4<<12);}
    bytes_store32(seq+28,fields);
    if (w|h)&15 {
        store8(seq+1068,1);bytes_store32(seq+1076,(load64(e+64)-w)/2);
        bytes_store32(seq+1084,(load64(e+72)-h)/2);
    }
    store8(seq+1088,1);bytes_store32(seq+1092,7|(10<<3)|(10<<8)|(1<<13)|(1<<15));
    store8(seq+1096,1);bytes_store32(seq+1100,1);bytes_store32(seq+1104,1);
    bytes_store32(seq+1108,video_encoder_scale(s));bytes_store32(seq+1112,2*video_encoder_rate(s));
    if high {
        return avch_config(e+768,e+512,e+832,w,h,video_encoder_rate(s),video_encoder_scale(s),level,0);
    }
    return avce_config(e+768,e+512,e+832,w,h,video_encoder_rate(s),video_encoder_scale(s),level);
}
fn vcn_reference(p,id,num) {
    bytes_store32(p,id);bytes_store32(p+4,num&15);bytes_store32(p+8,8);
    bytes_store32(p+12,2*num);bytes_store32(p+16,2*num);return 1;
}
fn vcn_invalid(p,n) {
    while n {bytes_store32(p,4294967295);bytes_store32(p+8,1);n=n-1;p=p+36;}
    return 0;
}
fn vcn_picture(s,e,pts,qp) {
    let high=video_encoder_codec(s)==VIDEO_HIGH;
    let interval=video_encoder_interval(s);let num=pts%interval;let key=!num;
    // VAEncPictureParameterBufferH264 (648 bytes). Alternate between two
    // reconstruction surfaces. Skip the previous surface entirely at IDR.
    let pic=e+2688;let slice=e+3344;
    let current=bytes_load32(e+36+4*(pts&1));let prev=bytes_load32(e+40-4*(pts&1));
    vcn_reference(pic,current,num);vcn_invalid(pic+36,16);
    if !key {vcn_reference(pic+36,prev,num-1);}
    bytes_store32(pic+612,bytes_load32(e+24));hsa_u16_le(pic+620,num&15);store8(pic+622,26);
    let flags=512|2|key;
    if high {flags=flags|8|(2<<5)|256;}
    bytes_store32(pic+628,flags);
    // VAEncSliceParameterBufferH264 (3140 bytes).
    bytes_store32(slice+4,load64(e+64)*load64(e+72)/256);bytes_store32(slice+8,4294967295);
    store8(slice+12,2*key);hsa_u16_le(slice+14,(pts/interval)&1);hsa_u16_le(slice+16,(num*2)&255);
    vcn_invalid(slice+36,64);
    if !key {vcn_reference(slice+36,prev,num-1);}
    store8(slice+3119,qp-26);store64(e+136,key);return 1;
}
fn vcn_slice(s,e,pts,qp) {
    let w=e+768;let param=e+6512;let data=e+6544;
    let interval=video_encoder_interval(s);let frame=pts%interval;
    vid_put32(data,1);store8(data+4,65+36*(!frame));
    avce_start(w,data+5,64);
    if video_encoder_codec(s)==VIDEO_AVC {
        avce_slice_header(w,frame,pts/interval,qp);
    }else {
        avce_ue(w,0);avce_ue(w,5+2*(!frame));avce_ue(w,0);
        avce_put(w,frame&15,4);
        if !frame {avce_ue(w,(pts/interval)&1);}
        avce_put(w,(frame*2)&255,8);
        if frame {avce_put(w,0,3);avce_ue(w,0);}else {avce_put(w,0,2);}
        avce_se(w,qp-26);avce_ue(w,0);avce_se(w,0);avce_se(w,0);
    }
    let bits=load64(w+8);avce_put(w,0,(-bits)&7);
    bytes_store32(param,3);bytes_store32(param+4,bits+40);store8(param+8,0);
    return !load64(w+32) && vcn_param(e,25,param,28) && vcn_param(e,26,data,5+(bits+7)/8);
}
fn vcn_parameters(s,e,pts,qp) {
    let key=load64(e+136);let cfg=e+512;let sps=vid_u16(cfg+6);
    if key && (!vcn_param(e,22,e+1536,1132) || !vcn_packed(e,1,cfg+8,sps)) {return 0;}
    return vcn_param(e,23,e+2688,648) && (!key || vcn_packed(e,2,cfg+11+sps,vid_u16(cfg+9+sps))) &&
           vcn_param(e,24,e+3344,3140) && vcn_slice(s,e,pts,qp);
}
