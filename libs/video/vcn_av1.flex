// VA-API AV1 Main, 8-bit 4:2:0, one shown frame per picture. VCN
// generates the compressed tiles and updates the packed frame header.
// In the shared session, AV1 uses 808 for the fixed header bit count,
// 832 for the packed sequence, 4096 for the tile group, 4160 for a
// regenerated sequence and 4352 for two bounded bit readers.
import "vcn_params.flex";
import "avc_high_headers.flex";
import "av1_packet.flex";

// Sequence and frame headers use the same bounded MSB-first writer as
// AVC. AV1 OBUs have explicit leb128 lengths and no emulation prevention.
fn vcn_av1_seq_obu(w,p,level,x,y,xb,yb) {
    avce_start(w,p+2,64);
    avce_put(w,0,24); // Main, video, no model timing, one operating point
    avce_put(w,level,5);avce_put(w,0,1);
    avce_put(w,xb-1,4);avce_put(w,yb-1,4);
    avce_put(w,x,xb);avce_put(w,y,yb);
    avce_put(w,0,8); // no frame IDs, 64x64 SB, no intra or compound tools
    avce_put(w,1,1);avce_put(w,0,2); // order hints, no joint compound or MV projection
    avce_put(w,0,2);avce_put(w,7,3); // no screen tools, 8-bit order hints
    avce_put(w,2,3); // CDEF, no super-resolution or restoration
    avce_put(w,1,3);avce_put(w,0x010101,24); // 8-bit color, BT.709
    avce_put(w,0,5); // limited range, unknown chroma position, shared UV Q, no grain
    let len=avce_stop(w);if !len {return 0;}
    store8(p,10);store8(p+1,len);return len+2;
}
fn vcn_av1_sequence(s,e) {
    let width=load64(e+48);let height=load64(e+56);
    if width<2 || height<2 || width>4096 || height>4096 || ((width|height)&1) {return 0;}
    let x=width-1;let y=height-1;
    let xb=word_high_bit(x)+1;let yb=word_high_bit(y)+1;
    // VAEncSequenceParameterBufferAV1 (88 bytes). Request level 6.3
    // within libva's seq_level_idx range of 0..23.
    let seq=e+1536;let w=e+768;
    store8(seq+1,19);bytes_store32(seq+4,video_encoder_interval(s));bytes_store32(seq+8,1);
    bytes_store32(seq+16,(3<<17)|(1<<12)|(1<<8));store8(seq+20,7);
    if !vcn_av1_seq_obu(w,e+832,19,x,y,xb,yb) {return 0;}

    // VAEncPictureParameterBufferAV1 (1032 bytes). All reference names
    // index slot zero. Inter pictures search only LAST and replace it.
    let pic=e+2688;
    hsa_u16_le(pic,x);hsa_u16_le(pic+2,y);bytes_fill(pic+12,255,32);
    store8(pic+77,4); // switchable interpolation
    store8(pic+94,1);store8(pic+95,255);
    bytes_store32(pic+100,2<<7); // TX_MODE_SELECT, single reference
    bytes_store32(pic+952,1);store8(pic+960,2); // frame size offset and obu_has_size_field
    // The width bound permits one tile column. Split into two uniform
    // rows above 2304 superblocks, still in one VAEncTileGroupBufferAV1.
    let cols=(width+63)>>6;let rows=(height+63)>>6;let split=cols*rows>2304;
    store8(pic+260,1);store8(pic+261,1+split);store8(e+4097,split);
    if split {hsa_u16_le(pic+390,(rows-1)>>1);}

    // Publish maximum parameters (31), as unrestricted per-picture QP
    // gives no Annex A peak bitrate or compression ratio guarantee.
    let cfg=e+512;
    store8(cfg,129);store8(cfg+1,31);store8(cfg+2,12);store8(cfg+3,0);
    let n=vcn_av1_seq_obu(w,cfg+4,31,x,y,xb,yb);if !n {return 0;}
    return n+4;
}
fn vcn_av1_header(e,num,q) {
    let w=e+768;let p=e+6544;
    // VAConfigAttribEncAV1Ext2 on VCN reserves two bytes for obu_size.
    // The driver replaces this placeholder after encoding the tile group.
    avce_start(w,p+3,64);
    avce_put(w,1+2*(num!=0),4); // shown key or inter
    if num {avce_put(w,0,1);} // error_resilient_mode
    avce_put(w,0,2);avce_put(w,num&255,8); // adaptive CDF, fixed size, order_hint
    if num {
        avce_put(w,0,3);avce_put(w,1,8); // primary LAST, refresh slot zero
        avce_put(w,0,22); // explicit reference indexes, all zero
    }
    avce_put(w,0,1); // render size equals frame size
    if num {avce_put(w,2,3);} // quarter precision, switchable filter, simple motion
    avce_put(w,0,1); // allow frame-end CDF update
    avce_put(w,1,1); // uniform tiles, minimum number of columns and rows
    store64(e+808,load64(w+8)); // invariant bits through uniform_tile_spacing_flag
    if load64(e+48)>64 {avce_put(w,0,1);}
    if load64(e+56)>64 {avce_put(w,0,1);}
    if load8(e+2688+261)>1 {avce_put(w,3,3);} // tile zero, four-byte tile sizes
    avce_put(w,q,8);avce_put(w,0,6); // no quantizer deltas, matrix or segmentation
    avce_put(w,0,16);avce_put(w,0,16); // initial loop filter and CDEF parameters
    avce_put(w,1,1); // TX_MODE_SELECT
    if num {avce_put(w,0,1);} // single reference
    avce_put(w,0,1); // full transform set
    if num {avce_put(w,0,7);} // identity global motion
    if !avce_put(w,0,(-load64(w+8))&7) || load64(w+32) {return 0;}
    let n=load64(w+8)>>3;
    store8(p,50);store8(p+1,128|n);store8(p+2,0);return n+3;
}
fn vcn_av1_picture(s,e,pts,qp) {
    let num=pts%video_encoder_interval(s);let key=!num;store64(e+136,key);
    let pic=e+2688;let current=bytes_load32(e+36+4*(pts&1));
    let prev=4294967295;if !key {prev=bytes_load32(e+40-4*(pts&1));}
    bytes_store32(pic+4,current);bytes_store32(pic+8,bytes_load32(e+24));
    bytes_store32(pic+12,prev);store8(pic+52,7*key);store8(pic+53,num);
    store8(pic+54,1+254*key);bytes_store32(pic+56,!key);
    bytes_store32(pic+64,512|(key<<2)|(!key)); // OBU_FRAME, resilient keys
    // Match video_av1_qp for QP 1..51. VCN has no lossless mode and
    // interprets qindex 0 as a driver default, so clamp QP 0 to index 1.
    let k=0;if qp {k=qp-1;}
    let q=1+3*k+k*k/25;store8(pic+88,q);
    return vcn_av1_header(e,num,q);
}
fn vcn_av1_packed(e,kind,p,n) {
    let param=e+6512;
    bytes_store32(param,kind);bytes_store32(param+4,n*8);store8(param+8,1);
    return vcn_param(e,25,param,28) && vcn_param(e,26,p,n);
}
fn vcn_av1_parameters(s,e,pts,qp) {
    let n=vcn_av1_picture(s,e,pts,qp);if !n {return 0;}
    if load64(e+136) && (!vcn_param(e,22,e+1536,88) ||
       !vcn_av1_packed(e,1,e+832,load8(e+833)+2)) {return 0;}
    return vcn_param(e,23,e+2688,1032) && vcn_av1_packed(e,2,e+6544,n) &&
           vcn_param(e,24,e+4096,20);
}

// Mesa may round the sequence width up to eight and choose wider size
// fields. Verify the complete sequence with those dimensions before
// substituting av1C's visible size. Both use the same AV1 8x8 grid.
fn vcn_av1_check_sequence(e,d) {
    let p=load64(d);let n=load64(d+40);
    av1d_bits(d,30);
    let xb=1+av1d_bits(d,4);let yb=1+av1d_bits(d,4);
    let x=av1d_bits(d,xb);let y=av1d_bits(d,yb);
    let width=load64(e+48);let height=load64(e+56);
    if av1d_error(d) || (x+1!=width && x+1!=((width+7)& -8)) || y+1!=height {return 0;}
    let expected=e+4160;
    return vcn_av1_seq_obu(e+768,expected,load8(e+1537),x,y,xb,yb)==n+2 &&
           bytes_common_prefix(expected+2,p,n)==n;
}
// The driver may split uniform tiles further. For instance, Mesa can
// return four rows for a 4096 x 2306 picture submitted with two rows.
// Each axis is at most 64 superblocks and therefore needs at most six
// increment bits. Validate the returned AV1 layout and context tile.
fn vcn_av1_tiles(e,d) {
    let cols=(load64(e+48)+63)>>6;let rows=(load64(e+56)+63)>>6;
    let x=0;while (1<<x)<cols && av1d_bit(d) {x=x+1;}
    let y=(!x && cols*rows>2304);
    while (1<<y)<rows && av1d_bit(d) {y=y+1;}
    if x+y {
        let w=(cols+(1<<x)-1)>>x;let h=(rows+(1<<y)-1)>>y;
        let tiles=((cols+w-1)/w)*((rows+h-1)/h);
        if tiles>512 || av1d_bits(d,x+y)>=tiles || av1d_bits(d,2)!=3 {return 0;}
    }
    return !av1d_error(d);
}
// Check the shown frame type, order, references, crop and quantizer
// against our packed header. VCN chooses the context tile and filters.
fn vcn_av1_check_frame(e,d) {
    let bits=load64(e+808);let header=load8(e+6545)&127;
    if !bits || load64(d+40)<=header {return 0;}
    let expected=d+48;av1d_reader(expected,e+6547,header);
    while bits {
        let k=vid_min(bits,32);
        if av1d_bits(d,k)!=av1d_bits(expected,k) {return 0;}
        bits=bits-k;
    }
    let pic=e+2688;
    return vcn_av1_tiles(e,d) && av1d_bits(d,8)==load8(pic+88) &&
           !av1d_bits(d,6) && !av1d_error(d);
}
fn vcn_av1_packet(e,src,n) {
    let cap=load64(e+80);if src<=0 || n<1 || n>cap {return 0;}
    let d=e+4352;let p=src;let end=p+n;let key=load64(e+136);let seq=0;
    while p<end {
        let next=av1d_obu(d,p,end,1);if !next {return 0;}
        let kind=load64(d+32);let len=load64(d+40);
        if kind==2 {
            if p!=src || len {return 0;}
        }else if kind==1 {
            if seq || !key || !vcn_av1_check_sequence(e,d) {return 0;}
            seq=1;
        }else if kind==6 {
            if next!=end || seq!=key || !vcn_av1_check_frame(e,d) {return 0;}
            let prefix=0;if key {prefix=load8(e+517)+2;}
            if end-p>cap-prefix {return 0;}
            let dst=e+8192;if key {bytes_copy(dst,e+516,prefix);}
            bytes_copy(dst+prefix,p,end-p);return prefix+end-p;
        }else {return 0;}
        p=next;
    }
    return 0;
}
