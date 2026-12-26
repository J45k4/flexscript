import "../../scripts/lib/host.flex";
import "../../libs/video/hevc_state.flex";
import "../../libs/video/hevc_cabac.flex";
import "../../libs/video/hevc_residual.flex";

// Each string is one CABAC-coded residual plus termination, with fresh
// I-slice contexts at QP 26. Expected checksums use a full matrix inverse
// transform and midpoint prediction. Reuse the decoder across block sizes.
fn res_check(b,c,lg,depth,intra,mode,bypass,hide,s,expected) {
    let pic=load64(b+1024);let mid=1<<(depth-1);let n=1<<lg;
    let i=0;
    while i<12288 {hevc_put16(pic+i,mid);i=i+2;}
    bytes_copy(pic+12288,pic,12288);
    store64(b+24,0);store64(b+64,depth);store64(b+288,hide);
    h_assert(hevc_cabac_init(b,2,26),"residual contexts");
    h_assert(hevc_cabac_start(b,h_unhex(s),h_len(s)/2),"residual start");
    let ok=hevc_residual(b,c,4,8,lg,intra,mode,26+6*(depth-8),bypass);
    if expected<0 {
        h_assert(!ok && hevc_error(b),"reject invalid coefficient syntax");
    }else {
        h_assert(ok && hevc_terminate(b) && hevc_cabac_end(b),"residual bins");
        let sum=0;let y=0;
        while y<n {
            let p=hevc_dst(b,c,4,8+y);let x=0;
            while x<n {
                sum=(sum*65599+hevc_get16(p))&0xffffffff;
                hevc_put16(p,mid);p=p+2;x=x+1;
            }
            y=y+1;
        }
        h_assert(sum==expected,"inverse transform and reconstruction");
    }
    h_assert(bytes_common_prefix(pic,pic+12288,12288)==12288,"residual write bounds");
    return 0;
}
fn main() {
    let b=h_take(HEVC_STATE_BYTES);
    store64(b+48,64);store64(b+56,64);store64(b+528,4096);
    store64(b+496,b+1024);store64(b+1024,h_take(24576));store64(b+336,1);
    // Dense 4x4 levels exercise greater1/greater2 and Rice adaptation.
    // With hiding, parity changes the first level from -2 to +2.
    res_check(b,0,2,8,1,10,0,1,"2693a76aa2eaffe64fdc",0xb03a6539);
    res_check(b,0,2,10,1,26,0,0,"25d4c1e980241148f740",0xd26332f2);
    res_check(b,0,2,8,0,0,0,1,"255afe30532bfb3453b8",0x273d006d);
    res_check(b,1,2,10,1,14,0,1,"86ffa5cad71c24c6bc4b27f0",0x65a74eb5);
    // Transform skip on Cr and Y, then bypass with levels of +/-1023.
    res_check(b,2,2,8,1,22,0,1,"fefe65f903e50bc93faa62",0xcdea2f25);
    res_check(b,0,2,10,1,7,0,0,"ac93a76aa3b17ff327ee",0x67ed24e6);
    res_check(b,0,2,10,1,26,1,1,"4da9835b16a1bd332f3d2d0f26c3",0x1614054d);
    // Vertical and horizontal 8x8 scans, diagonal chroma, sparse larger
    // transforms with a nonzero bottom right coefficient, then DC only.
    res_check(b,0,3,8,1,6,0,1,"21acadbb0ccd17e1b1fc8f54adf86b5df1f0",0xad68faac);
    res_check(b,0,3,10,1,30,0,1,"21acadbc4e1eb0e9e850d8e17d206c0c9e",0x1998a233);
    res_check(b,2,3,8,1,26,0,1,"feffa224e84f760ef7bbb05ffbaed5044aaa57",0xad68faac);
    res_check(b,1,4,10,0,0,0,1,"feffff1bca53f445df48a07ac70fdfffdc5f6b0532bfb3453b80",0x1a19ebbb);
    res_check(b,0,5,8,0,0,0,1,"230c4463e91600f8e70a5bfa2e4c250608d1c05b8e31f0",0x01c1d6f7);
    res_check(b,0,5,10,0,0,0,1,"feffe94530",0x6c0e0000);
    // Out-of-range positive level, overlong prefix and truncated block.
    res_check(b,0,2,8,1,0,0,1,"8661ffd87d8780",-1);
    res_check(b,0,2,8,1,0,0,1,"8661fff61fd878",-1);
    res_check(b,0,2,8,1,10,0,1,"2693a76aa2ea",-1);
    return 0;
}
