import "../../scripts/lib/host.flex";
import "../../libs/video/hevc_state.flex";
import "../../libs/video/hevc_cabac.flex";

// x265 64x48 neutral grey, CTU 16, min CU 8, max TU 16, no SAO,
// --wpp --ipratio 1 --pbratio 1 --bframes 1 --b-adapt 0. Each string
// is one unescaped row from a single slice, after the aligned header.
fn cabac_row_test(b,s,type,qp,y) {
    h_assert(hevc_cabac_start(b,h_unhex(s),h_len(s)/2),"start row");
    if y {h_assert(hevc_cabac_restore(b),"restore WPP");}
    let x=0;
    while x<4 {
        h_assert(!hevc_bin(b,2),"unsplit CU");
        if type==2 {
            h_assert(hevc_bin(b,17) && !hevc_bypass(b),"first luma MPM");
            h_assert(hevc_bin(b,18)==(qp<=0),"chroma prediction");
            if qp<=0 {h_assert(!hevc_bypass_n(b,2),"explicit chroma mode");}
            h_assert(!hevc_bin(b,42) && !hevc_bin(b,42) && !hevc_bin(b,41),"zero CBF");
        }else {
            h_assert(hevc_bin(b,6+(x>0)+(y>0)) && !hevc_bin(b,21),"skip and merge index");
        }
        if x==1 {h_assert(hevc_cabac_save(b),"save WPP");}
        h_assert(hevc_terminate(b)==(x==3 && y==2),"end of slice segment");
        x=x+1;
    }
    if y<2 {h_assert(hevc_terminate(b),"end of subset");}
    h_assert(hevc_cabac_end(b),"row alignment");
    return 0;
}
fn cabac_slice_test(b,type,qp,first,second,third) {
    h_assert(hevc_cabac_init(b,type,qp),"initialize contexts");
    cabac_row_test(b,first,type,qp,0);
    cabac_row_test(b,second,type,qp,1);
    cabac_row_test(b,third,type,qp,2);
    return 0;
}

// Single 16x16 x265 I frame with a positive DC level in all three
// planes. The luma TU is 16x16 and the two chroma TUs are 8x8.
fn cabac_dc_test(b,qp,s) {
    h_assert(hevc_cabac_init(b,2,qp),"DC contexts");
    h_assert(hevc_cabac_start(b,h_unhex(s),h_len(s)/2),"DC start");
    h_assert(!hevc_bin(b,2) && hevc_bin(b,17) && !hevc_bypass(b) && !hevc_bin(b,18),"intra modes");
    h_assert(hevc_bin(b,42) && hevc_bin(b,42) && hevc_bin(b,41),"coded Cb Cr Y");
    let plane=0;
    while plane<3 {
        let chroma=plane!=0;
        h_assert(!hevc_bin(b,55+9*chroma) && !hevc_bin(b,73+9*chroma),"DC last position");
        h_assert(hevc_bin(b,132+16*chroma) && hevc_bin(b,155+4*chroma),"level greater than two");
        h_assert(!hevc_bypass(b),"positive sign");
        if qp==26 {
            if chroma {h_assert(hevc_bypass_n(b,6)==62 && !hevc_bypass_n(b,2),"chroma DC 9");}
            else {h_assert(hevc_bypass_n(b,7)==126 && hevc_bypass_n(b,3)==4,"luma DC 17");}
        }else if chroma {h_assert(!hevc_bypass(b),"chroma DC 3");}
        else {h_assert(hevc_bypass_n(b,4)==14,"luma DC 6");}
        plane=plane+1;
    }
    h_assert(hevc_terminate(b) && hevc_cabac_end(b),"DC stop");
    return 0;
}

// Synthetic bin sequence encoded by interval subdivision. Visit each
// assigned ID, including both names for the shared ref_idx contexts,
// inserting four bypass bins after every sixteen slots.
fn cabac_mixed_test(b,type,qp,s) {
    h_assert(hevc_cabac_init(b,type,qp),"mixed contexts");
    h_assert(hevc_cabac_start(b,h_unhex(s),h_len(s)/2),"mixed start");
    let i=0;
    while i<161 {
        if i!=11 && i!=19 && i!=32 && i!=34 {
            h_assert(hevc_bin(b,i)==(((19*i+3)>>3)&1),"context decision");
        }
        if (i&15)==15 {h_assert(hevc_bypass_n(b,4)==i/16,"interleaved bypass");}
        i=i+1;
    }
    h_assert(hevc_terminate(b) && hevc_cabac_end(b),"mixed stop");
    return 0;
}

// For n bypass decisions and a final 1, the code interval starts at
// 510*value + 508. Pick its odd member to include the stop bit.
fn cabac_bypass_test(b) {
    let data=h_take(8);let n=0;
    while n<=32 {
        let value=0xe2457ab9&((1<<n)-1);
        let code=(510*value+509)<<((-9-n)&7);
        let len=(9+n+7)>>3;
        let i=0;
        while i<len {store8(data+len-i-1,code>>(8*i));i=i+1;}
        h_assert(hevc_cabac_start(b,data,len),"bypass start");
        h_assert(hevc_bypass_n(b,n)==value,"bypass group");
        h_assert(hevc_terminate(b) && hevc_cabac_end(b),"bypass stop");
        h_assert(hevc_cabac_start(b,data,len),"single bypass start");
        i=n;
        while i {i=i-1;h_assert(hevc_bypass(b)==((value>>i)&1),"single bypass");}
        h_assert(hevc_terminate(b) && hevc_cabac_end(b),"single bypass stop");
        n=n+1;
    }
    return 0;
}
fn cabac_tail_test(b,s,valid) {
    store64(b+24,0);
    let ok=hevc_cabac_start(b,h_unhex(s),h_len(s)/2) && hevc_terminate(b) && hevc_cabac_end(b);
    h_assert(ok==valid && hevc_error(b)!=valid,"trailing bits and zero words");
    return 0;
}
fn main() {
    let b=alloc(HEVC_STATE_BYTES);
    h_assert(b,"decoder allocation");
    // Main QP 26, then Main 10 QP 0. In the latter the chroma mode is
    // explicit and the P/B merge contexts have different initial states.
    cabac_slice_test(b,2,26,"0504c46ca0","06a72769","0a59a710");
    cabac_slice_test(b,1,26,"9eba","11d0","15b0");
    cabac_slice_test(b,0,26,"9eba","11d0","15b0");
    cabac_slice_test(b,2,0,"f06bea4535f8f3d0","e24d1e04cae280","d62fb8238a70");
    cabac_slice_test(b,1,0,"fedb09a0","e85e94","e49ba8");
    cabac_slice_test(b,0,0,"fd452f","efd218","eb01d0");
    // Negative Main 10 SliceQpY uses exactly the QP 0 probabilities.
    cabac_slice_test(b,2,-12,"f06bea4535f8f3d0","e24d1e04cae280","d62fb8238a70");
    cabac_dc_test(b,26,"10db01c7703537db");
    cabac_dc_test(b,22,"ccf9f78a57f0");
    cabac_mixed_test(b,0,33,"a1569ad518e454880806e820bd8f886cd0c7b2d30d5302f0a4c4079d");
    cabac_mixed_test(b,1,26,"a83034c2747e5825b80e6a3e0eaace7dd487607d8881d9f51198fde0");
    cabac_bypass_test(b);
    // The 128th zero termination decision reduces the range from 256
    // to 254, forcing a one-bit renormalization before the final 1.
    h_assert(hevc_cabac_start(b,h_unhex("7ec0"),2),"zero termination start");
    let i=0;
    while i<128 {h_assert(!hevc_terminate(b),"zero termination");i=i+1;}
    h_assert(hevc_terminate(b) && hevc_cabac_end(b),"renormalized termination");
    h_assert(!hevc_cabac_restore(b) && hevc_error(b),"no WPP snapshot from an earlier slice");
    cabac_tail_test(b,"fe80",1);
    cabac_tail_test(b,"fe800000",1);
    cabac_tail_test(b,"fe8000",0);
    cabac_tail_test(b,"fe800001",0);
    cabac_tail_test(b,"fe00",0);
    cabac_tail_test(b,"fe81",0);
    cabac_tail_test(b,"fe",0);
    cabac_tail_test(b,"ff00",0);
    cabac_tail_test(b,"ff80",0);
    store64(b+24,0);
    h_assert(hevc_cabac_start(b,h_unhex("0000"),2),"short substream");
    hevc_bypass_n(b,7);
    h_assert(!hevc_error(b) && !hevc_bypass(b) && hevc_error(b),"exhausted substream");
    h_assert(!hevc_cabac_start(b,h_unhex("fe80"),2) && hevc_error(b),"sticky error");
    store64(b+24,0);
    h_assert(hevc_cabac_start(b,h_unhex("fe80"),2),"missing termination start");
    h_assert(!hevc_cabac_end(b) && hevc_error(b),"missing termination");
    store64(b+24,0);
    h_assert(hevc_cabac_start(b,h_unhex("fe80"),2) && hevc_terminate(b),"termination");
    h_assert(!hevc_bin(b,0) && hevc_error(b),"decision after termination");
    store64(b+24,0);
    h_assert(hevc_cabac_start(b,h_unhex("0000"),2),"context bounds start");
    h_assert(!hevc_bin(b,161) && hevc_error(b),"context bounds");
    store64(b+24,0);
    h_assert(!hevc_bypass_n(b,33) && hevc_error(b),"bypass width");
    return 0;
}
