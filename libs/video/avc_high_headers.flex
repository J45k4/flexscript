// Progressive High Profile 8-bit 4:2:0. B pictures never become
// references, so the two anchors and one frame of reordering suffice
// regardless of how many consecutive B pictures use the same pair.
import "avc_headers.flex";
import "avc_refs.flex";

fn avch_config(w,dst,tmp,width,height,rate,scale,level,reorder) {
    let cols=(width+15)>>4;let rows=(height+15)>>4;
    avce_start(w,tmp,96);
    avce_put(w,100,8);avce_put(w,0,8);avce_put(w,level,8);
    avce_ue(w,0);avce_ue(w,1);avce_ue(w,0);avce_ue(w,0);
    avce_put(w,0,2); // no transform bypass or custom scaling lists
    avce_ue(w,0);avce_ue(w,0);avce_ue(w,4); // frame_num 4 bits, POC type 0, LSB 8 bits
    avce_ue(w,1+reorder);avce_put(w,0,1);
    avce_ue(w,cols-1);avce_ue(w,rows-1);avce_put(w,3,2);
    let crop=(width|height)&15;avce_put(w,crop!=0,1);
    if crop {
        avce_ue(w,0);avce_ue(w,(16*cols-width)>>1);
        avce_ue(w,0);avce_ue(w,(16*rows-height)>>1);
    }
    avce_put(w,1,1); // VUI
    avce_put(w,1,1);avce_put(w,1,8);avce_put(w,0,1); // square pixels
    avce_put(w,1,1);avce_put(w,5,3);avce_put(w,0,1);avce_put(w,1,1);
    avce_put(w,0x010101,24); // limited-range BT.709
    avce_put(w,1,1);avce_ue(w,1);avce_ue(w,1); // centred chroma
    avce_put(w,1,1);avce_put(w,scale,32);avce_put(w,2*rate,32);avce_put(w,1,1);
    avce_put(w,0,3);avce_put(w,3,2); // no HRD, permit edge extension
    avce_ue(w,0);avce_ue(w,0);avce_ue(w,10);avce_ue(w,10);
    avce_ue(w,reorder);avce_ue(w,1+reorder);
    let n=avce_stop(w);if !n {return 0;}
    store8(dst,1);bytes_copy(dst+1,tmp,3);store8(dst+4,255);store8(dst+5,225);
    n=avce_nal(dst+8,103,tmp,n);vid_put16(dst+6,n);
    let p=dst+8+n;store8(p,1);
    avce_start(w,tmp,96);
    avce_ue(w,0);avce_ue(w,0);avce_put(w,2,2); // CABAC
    avce_ue(w,0);avce_ue(w,0);avce_ue(w,0); // one active reference on each list
    avce_put(w,2,3); // unweighted P, implicit distance-weighted B prediction
    avce_se(w,0);avce_se(w,0);avce_se(w,0);
    avce_put(w,4,3);avce_put(w,2,2);avce_se(w,0); // deblock, transform_8x8, flat weights
    n=avce_stop(w);if !n {return 0;}
    n=avce_nal(p+3,104,tmp,n);vid_put16(p+1,n);
    // AVCDecoderConfigurationRecord High Profile extension. No SPS Ext.
    vid_put32(p+3+n,0xfdf8f800);
    return p+7+n-dst;
}

fn avch_header(w,b,kind,nal,pts,interval,qp) {
    let st=7;let num=0;
    if kind>1 {
        st=kind+3;
        // All disposable B pictures share the next reference's number.
        num=(load64(b+3976)+1)&15;
    }
    avce_ue(w,0);avce_ue(w,st);avce_ue(w,0);avce_put(w,num,4);
    if kind==1 {avce_ue(w,(pts/interval)&1);}
    avce_put(w,(2*(pts%interval))&255,8);
    if kind==1 {avce_put(w,0,2);}
    else {
        // For B picture lists, use temporal direct and no modifications.
        // A P picture has no L1 but includes a sliding-window marking bit.
        avce_put(w,0,3+(kind==3));avce_ue(w,0); // cabac_init_idc
    }
    avce_se(w,qp-26);avce_ue(w,0);avce_se(w,0);avce_se(w,0);
    let bits=load64(w+8);let n=(-bits)&7;
    if load64(w+32) || !avce_put(w,(1<<n)-1,n) {return 0;}
    // Let the native slice reader derive POC, reference lists, weighting
    // and DPB marking directly from the exact header we are going to send.
    store64(b,load64(w));store64(b+8,0);store64(b+16,bits);store64(b+24,0);
    if avc_header(b,nal)!=kind || load64(b+8)!=bits {return 0;}
    return load64(w+8)>>3;
}
