// Optional capture from GPU-readable RGBA8 or scene-linear surfaces.
// Own the conversion module and staging buffers. The HSA session and texture
// belong to the caller. Finish every dispatch before the next submission.
import "rdna/module.flex";
import "hdr10.flex";
import "../../lib/bytes.flex";

fn video_rdna_capture_close(c) {
    if c>0 {
        hsa_free(load64(c+48));
        hsa_free(load64(c+40));
        hsa_free(load64(c+8));hsa_unload_module(load64(c));
        syscall(11,c,80,0,0,0,0);
    }
    return 0;
}
fn video_rdna_capture_open(dir,w,h) {
    return vid_rdna_capture(dir,w,h,0);
}
fn video_rdna_hdr10_open(dir,w,h) {
    return vid_rdna_capture(dir,w,h,1);
}
fn vid_rdna_capture(dir,w,h,hdr) {
    if !dir || !hsa_is_open || hsa_pending_sync || bytes_common_prefix(hsa_device_name(),"gfx1201",8)!=8 ||
       w<2 || h<2 || w>16384 || h>16384 || w*h>16777216 || ((w|h)&1) {return 0;}
    let c=alloc(80);if c<=0 {return 0;}
    let name="capture.hsaco";if hdr {name="hdr10.hsaco";}
    let module=vid_gpu_module(dir,name);
    if !module {return video_rdna_capture_close(c);}
    store64(c,module);store64(c+8,hsa_alloc_host((w*h*3/2)<<hdr));
    if !load64(c+8) {return video_rdna_capture_close(c);}
    store64(c+16,w);store64(c+24,w*h);store64(c+32,h);
    if hdr {
        let bytes=VH_FORWARD_BYTES+2048;let table=alloc(bytes);if table<=0 {return video_rdna_capture_close(c);}
        vh_forward_table(table);let i=0;
        while i<256 {store64(table+VH_FORWARD_BYTES+8*i,comp_srgb8_linear(i));i=i+1;}
        let gpu=hsa_alloc_gpu(bytes);store64(c+40,gpu);
        store64(c+64,gpu+VH_FORWARD_BYTES);
        let ok=gpu && !hsa_upload(gpu,table,bytes);
        syscall(11,table,bytes,0,0,0,0);
        if !ok {return video_rdna_capture_close(c);}
    }
    return c;
}
// The result is a CPU-readable Y, Cb, Cr buffer until the next call or
// close. Pass it directly to video_h264_yuv or video_mp4_yuv.
fn video_rdna_capture_yuv(c,texture,bytes) {
    if c<=0 || load64(c+40) {return 0;}
    return vid_rdna_convert(c,texture,bytes,4);
}
fn video_rdna_hdr10_yuv(c,texture,bytes) {
    if c<=0 || !load64(c+40) || load64(c+56) {return 0;}
    return vid_rdna_convert(c,texture,bytes,8);
}
// Apply only the changed HUD pixels in place on an owned, writable Q12
// surface before handing the allocation directly to an encoder.
fn video_rdna_hdr10_composite(c,texture,bytes) {
    if c<=0 || !load64(c+40) || !load64(c+48) || load64(c+56) {return 0;}
    store64(c+56,2);
    let ok=vid_rdna_convert(c,texture,bytes,8);
    store64(c+56,0);return ok;
}
// Supply the RGBA8 monitor immediately before and after compositing a
// HUD. Both pictures are copied. The pair applies until replaced/cleared.
fn video_rdna_hdr10_overlay(c,rgba,after) {
    if c<=0 || !load64(c+40) || rgba<0 || !hsa_is_open || hsa_pending_sync {return 0;}
    if !rgba {hsa_free(load64(c+48));store64(c+48,0);store64(c+56,0);return 1;}
    let n=load64(c+24)*4;
    if !load64(c+48) {
        if after {return 0;}
        let buf=hsa_alloc_host(2*n);if !buf {return 0;}store64(c+48,buf);
    }
    let dst=load64(c+48);if after {if !load64(c+56) {return 0;}dst=dst+n;}
    store64(c+56,!after);
    bytes_copy(dst,rgba,n);return 1;
}
fn vid_rdna_convert(c,texture,bytes,pixel) {
    if texture<=0 || (texture&(pixel-1)) || !hsa_is_open || hsa_pending_sync ||
       bytes<pixel*load64(c+24) {return 0;}
    let gx=(load64(c+16)+127)/128;let gy=load64(c+32)/2;let out=load64(c+8);
    if load64(c+56)==2 {out=texture;}
    if hsa_dispatch_3d(load64(c),gx,gy,1,64,1,1,0,texture,out,gx*gy*64,c+16,1) {return 0;}
    return out;
}
