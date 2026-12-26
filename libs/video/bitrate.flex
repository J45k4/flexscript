// Single-pass video average bitrate control, independent of entropy coding.
// The feedback clock is exact even at fractional frame rates. Frame sizes
// include the four-byte NAL lengths and exclude container and audio bytes.
// This is an encoder target. It does not impose a hard maximum frame size.
import "common.flex";

// A step at QP+6 doubles the quantizer. Q7 table for 2^(QP/6).
fn vr_step(qp) {return ((0xe4cbb5a18f80>>(8*(qp%6)))&255)<<(qp/6);}
fn vr_limit(n,lo,hi) {if n<lo {return lo;}return vid_min(n,hi);}
// 0 frame rate, 8 frame duration, 16 target bps, 24 current QP,
// 32 fractional bits, 40 debt bits, 48 inter complexity, 56 intra
// complexity, 64 key interval, 72 total bits, 80 packets.
fn video_rate_target(r,bps) {
    if r<=0 || bps<1000 || bps>1000000000 {return 0;}
    let per=bps*load64(r+8)/load64(r);
    if per<1 || per>536870912 {return 0;}
    // A changed target starts a fresh budget but keeps the image model.
    if bps!=load64(r+16) {store64(r+16,bps);store64(r+32,0);store64(r+40,0);}
    return 1;
}
fn video_rate_open(rate,scale,keyint,qp,bps) {
    if rate<1 || rate>2147483647 || scale<1 || scale>4294967295 ||
       keyint<1 || keyint>1000000 || qp<0 || qp>51 {return 0;}
    let r=alloc(88);if r<=0 {return 0;}
    store64(r,rate);store64(r+8,scale);store64(r+24,qp);store64(r+64,keyint);
    if !video_rate_target(r,bps) {syscall(11,r,88,0,0,0,0);return 0;}
    return r;
}
fn video_rate_close(r) {if r>0 {syscall(11,r,88,0,0,0,0);}return 0;}
fn video_rate_qp(r) {if r<=0 {return -1;}return load64(r+24);}
fn video_rate_bits(r) {if r<=0 {return 0;}return load64(r+72);}
fn video_rate_note(r,bytes,key,qp) {
    if r<=0 || bytes<1 || bytes>67108864 || qp<0 || qp>51 || (key!=0 && key!=1) {return 0;}
    let bps=load64(r+16);let rate=load64(r);
    let next=bps*load64(r+8)+load64(r+32);let budget=next/rate;
    store64(r+32,next%rate);
    let bits=8*bytes;let debt=load64(r+40)+bits-budget;
    // Keep at most one second of debt and half a second of credit, so a
    // static shot cannot spend minutes of unused bits on the following cut.
    debt=vr_limit(debt,-bps/2,bps);store64(r+40,debt);
    store64(r+72,load64(r+72)+bits);store64(r+80,load64(r+80)+1);
    let slot=r+48+8*key;let cost=bits*vr_step(qp);let old=load64(slot);
    if old {cost=(3*old+cost+2)/4;}
    store64(slot,cost);
    // Amortize large IDRs over the rest of the closed GOP. Feedback changes
    // the available budget over about a second. Avoid a sudden quality jump.
    let gop=load64(r+64);let avg=load64(r+48);let intra=load64(r+56);
    if !avg {avg=intra/vid_min(gop,4);}
    if !intra {intra=avg;}
    let estimate=avg+(intra-avg)/gop;
    let correction=vr_limit(1024-debt*1536/bps,256,1792);
    let target=vid_min(536870912,(budget*correction+512)/1024);
    if target<1 {target=1;}
    let q=0;
    while q<51 && (vr_step(q)+vr_step(q+1))*target<2*estimate {q=q+1;}
    let current=load64(r+24);
    let rise=4;if debt>bps/4 {rise=7;}
    q=vr_limit(q,current-2,current+rise);
    store64(r+24,q);return 1;
}
