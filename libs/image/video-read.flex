// Copy one display-order frame from an open native video reader. Keeping
// owned pixels lets callers advance or close the reader before analysis.
import "core.flex";
import "../video/read.flex";

fn image_video_read(c,r) {
    if c<=0 {return 0;}
    if r<=0 {return im_fail(c,"Missing video reader");}
    let p=video_read_frame(r);
    if !p {return im_fail(c,"Cannot read the next movie frame");}
    let w=video_width(r);let h=video_height(r);
    return image_from_rgba(c,w,h,video_codec(r)==VIDEO_QTRLE,p,4*w,4*w*h);
}
