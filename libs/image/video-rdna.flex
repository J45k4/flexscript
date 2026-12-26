// The caller owns HSA. Read display-order RGBA8 textures, process each in
// VRAM and submit the result directly to the native compute AVC encoder.
import "video.flex";
import "rdna.flex";
import "../video/rdna.flex";
import "../video/rdna_export.flex";

fn im_movie_filter(c,x,g,up,denoise,sharpen) {
    let dst=g;if up {dst=up;}
    if (denoise && !image_rdna_denoise(g,denoise)) ||
       (up && !image_rdna_super_resolution(g,up)) ||
       (sharpen && !image_rdna_sharpen(dst,sharpen)) {
        return im_fail(c,"Cannot process movie texture");
    }
    if !video_export_surface(x,image_rdna_pixels(dst),image_rdna_bytes(dst)) {
        return im_fail(c,"Cannot encode movie texture");
    }
    return 1;
}
fn im_movie_textures(c,m,reader,g,up,denoise,sharpen) {
    let n=load64(m+32);let i=0;let alpha=video_codec(load64(m))==VIDEO_QTRLE;
    while i<n {
        let tex=video_rdna_next(reader);
        if !tex || !image_rdna_bind(g,tex,video_rdna_bytes(reader),alpha) {
            return im_fail(c,"Cannot read movie texture");
        }
        if !im_movie_filter(c,load64(m+16),g,up,denoise,sharpen) {return 0;}
        if !im_movie_audio(m) {return im_fail(c,"Cannot copy movie audio");}
        i=i+1;
    }
    return 1;
}
// The temporal path produces CPU pictures. Upload each finished sample
// once and use the exact same device passes as the borrowed texture path.
fn im_movie_upload(c,x,frame,ctx,unused1,unused2) {
    let g=load64(ctx);
    if !image_rdna_upload(g,frame) {return im_fail(c,"Cannot upload resampled movie frame");}
    return im_movie_filter(c,x,g,load64(ctx+8),load64(ctx+16),load64(ctx+24));
}
fn im_movie_rdna(c,input,output,dir,denoise,sharpen,scale,direct,factor,smoothing,crop) {
    if !hsa_is_open || hsa_pending_sync || dir<=0 || denoise<0 || denoise>100 ||
       sharpen<0 || sharpen>256 || (scale!=1 && scale!=2) {
        return im_fail(c,"Expected open HSA, kernels, denoise 0..100, sharpen 0..256 and scale 1 or 2");
    }
    let m=im_movie_open(c,input,factor,direct);if !m {return 0;}
    let r=load64(m);let w=video_width(r);let h=video_height(r);
    let reader=0;
    if direct {reader=video_rdna_open(r,dir,VIDEO_RDNA_RGBA8);}
    let g=image_rdna_open(dir,w,h);let up=0;
    if scale==2 {up=image_rdna_open(dir,2*w,2*h);}
    let ok=(!direct || reader) && g && (scale==1 || up);
    if !ok {im_fail(c,"Cannot initialize RDNA movie kernels");}
    if ok {ok=im_movie_start(c,m,output,video_encoder_rdna(),dir,scale);}
    if ok && direct {ok=im_movie_textures(c,m,reader,g,up,denoise,sharpen);}
    else if ok {
        let ctx=alloc(32);
        if ctx<=0 {ok=im_fail(c,"Cannot allocate movie filter state");}
        else {
            store64(ctx,g);store64(ctx+8,up);store64(ctx+16,denoise);store64(ctx+24,sharpen);
            ok=im_movie_resample(c,m,smoothing,crop,native_callback(im_movie_upload),ctx);
            syscall(11,ctx,32,0,0,0,0);
        }
    }
    image_rdna_close(up);image_rdna_close(g);video_rdna_close(reader);
    if !im_movie_close(m,ok) {
        if ok {im_fail(c,"Cannot finalize enhanced movie");}
        return 0;
    }
    return 1;
}
fn image_video_rdna(c,input,output,dir,denoise,sharpen,scale) {
    return im_movie_rdna(c,input,output,dir,denoise,sharpen,scale,1,1,1,0);
}
fn image_video_enhance_rdna(c,input,output,dir,denoise,sharpen,scale,factor,smoothing,crop) {
    return im_movie_rdna(c,input,output,dir,denoise,sharpen,scale,0,factor,smoothing,crop);
}
