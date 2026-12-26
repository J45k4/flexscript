import "../../scripts/lib/host.flex";
import "../../libs/video/hevc_state.flex";
import "../../libs/video/hevc_cabac.flex";
import "../../libs/video/hevc_filter.flex";

// A single picture, CTU size 16, with the decoder's normal map layout.
fn filter_picture(w,h,depth) {
    let b=h_take(HEVC_STATE_BYTES);bytes_fill(b,0,HEVC_STATE_BYTES);
    let n=w*h;let cols=(w+15)/16;let rows=(h+15)/16;
    store64(b+48,w);store64(b+56,h);store64(b+64,depth);store64(b+72,4);
    store64(b+496,b+1024);store64(b+1024,bytes_fill(h_take(n*4),0,n*4));
    store64(b+504,bytes_fill(h_take(n/2),0,n/2));
    store64(b+512,h_take(256*cols*rows));store64(b+520,h_take(2*n));
    store64(b+528,n);store64(b+536,cols);store64(b+544,rows);
    return b;
}
fn filter_value(b,c,x,y) {return hevc_get16(hevc_dst(b,c,x,y));}

// Synthetic CABAC substreams contain only SAO syntax and termination.
fn filter_sao_test() {
    let b=filter_picture(24,24,8);
    store64(b+688,1);store64(b+696,1);
    // Y bands 30,31,0,1 with offsets +1,-2,+7,-4. Horizontal edge
    // offsets are +3,0,-2,-7 on Cb and +5,+4,0,-3 on Cr.
    let s=h_unhex("3f3fb86262e498267df0");
    h_assert(hevc_cabac_init(b,2,26) && hevc_cabac_start(b,s,10),"SAO start");
    h_assert(hevc_sao_read(b,0,0) && hevc_sao_read(b,16,0),"SAO merge left");
    h_assert(hevc_sao_read(b,0,16) && hevc_sao_read(b,16,16),"SAO merge up");
    h_assert(hevc_terminate(b) && hevc_cabac_end(b),"SAO bin count");
    // The top-left 8x8 CU bypasses both filters, including its 4x4
    // chroma blocks. Its samples still classify neighbouring edges.
    store8(hevc_meta(b,0,0)+2,64);store8(hevc_meta(b,4,0)+2,64);
    store8(hevc_meta(b,0,4)+2,64);store8(hevc_meta(b,4,4)+2,64);
    hevc_put16(hevc_dst(b,1,3,0),20);hevc_put16(hevc_dst(b,1,4,0),10);
    hevc_put16(hevc_dst(b,1,5,0),18);
    hevc_put16(hevc_dst(b,0,16,0),240);
    hevc_put16(hevc_dst(b,0,0,16),255);
    hevc_put16(hevc_dst(b,0,23,23),9);
    let c=1;
    while c<=2 {
        let p=hevc_dst(b,c,6,9);
        hevc_put16(p,20);hevc_put16(p+2,10);hevc_put16(p+4,12);
        hevc_put16(p+6,13);hevc_put16(p+8,10);hevc_put16(p+10,1);
        c=c+1;
    }
    h_assert(hevc_filter(b),"SAO frame");
    h_assert(!filter_value(b,0,7,7) && filter_value(b,0,8,0)==7,"SAO bypass");
    h_assert(filter_value(b,1,3,0)==20 && filter_value(b,1,4,0)==13,"chroma SAO bypass");
    h_assert(filter_value(b,0,16,0)==241 && filter_value(b,0,0,16)==253 &&
             filter_value(b,0,23,23)==5,"wrapped bands in partial CTUs");
    h_assert(filter_value(b,1,7,9)==13 && filter_value(b,2,7,9)==15,"chroma valleys");
    h_assert(filter_value(b,1,8,9)==12 && filter_value(b,2,8,9)==12,"original CTU neighbour");
    h_assert(filter_value(b,1,9,9)==6 && filter_value(b,2,9,9)==10,"chroma peaks");
    h_assert(filter_value(b,1,11,9)==1 && filter_value(b,2,11,9)==1,"picture border");

    // Main 10, diagonal direction 3, magnitudes 31,0,1,31. The maximum
    // magnitude has no terminating zero in its truncated unary code.
    b=filter_picture(16,16,10);store64(b+688,1);
    s=h_unhex("afffffff91fffffffff8");
    h_assert(hevc_cabac_init(b,2,26) && hevc_cabac_start(b,s,10),"Main 10 start");
    h_assert(hevc_sao_read(b,0,0) && hevc_terminate(b) && hevc_cabac_end(b),"Main 10 syntax");
    hevc_put16(hevc_dst(b,0,2,4),1023);hevc_put16(hevc_dst(b,0,4,2),1023);
    h_assert(hevc_filter(b) && filter_value(b,0,3,3)==31 &&
             filter_value(b,0,4,2)==992,"Main 10 diagonal");
    h_assert(hevc_cabac_init(b,2,26) && hevc_cabac_start(b,s,9),"short SAO start");
    h_assert(!hevc_sao_read(b,0,0) && hevc_error(b) && !hevc_filter(b),"short SAO rejected");
    return 0;
}

fn filter_intra_test() {
    let b=filter_picture(24,16,8);
    store64(b+704,1);store64(b+352,8);store64(b+360,-12);
    let y=0;
    while y<16 {
        let x=0;
        while x<24 {
            hevc_put16(hevc_dst(b,0,x,y),100+8*(x>=16));
            if !(x&1) && !(y&1) {
                let v=100+40*(x>=16);
                hevc_put16(hevc_dst(b,1,x/2,y/2),v);
                hevc_put16(hevc_dst(b,2,x/2,y/2),v);
            }
            x=x+1;
        }
        let p=hevc_meta(b,15,y);let q=hevc_meta(b,16,y);
        store8(p+2,16+64*(y>=8));store8(q+2,5);
        store8(p+3,47);store8(q+3,48);
        y=y+1;
    }
    h_assert(hevc_filter(b),"intra deblocking");
    h_assert(filter_value(b,0,13,0)==101 && filter_value(b,0,14,0)==102 &&
             filter_value(b,0,15,0)==103,"strong P samples");
    h_assert(filter_value(b,0,15,8)==100 && filter_value(b,0,16,8)==105 &&
             filter_value(b,0,17,8)==106 && filter_value(b,0,18,8)==107,"one-sided strong filter");
    h_assert(filter_value(b,1,7,1)==106 && filter_value(b,2,7,1)==101,"chroma QP offsets");
    h_assert(filter_value(b,1,7,7)==100 && filter_value(b,1,8,7)==134,"chroma bypass");
    return 0;
}

fn filter_inter_test() {
    let b=filter_picture(16,16,10);store64(b+704,1);
    let x=0;
    while x<16 {
        let y=0;
        while y<16 {hevc_put16(hevc_dst(b,0,x,y),400+64*(y>=8));y=y+1;}
        let p=hevc_meta(b,x,7);let q=hevc_meta(b,x,8);
        store8(p+3,48);store8(q+3,48);
        store8(q+2,2);
        if x>=8 {store8(q+2,32+2+8*(x<12));}
        // Reverse both reference lists. A displacement from -2 to +1
        // is below threshold, but -2 to +2 requires weak filtering.
        p=hevc_mv(b,x,7);q=hevc_mv(b,x,8);
        bytes_store32(p,-3);bytes_store32(p+8,5);
        bytes_store32(q,5);bytes_store32(q+8,-3);
        hevc_put16(p+4,-2);hevc_put16(q+12,1+(x>=4 && x<8));
        x=x+1;
    }
    h_assert(hevc_filter(b),"inter deblocking");
    h_assert(filter_value(b,0,0,7)==400 && filter_value(b,0,0,8)==464,"swapped lists");
    h_assert(filter_value(b,0,4,6)==408 && filter_value(b,0,4,7)==416 &&
             filter_value(b,0,4,8)==448 && filter_value(b,0,4,9)==456,"Main 10 weak filter");
    h_assert(filter_value(b,0,8,7)==416 && filter_value(b,0,12,7)==400,"residual on TU edge only");
    return 0;
}
fn main() {
    filter_sao_test();filter_intra_test();filter_inter_test();return 0;
}
