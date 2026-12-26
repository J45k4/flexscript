// Exercise every neighbour context and all three residual shapes before
// testing complete pictures. Compare decoded coefficient positions as well
// as levels to detect unused suffix or zero-run bits.
import "../../scripts/lib/host.flex";
import "../../libs/video/avc_write.flex";

fn check_levels(w,b,data,src,dst) {
    let i=0;let seed=2039;
    while i<24000 {
        let max=16;let nc=i%17;
        if i%3==1 {max=15;}
        if i%3==2 {max=4;nc= -1;}
        bytes_fill(src,0,128);
        let total=0;let k=0;
        while k<max {
            seed=(seed*1664525+1013904223)&4294967295;
            if (seed>>28)<(i/3)%17 {
                let v=1;
                if (seed&7)>2 {v=2+((seed>>8)&((1<<(i%12))-1));}
                if seed&8 {v=0-v;}
                store64(avc_scan(src,max,k),v);total=total+1;
            }
            k=k+1;
        }
        avce_start(w,data,128);
        h_assert(avce_residual(w,nc,max,src,total),"write levels");
        store64(b,data);store64(b+8,0);store64(b+16,load64(w+8));store64(b+24,0);
        h_assert(avce_stop(w)>0,"terminate RBSP");
        h_assert(avc_residual(b,nc,max,dst)==total && !avc_error(b) &&
                 load64(b+8)==load64(b+16) && bytes_common_prefix(src,dst,128)==128,
                 "CAVLC coefficient mismatch");
        i=i+1;
    }
    return 0;
}
fn main() {
    let w=h_zero(h_take(4096),4096);avce_codes(w);
    let b=h_take(32);let data=h_take(136);let src=h_take(128);let dst=h_take(128);
    avce_start(w,data,1);store8(data+1,19);
    h_assert(avce_put(w,235,8) && !avce_stop(w) && load8(data+1)==19,"writer bound");
    avce_start(w,data,128);
    h_assert(!avce_level(w,5000,0),"baseline prefix limit");
    bytes_fill(src,0,128);let i=0;
    while i<8 {store8(src+4*i+3,i);i=i+1;}
    store8(src+127,128);let nal=h_take(193);
    let n=avce_nal(nal,101,src,128);
    h_assert(n>160 && n<=193 && avc_rbsp(b,dst,nal+1,n-1) &&
             bytes_common_prefix(src,dst,128)==128,"emulation prevention");
    check_levels(w,b,data,src,dst);
    h_print(1,"CAVLC and NAL encoding passed\n");return 0;
}
