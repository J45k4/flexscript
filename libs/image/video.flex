// Native CPU video enhancement. Import separately to keep the picture
// library independent of movie codecs. At most one pair and its optical
// flow are retained across intermediate frames.
import "video-output.flex";
import "video-read.flex";
import "motion.flex";

fn im_movie_frame(c,r,state) {
    let frame=image_video_read(c,r);
    if !state || !frame {return frame;}
    let stable=image_stabilize(c,state,frame);
    image_free(frame);return stable;
}
// Both arguments are scaled media ticks. Reduce large products before
// converting to Q16 so 32-bit durations x 1M output frames cannot wrap.
fn im_movie_fraction(n,d) {
    while d>70368744177664 {d=d>>1;n=n>>1;}
    return (n*65536+d/2)/d;
}
// An optional native Flexscript callback consumes one borrowed picture
// synchronously. A zero callback submits the pixels to the CPU encoder.
// The same timing and audio rules apply to both output paths.
fn im_movie_interval(c,m,a,b,left,right,submit,ctx) {
    let x=load64(m+16);let duration=load64(m+24);let flow=0;
    let at=video_export_frames(x)*duration;let ok=1;
    while ok && at<right {
        let frame=a;let middle=0;
        if b && at>left {
            if !flow {flow=image_flow(c,a,b);}
            if flow {middle=image_interpolate_flow(c,a,b,flow,im_movie_fraction(at-left,right-left));}
            frame=middle;
        }
        if !frame {ok=0;}
        else {
            if submit {ok=ffi_call(submit,c,x,frame,ctx,0,0);}
            else if !video_export_frame(x,image_pixels(frame)) {ok=im_fail(c,"Cannot encode enhanced movie");}
            if ok && !im_movie_audio(m) {ok=im_fail(c,"Cannot copy movie audio");}
        }
        image_free(middle);at=at+duration;
    }
    image_flow_free(flow);return ok;
}
fn im_movie_pairs(c,m,state,submit,ctx) {
    let r=load64(m);let n=load64(m+32);let left=0;
    let a=im_movie_frame(c,r,state);let i=1;
    while a && i<video_frames(r) {
        let b=im_movie_frame(c,r,state);
        let right=(video_frame_pts(r,i)-load64(m+40))*n;
        let ok=b && im_movie_interval(c,m,a,b,left,right,submit,ctx);
        image_free(a);
        if !ok {image_free(b);return 0;}
        a=b;left=right;i=i+1;
    }
    // Hold the final exposure through the end of its frame interval.
    let ok=a && im_movie_interval(c,m,a,0,left,load64(m+24)*n,submit,ctx);
    image_free(a);return ok;
}
fn im_movie_resample(c,m,smoothing,crop,submit,ctx) {
    if smoothing<1 || smoothing>240 || crop<0 || crop>200 {
        return im_fail(c,"Expected smoothing 1..240 and crop 0..200 per thousand per edge");
    }
    let r=load64(m);let state=0;
    if smoothing>1 || crop {
        state=image_stabilizer(c,video_width(r),video_height(r),smoothing);
        if !state || !image_stabilizer_crop(c,state,crop) {
            image_stabilizer_free(state);return 0;
        }
    }
    let ok=im_movie_pairs(c,m,state,submit,ctx);
    image_stabilizer_free(state);return ok;
}
fn image_video_enhance(c,input,output,factor,smoothing,crop) {
    let m=im_movie_open(c,input,factor,0);if !m {return 0;}
    let ok=im_movie_start(c,m,output,video_encoder_cpu(),0,1) && im_movie_resample(c,m,smoothing,crop,0,0);
    if !im_movie_close(m,ok) {
        if ok {im_fail(c,"Cannot finalize enhanced movie");}
        return 0;
    }
    return 1;
}
