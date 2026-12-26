// Low-overhead AV1 bitstream. Sequence and uncompressed frame headers
// use ordinary MSB-first fields. Tile payloads use the arithmetic coder.
import "av1_enc_motion.flex";

fn av1e_header(w,p) {
    store64(w,p);store64(w+8,0);
    return 1;
}
// Only fixed, internally bounded headers are written here. Both have
// less than 256 bits even at maximum frame and tile dimensions.
fn av1e_put(w,v,n) {
    let p=load64(w);let pos=load64(w+8);
    while n>0 {
        n=n-1;
        let dst=p+(pos>>3);
        if !(pos&7) {store8(dst,0);}
        if (v>>n)&1 {store8(dst,load8(dst)|(128>>(pos&7)));}
        pos=pos+1;
    }
    store64(w+8,pos);return 1;
}
fn av1e_header_size(w) {return (load64(w+8)+7)>>3;}

// An unrestricted quantizer and arbitrary input cannot guarantee Annex A
// compression ratios and peak bitrates. Use maximum parameters (31).
fn av1e_config(e) {
    let p=e+256;let w=e+384;
    store8(p,0x81);store8(p+1,31);store8(p+2,12);store8(p+3,0);
    store8(p+4,10); // OBU_SEQUENCE_HEADER with obu_has_size_field
    av1e_header(w,p+6);
    av1e_put(w,0,5);   // Main, video, ordinary sequence header
    av1e_put(w,0,19);  // no timing, delay or operating point restrictions
    av1e_put(w,31,5);av1e_put(w,0,1);
    let x=load64(e+8)-1;let y=load64(e+16)-1;
    let xb=word_high_bit(x)+1;let yb=word_high_bit(y)+1;
    av1e_put(w,xb-1,4);av1e_put(w,yb-1,4);
    av1e_put(w,x,xb);av1e_put(w,y,yb);
    av1e_put(w,0,4);   // no frame IDs, 64x64 SB, no intra filters
    av1e_put(w,0,5);   // compound, warp, dual filter and order hints off
    av1e_put(w,0,2);   // screen content tools off
    av1e_put(w,0,3);   // no superres, CDEF or restoration
    av1e_put(w,1,3);   // 8-bit, color, explicit color description
    av1e_put(w,0x010101,24); // BT.709 primaries, transfer and matrix
    av1e_put(w,0,5);   // limited range, CSP_UNKNOWN, shared UV Q, no grain
    av1e_put(w,1,1);   // sequence trailing bits
    let size=av1e_header_size(w);
    store8(p+5,size);store64(e+104,size+6);
    return 1;
}
fn av1e_tile_log(start,target) {
    let n=0;while (start<<n)<target {n=n+1;}
    return n;
}
// Start with the minimum uniform tiling allowed by AV1. The maximum
// tile width is 4096 and the maximum area is 2304 superblocks.
fn av1e_tiles(e,w) {
    let cols=(load64(e+8)+63)>>6;let rows=(load64(e+16)+63)>>6;
    let x=av1e_tile_log(64,cols);
    let y=av1e_tile_log(2304<<x,cols*rows);
    let width=(cols+(1<<x)-1)>>x;
    av1e_put(w,1,1);
    if x<av1e_tile_log(1,vid_min(cols,64)) {av1e_put(w,0,1);}
    // Ceiling division of odd row or column counts can leave the first
    // tile larger than the mean. Split again when that crosses the limit.
    while width*((rows+(1<<y)-1)>>y)>2304 {
        av1e_put(w,1,1);y=y+1;
    }
    if y<av1e_tile_log(1,vid_min(rows,64)) {av1e_put(w,0,1);}
    if x+y {av1e_put(w,0,x+y);av1e_put(w,3,2);} // four-byte tile sizes
    store64(e+176,width<<6);
    store64(e+184,((rows+(1<<y)-1)>>y)<<6);
    return x+y;
}
// TRANSLATION parameters use quarter pixels and a zero predictor
// (PRIMARY_REF_NONE). Recenter the signed value, then write subexp(513).
// The pan search is bounded to 12 pixels, so the recentered value is
// at most 96, below the final non-power-of-two bucket starting at 256.
fn av1e_translation(w,pixels) {
    let v=pixels*8;if v<0 {v=-v-1;}
    let k=3;let i=0;
    while v>=(1<<k) {
        av1e_put(w,1,1);v=v-(1<<k);
        if i {k=k+1;}i=i+1;
    }
    return av1e_put(w,v,k+1);
}
fn av1e_frame_header(e,p) {
    let w=e+384;let key=load64(e+64);let q=load64(e+80);
    av1e_header(w,p);
    av1e_put(w,0,1);av1e_put(w,!key,2);av1e_put(w,1,1); // new shown picture
    if !key {av1e_put(w,0,1);} // error_resilient_mode
    av1e_put(w,0,2); // adapt CDFs within tiles, fixed dimensions
    if !key {
        av1e_put(w,7,3);  // PRIMARY_REF_NONE
        av1e_put(w,1,8);  // replace slot zero
        av1e_put(w,0,21); // all seven references name slot zero
    }
    av1e_put(w,0,1); // render size equals frame size
    if !key {av1e_put(w,6,5);} // quarter precision, BILINEAR, simple motion
    av1e_put(w,1,1); // no end-of-frame CDF update
    let multiple=av1e_tiles(e,w);
    av1e_put(w,q,8);av1e_put(w,0,5); // no deltas, matrix or segmentation
    if q {
        av1e_put(w,0,1);  // no per-block quantizer changes
        av1e_put(w,0,16); // deblocking disabled
        av1e_put(w,0,1);  // TX_MODE_LARGEST
    }
    if !key {av1e_put(w,0,1);} // single reference
    av1e_put(w,1,1); // reduced transform set
    if !key {
        let mv=load64(e+984);
        if mv {
            av1e_put(w,5,3); // LAST: global, not rotzoom, translation
            // Section 7.10.2.1 maps TRANSLATION parameters 0 and 1
            // directly to the MV components in row, column order.
            av1e_translation(w,av1e_dy(mv));av1e_translation(w,av1e_dx(mv));
            av1e_put(w,0,6);
        }else {av1e_put(w,0,7);}
    }
    let size=av1e_header_size(w);
    if multiple {store8(p+size,0);size=size+1;} // one complete tile group
    return size;
}
// Prepend a minimal leb128 length, avoiding a copy of the coded tiles.
fn av1e_packet(e,end) {
    let p=load64(e+160);let size=end-p;
    let n=word_high_bit(size)/7+1;p=p-n;
    let i=0;
    while i<n {
        let byte=size&127;size=size>>7;
        if size {byte=byte|128;}
        store8(p+i,byte);i=i+1;
    }
    p=p-1;store8(p,50); // OBU_FRAME with an explicit size
    if load64(e+64) {
        let k=load64(e+104)-4;
        p=p-k;bytes_copy(p,e+260,k);
    }
    store64(e+112,p);store64(e+56,end-p);
    return p;
}
