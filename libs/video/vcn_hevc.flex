// VA-API HEVC Main and Main 10, low delay with one previous reference.
// VCN uses 64x64 coding tree units and a single slice without wavefronts.
// Keep the SPS, PPS and slice layout in sync with the VA parameters.
import "vcn_params.flex";
import "hevc_enc_headers.flex";

fn vcn_hevc_sequence(s,e,level) {
    // VAEncSequenceParameterBufferHEVC, libva 1.x x86-64.
    let seq=e+1536;let ten=video_encoder_codec(s)==VIDEO_HEVC10;
    let rate=video_encoder_rate(s);let scale=video_encoder_scale(s);
    let gop=video_encoder_interval(s);
    store8(seq,1+ten);store8(seq+1,level);
    bytes_store32(seq+4,gop);bytes_store32(seq+8,gop);bytes_store32(seq+12,1);
    hsa_u16_le(seq+20,load64(e+64));hsa_u16_le(seq+22,load64(e+72));
    // 4:2:0, strong smoothing, AMP, low delay. No SAO or temporal MVP.
    bytes_store32(seq+24,1|(ten<<4)|(ten<<7)|(1<<10)|(1<<11)|(1<<16));
    store8(seq+29,3);store8(seq+31,3);store8(seq+32,4);store8(seq+33,4);
    store8(seq+52,1);bytes_store32(seq+56,9);store8(seq+60,1);
    bytes_store32(seq+72,scale);bytes_store32(seq+76,rate);
    if ten {
        let n=hevce_hdr10_sei(e+7328,64,e+832);if !n {return 0;}
        store64(e+7320,n);
    }
    return hevce_config_ctb(e+768,e+512,e+832,load64(e+48),load64(e+56),rate,scale,level,8+2*ten,64);
}
fn vcn_hevc_ref(p,id,poc,flags) {
    bytes_store32(p,id);bytes_store32(p+4,poc);bytes_store32(p+8,flags);return 1;
}
fn vcn_hevc_parameters(s,e,pts,qp) {
    let frame=pts%video_encoder_interval(s);let key=!frame;store64(e+136,key);
    let nal=1;if key {nal=20;}
    let current=bytes_load32(e+36+4*(pts&1));let prev=bytes_load32(e+40-4*(pts&1));
    let pic=e+2688;let slice=e+3344;
    vcn_hevc_ref(pic,current,frame,0);let i=0;
    while i<15 {
        vcn_hevc_ref(pic+28+28*i,4294967295,0,1);
        vcn_hevc_ref(slice+12+28*i,4294967295,0,1);
        vcn_hevc_ref(slice+432+28*i,4294967295,0,1);
        i=i+1;
    }
    if frame {
        vcn_hevc_ref(pic+28,prev,frame-1,16);vcn_hevc_ref(slice+12,prev,frame-1,16);
    }
    bytes_store32(pic+448,bytes_load32(e+24));store8(pic+452,255);
    store8(pic+454,26);store8(pic+505,nal);
    bytes_store32(pic+508,16|((2-key)<<1)|key);
    bytes_store32(slice+4,((load64(e+64)+63)>>6)*((load64(e+72)+63)>>6));
    store8(slice+8,1+key);store8(slice+1034,5);store8(slice+1035,qp-26);
    bytes_store32(slice+1040,1);
    let p=e+512+23;
    if key {
        if !vcn_param(e,22,e+1536,116) {return 0;}
        i=0;
        while i<2 {
            let n=vid_u16(p+3);if !vcn_packed(e,1,p+5,n) {return 0;}
            p=p+5+n;i=i+1;
        }
    }
    if !vcn_param(e,23,pic,576) || (key && !vcn_packed(e,2,p+5,vid_u16(p+3))) ||
       !vcn_param(e,24,slice,1076) {return 0;}
    let size=hevce_slice(e+768,e+832,128,frame,qp,0,0);
    let bytes=hevce_nal(e+1024,256,nal,e+832,size);
    return bytes && vcn_packed(e,3,e+1024,bytes);
}
