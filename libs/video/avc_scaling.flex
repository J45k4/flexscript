// H.264 7.3.2 and 7.4.2. A 4:2:0 sequence has six 4x4 scaling lists
// (Y, Cb, Cr for intra, then inter) and two 8x8 luma lists. Store them in
// raster order to share the same inverse scaling code in both entropy modes.
import "avc_residual.flex";
import "avc_8x8.flex";
import "common.flex";

fn avc_default_list(p,id) {
    // Default matrices, distinct from the flat list used when neither
    // parameter set signals scaling matrices.
    let values="06 13 20 28 13 20 28 32 20 28 32 37 28 32 37 42";
    let n=16;
    if id>=3 {values="10 14 20 24 14 20 24 27 20 24 27 30 24 27 30 34";}
    if id==6 {
        n=64;
        values="06 10 13 16 18 23 25 27 10 11 16 18 23 25 27 29 13 16 18 23 25 27 29 31 16 18 23 25 27 29 31 33 18 23 25 27 29 31 33 36 23 25 27 29 31 33 36 38 25 27 29 31 33 36 38 40 27 29 31 33 36 38 40 42";
    }
    if id==7 {
        n=64;
        values="09 13 15 17 19 21 22 24 13 13 17 19 21 22 24 25 15 17 19 21 22 24 25 27 17 19 21 22 24 25 27 28 19 21 22 24 25 27 28 30 21 22 24 25 27 28 30 32 22 24 25 27 28 30 32 33 24 25 27 28 30 32 33 35";
    }
    let i=0;
    while i<n {store8(p+i,av8_pair(values+i*3));i=i+1;}
    return 1;
}
fn avc_scaling_list(b,p,id,n) {
    let last=8;let next=8;let j=0;
    while j<n {
        if next {
            let delta=avc_se(b);
            if avc_error(b) || delta< -128 || delta>127 {return 0;}
            next=(last+delta)&255;
            if !j && !next {return avc_default_list(p,id);}
        }
        if next {last=next;}
        let pos=0;
        if n==64 {pos=avc_scan8(j);}
        else {pos=avc_scan(0,16,j)>>3;}
        store8(p+pos,last);j=j+1;
    }
    return 1;
}
fn avc_scaling_lists(b,pps) {
    let count=8;if pps && !load64(b+3944) {count=6;}
    let p=b+15872;let i=0;let n=16;
    while i<count {
        if i==6 {n=64;}
        if avc_bit(b) {
            if !avc_scaling_list(b,p,i,n) {return 0;}
        }else if i==1 || i==2 || i==4 || i==5 {
            bytes_copy(p,p-16,16);
        }else if !pps || !load64(b+4072) {
            avc_default_list(p,i);
        }
        p=p+n;i=i+1;
    }
    return !avc_error(b);
}
