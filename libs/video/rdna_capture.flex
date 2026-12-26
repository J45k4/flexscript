// Optional capture from a GPU-readable RGBA8 surface. Own only the
// conversion module and mapped YUV buffer. The HSA session and texture
// belong to the caller. Finish every dispatch before the next submission.
import "rdna/module.flex";
import "../../lib/bytes.flex";

fn video_rdna_capture_close(c) {
    if c>0 {
        hsa_free(load64(c+8));hsa_unload_module(load64(c));
        syscall(11,c,80,0,0,0,0);
    }
    return 0;
}
fn video_rdna_capture_open(dir,w,h) {
    if !dir || !hsa_is_open || hsa_pending_sync || bytes_common_prefix(hsa_device_name(),"gfx1201",8)!=8 ||
       w<2 || h<2 || w>16384 || h>16384 || w*h>16777216 || ((w|h)&1) {return 0;}
    let c=alloc(80);if c<=0 {return 0;}
    let module=vid_gpu_module(dir,"capture.hsaco");
    if !module {return video_rdna_capture_close(c);}
    store64(c,module);store64(c+8,hsa_alloc_host(w*h*3/2));
    if !load64(c+8) {return video_rdna_capture_close(c);}
    store64(c+16,w);store64(c+24,w*h);store64(c+32,h);
    return c;
}
// The result is a CPU-readable Y, Cb, Cr buffer until the next call or
// close. Pass it directly to video_h264_yuv or video_mp4_yuv.
fn video_rdna_capture_yuv(c,texture,bytes) {
    if c<=0 || texture<=0 || (texture&3) || !hsa_is_open || hsa_pending_sync ||
       bytes<4*load64(c+24) {return 0;}
    let gx=(load64(c+16)+127)/128;let gy=load64(c+32)/2;let out=load64(c+8);
    if hsa_dispatch_3d(load64(c),gx,gy,1,64,1,1,0,texture,out,gx*gy*64,c+16,1) {return 0;}
    return out;
}
