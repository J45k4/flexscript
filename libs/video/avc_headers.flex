// H.264 sequence and slice headers, with a single short-term reference.
// Timing is exact even for a fractional display rate such as 24000/1001.
import "avc_write.flex";

// Annex A frame size, per-axis and macroblock throughput limits. Start
// at Level 3 to permit a useful motion range even for small pictures.
fn avce_fits(cols,rows,rate,scale,fs,mbps) {
    return cols*rows<=fs && cols*cols<=8*fs && rows*rows<=8*fs &&
           cols*rows*rate<=mbps*scale;
}
fn avce_level_idc(x,y,r,s) {
    if avce_fits(x,y,r,s,1620,40500) {return 30;}
    if avce_fits(x,y,r,s,3600,108000) {return 31;}
    if avce_fits(x,y,r,s,5120,216000) {return 32;}
    if avce_fits(x,y,r,s,8192,245760) {return 40;}
    if avce_fits(x,y,r,s,8704,522240) {return 42;}
    if avce_fits(x,y,r,s,22080,589824) {return 50;}
    if avce_fits(x,y,r,s,36864,983040) {return 51;}
    if avce_fits(x,y,r,s,36864,2073600) {return 52;}
    if avce_fits(x,y,r,s,139264,4177920) {return 60;}
    if avce_fits(x,y,r,s,139264,8355840) {return 61;}
    if avce_fits(x,y,r,s,139264,16711680) {return 62;}
    return 0;
}
fn avce_vui(w,rate,scale) {
    avce_put(w,1,1);avce_put(w,1,8); // square pixels
    avce_put(w,0,1);avce_put(w,1,1); // no overscan, signal type present
    avce_put(w,5,3);avce_put(w,0,1);avce_put(w,1,1);
    avce_put(w,0x010101,24); // limited-range BT.709
    avce_put(w,1,1);avce_ue(w,1);avce_ue(w,1); // centred 2x2 chroma
    avce_put(w,1,1);avce_put(w,scale,32);avce_put(w,2*rate,32);avce_put(w,1,1);
    avce_put(w,0,3); // no HRD or pic_struct
    avce_put(w,1,1);avce_put(w,1,1); // restrictions, allow edge extension
    avce_ue(w,0);avce_ue(w,0);avce_ue(w,10);avce_ue(w,10);
    avce_ue(w,0);avce_ue(w,1); // no reordering, one reference
    return 1;
}
// Produce an AVCDecoderConfigurationRecord with 4-byte NAL lengths.
// dst has 256 bytes and tmp has 64, sufficient even with escaped timing.
fn avce_config(w,dst,tmp,width,height,rate,scale,level) {
    let x=(width+15)>>4;let y=(height+15)>>4;
    avce_start(w,tmp,64);
    avce_put(w,66,8);avce_put(w,192,8);avce_put(w,level,8);
    avce_ue(w,0);avce_ue(w,0);avce_ue(w,2); // SPS 0, 4-bit frame_num, POC type 2
    avce_ue(w,1);avce_put(w,0,1);
    avce_ue(w,x-1);avce_ue(w,y-1);
    avce_put(w,3,2); // progressive and direct_8x8_inference_flag
    let crop=(width|height)&15;avce_put(w,crop!=0,1);
    if crop {
        avce_ue(w,0);avce_ue(w,(16*x-width)>>1);
        avce_ue(w,0);avce_ue(w,(16*y-height)>>1);
    }
    avce_put(w,1,1);avce_vui(w,rate,scale);
    let bytes=avce_stop(w);if !bytes {return 0;}
    store8(dst,1);bytes_copy(dst+1,tmp,3);store8(dst+4,255);store8(dst+5,225);
    let n=avce_nal(dst+8,103,tmp,bytes);vid_put16(dst+6,n);
    let p=dst+8+n;store8(p,1);
    avce_start(w,tmp,64);
    avce_ue(w,0);avce_ue(w,0);avce_put(w,0,2); // PPS 0, SPS 0, CAVLC
    avce_ue(w,0);avce_ue(w,0);avce_ue(w,0);avce_put(w,0,3);
    avce_se(w,0);avce_se(w,0);avce_se(w,0);
    avce_put(w,4,3); // deblock control, unconstrained intra, no redundant pictures
    bytes=avce_stop(w);if !bytes {return 0;}
    n=avce_nal(p+3,104,tmp,bytes);vid_put16(p+1,n);
    return p+3+n-dst;
}
fn avce_slice_header(w,frame,id,qp) {
    avce_ue(w,0);avce_ue(w,5+2*!frame);avce_ue(w,0);
    avce_put(w,frame&15,4);
    if !frame {avce_ue(w,id&1);avce_put(w,0,2);}
    else {avce_put(w,0,3);} // one default reference, sliding window
    avce_se(w,qp-26);avce_ue(w,0);avce_se(w,0);avce_se(w,0);
    return !load64(w+32);
}
