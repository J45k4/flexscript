import "qtrle.flex";
import "rpza.flex";

// Tightly packed, top-down RGBA8. Pass zero for prev on a key frame.
// Encoding uses the previous input, decoding uses the previous output.
// All supplied buffer ranges must be valid and the destination disjoint.
fn video_encode(codec,w,h,rgba,prev,out,capacity) {
    let bound=video_bound(codec,w,h);
    if !bound || capacity<bound || rgba<=0 || prev<0 || out<=0 {return 0;}
    if codec==VIDEO_QTRLE {return vid_qtrle_encode(w,h,rgba,prev,out);}
    return vid_rpza_encode(w,h,rgba,prev,out);
}
fn video_decode(codec,w,h,packet,n,prev,rgba) {
    if !video_bound(codec,w,h) || packet<=0 || n<=0 || n>268435456 || prev<0 || rgba<=0 {return 0;}
    if codec==VIDEO_QTRLE {return vid_qtrle_decode(w,h,packet,n,prev,rgba);}
    return vid_rpza_decode(w,h,packet,n,prev,rgba);
}
