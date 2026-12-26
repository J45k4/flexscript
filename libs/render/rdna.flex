// One shared scene for real-time viewports, games and film. The caller owns
// HSA, the world and any referenced assets, lights and simulation buffers.
// A renderer owns its device modules and scratch buffers. Switching modes
// keeps both sets of buffers warm. No window is needed for either mode.
import "path/assets.flex";
import "path/environment.flex";
import "path/look.flex";
import "learned/learned.flex";
import "raster/raster.flex";
import "../cinema/cinema.flex";

global RDNA_PREVIEW=0;
global RDNA_FILM=1;
global RDNA_LEARNED=-1;
global RDNA_VARIANCE=-2;

fn rdna_destroy(d) {
    if !d {return 0;}
    raster_destroy(load64(d+8));
    if load64(d+16) {path_destroy(load64(d+16));}
    learned_destroy(load64(d+24));
    return syscall(11,d,load64(d),0,0,0,0);
}
fn rdna_mode(d) {if !d {return -1;}return load64(d+32);}
fn rdna_select(d,mode) {
    if !d || load64(d+88)>=0 || (mode!=RDNA_PREVIEW && mode!=RDNA_FILM) {return 0;}
    if mode==RDNA_PREVIEW && !load64(d+8) {
        let r=raster_create(d+144);if !r {return 0;}store64(d+8,r);
    }
    if mode==RDNA_FILM && !load64(d+16) {
        let r=path_create(d+144);if !r {return 0;}store64(d+16,r);
    }
    if mode!=rdna_mode(d) {store64(d+120,0);}
    store64(d+32,mode);return 1;
}
fn rdna_create(dir,mode) {
    if !dir || !hsa_is_open || !h_equal(hsa_device_name(),"gfx1201") {return 0;}
    let n=h_len(dir);if !n || n>4048 {return 0;}
    let d=alloc(145+n);if d<=0 {return 0;}
    store64(d,145+n);bytes_copy(d+144,dir,n+1);
    store64(d+40,1);store64(d+64,4096);store64(d+88,-1);
    if !rdna_select(d,mode) {rdna_destroy(d);return 0;}
    return d;
}
// Negative settings select the learned or sample-variance spatial pass.
// All other settings are 0..5 cross-bilateral passes on the indirect light.
fn rdna_quality(d,samples,bounces,denoise,exposure) {
    if !d || load64(d+88)>=0 || samples<1 || samples>4096 || bounces<0 || bounces>32 ||
       denoise<RDNA_VARIANCE || denoise>5 || exposure<0 || exposure>1048576 {return 0;}
    if denoise==RDNA_LEARNED && !load64(d+24) {
        let filter=learned_create(d+144);if !filter {return 0;}store64(d+24,filter);
    }
    sc_v(d+40,samples,bounces,denoise);store64(d+64,exposure);return 1;
}
fn rdna_cancel(d) {
    if !d {return 0;}
    if load64(d+16) {path_deep_stop(load64(d+16));}
    store64(d+88,-1);store64(d+120,0);store64(d+136,0);return 1;
}
// Manual exposure for a moving shutter. Submit exactly the configured
// number of worlds, changing poses and simulation time between samples.
fn rdna_begin(d,width,height,deep) {
    if rdna_mode(d)!=RDNA_FILM || load64(d+88)>=0 || width<1 || width>8192 ||
       height<1 || height>8192 || width*height>16777216 {return 0;}
    rdna_cancel(d);
    store64(load64(d+16)+728,load64(d+56)==RDNA_VARIANCE);
    if deep && !path_deep_start(load64(d+16),width,height,load64(d+40)) {return 0;}
    sc_v(d+88,0,width,height);store64(d+112,deep!=0);return 1;
}
fn rdna_sample(d,world) {
    if !d || load64(d+136) {return 0;}
    return rdna__sample(d,world,0);
}
fn rdna__sample(d,world,preview) {
    let j=load64(d+88);let samples=load64(d+40);
    if j<0 || j>=samples || (!j && !world) {return 0;}
    let path=load64(d+16);
    if world {
        let spectral=load64(world+800);
        if load64(world+96)<=0 || (spectral && (load64(d+112) || samples%16)) ||
           (j && spectral!=load64(d+128)) {return 0;}
        store64(d+128,spectral);
        path_begin_samples(path,world,load64(d+96),load64(d+104),samples);
    }
    let resolve=j+1==samples;if preview && !resolve {resolve=2;}
    path_sample(path,j,load64(d+48),resolve);store64(d+88,j+1);return 1;
}
// RGBA output is little endian, four 8- or 16-bit display channels. IDs
// are optional 64-bit object numbers at the first primary sample. The EXR
// export instead ranks object coverage across the entire exposure.
fn rdna_resolve(d,rgba,ids,bits,look,cut,gain) {
    if !rgba {return 0;}
    return rdna__resolve(d,rgba,ids,bits,look,cut,gain,0);
}
// Return the resolved RGBA8 device address without downloading the image.
// The renderer owns this surface until the next render or destruction.
fn rdna_resolve_surface(d,look,cut,gain) {
    if !rdna__resolve(d,0,0,8,look,cut,gain,0) {return 0;}
    return load64(load64(d+16)+72);
}
// Borrow a scene-linear Rec.709 surface after grading, optics and
// exposure. RGB occupy the low three unsigned Q12 lanes of a 64-bit
// pixel. The next draw or destruction invalidates the device address.
fn rdna_resolve_linear_surface(d,look,cut,gain) {
    if !rdna__resolve(d,0,0,0,look,cut,gain,0) {return 0;}
    return load64(load64(d+16)+72);
}
fn rdna__target(width,height,dst,bytes,pixel) {
    return width>=1 && width<=8192 && height>=1 && height<=8192 &&
           width*height<=16777216 && dst>0 && !(dst&(pixel-1)) && bytes>=width*height*pixel &&
           dst<=9223372036854775807-(width*height*pixel-1);
}
// Resolve directly to caller-owned RGBA8 device memory. Validate the
// destination before consuming the shutter, so a failed check can be retried.
fn rdna_resolve_into(d,look,cut,gain,dst,bytes) {
    if !d || !rdna__target(load64(d+96),load64(d+104),dst,bytes,4) ||
       !rdna__resolve(d,0,0,8,look,cut,gain,dst) {return 0;}
    return dst;
}
// A caller-owned linear target is eight bytes per pixel, including the
// unused fourth lane. The encoder can own this allocation across draws.
fn rdna_resolve_linear_into(d,look,cut,gain,dst,bytes) {
    if !d || !rdna__target(load64(d+96),load64(d+104),dst,bytes,8) ||
       !rdna__resolve(d,0,0,0,look,cut,gain,dst) {return 0;}
    return dst;
}
fn rdna__resolve(d,rgba,ids,bits,look,cut,gain,target) {
    if !d || ((bits || rgba) && bits!=8 && bits!=16) || gain<0 || gain>1048576 ||
       load64(d+88)!=load64(d+40) || load64(d+136) {return 0;}
    store64(d+88,-1);
    return rdna__display(d,rgba,ids,bits,look,cut,gain,target);
}
fn rdna__display(d,rgba,ids,bits,look,cut,gain,target) {
    let path=load64(d+16);let n=load64(d+96)*load64(d+104);
    let denoise=load64(d+56);
    if denoise==RDNA_LEARNED {
        let src=load64(path+48);let dst=load64(path+56);
        if !learned_apply(load64(d+24),src,dst,load64(path+32),load64(d+96),load64(d+104)) {return 0;}
        store64(path+48,dst);store64(path+56,src);
    }else if denoise==RDNA_VARIANCE {
        if !path_variance(path) {return 0;}
    }else {path_filter(path,denoise);}
    if look && !path_look_apply(look,path,cut) {return 0;}
    if !target {target=load64(path+72);}
    if bits {path_precision(path,bits);}else {store64(path+544,2);}
    path__display(path,load64(d+64)*gain>>12,target);
    if rgba {path_read(path,rgba);}
    if ids && hsa_download(ids,load64(path+32)+3*n*8,n*8) {return 0;}
    store64(d+120,1);return 1;
}
// Render one more sample and display the running mean. Supply a world to
// start or replace a static exposure. Subsequent calls use world=0 and the
// same dimensions. The return value is samples displayed, or zero on error.
// Keep the world's borrowed GPU assets alive until completion/cancellation.
// Manual shutter exposures cannot be consumed as progressive previews.
fn rdna_refine(d,world,width,height,rgba,ids) {
    if rdna_mode(d)!=RDNA_FILM || !rgba {return 0;}
    if world {
        if load64(d+88)>=0 && !load64(d+136) {return 0;}
        rdna_cancel(d);
        if !rdna_begin(d,width,height,0) {return 0;}
        store64(d+136,1);
    }
    return rdna_refine_next(d,world,width,height,rgba,ids);
}
// Continue a progressive shutter with a newly evaluated world. The first
// call always uses rdna_refine. Unlike passing a world to rdna_refine, this
// does not restart the accumulation. A zero world reuses the last upload.
fn rdna_refine_next(d,world,width,height,rgba,ids) {
    if rdna_mode(d)!=RDNA_FILM || !rgba || !load64(d+136) ||
       width!=load64(d+96) || height!=load64(d+104) {return 0;}
    if !rdna__sample(d,world,1) || !rdna__display(d,rgba,ids,8,0,0,4096,0) {
        rdna_cancel(d);return 0;
    }
    let count=load64(d+88);
    if count==load64(d+40) {store64(d+136,0);store64(d+88,-1);}
    return count;
}
// Single call for a static world or game tick. Both modes return RGBA8.
fn rdna_draw(d,world,width,height,rgba,ids) {
    if !d || !world || !rgba {return 0;}
    if rdna_mode(d)==RDNA_PREVIEW {return raster_render(load64(d+8),world,width,height,rgba,ids);}
    if !rdna__static(d,world,width,height) {return 0;}
    return rdna_resolve(d,rgba,ids,8,0,0,4096);
}
// Like rdna_draw, but leave the display pixels in VRAM for another kernel.
// The result is a borrowed, tightly packed RGBA8 surface in both modes.
fn rdna_draw_surface(d,world,width,height) {
    if !d || !world {return 0;}
    if rdna_mode(d)==RDNA_PREVIEW {return raster_surface(load64(d+8),world,width,height,0,1);}
    if !rdna__static(d,world,width,height) {return 0;}
    return rdna_resolve_surface(d,0,0,4096);
}
// Both game and film renderers can provide a linear recording surface
// and, on request, a normal RGBA8 monitor from the same scene evaluation.
fn rdna_draw_linear_surface(d,world,width,height,monitor) {
    return rdna__draw_linear(d,world,width,height,monitor,0);
}
fn rdna_draw_linear_into(d,world,width,height,monitor,dst,bytes) {
    if !rdna__target(width,height,dst,bytes,8) {return 0;}
    return rdna__draw_linear(d,world,width,height,monitor,dst);
}
fn rdna__draw_linear(d,world,width,height,monitor,dst) {
    if !d || !world {return 0;}
    if rdna_mode(d)==RDNA_PREVIEW {
        let c=load64(d+8);let linear=raster__surface(c,world,width,height,0,2,dst);
        if !linear || (monitor && hsa_download(monitor,load64(c+536),width*height*4)) {return 0;}
        return linear;
    }
    if !rdna__static(d,world,width,height) {return 0;}
    let linear=0;
    if dst {linear=rdna_resolve_linear_into(d,0,0,4096,dst,width*height*8);}
    else {linear=rdna_resolve_linear_surface(d,0,0,4096);}
    if !linear || (monitor && !path__monitor(load64(d+16),monitor)) {return 0;}
    return linear;
}
// Borrow a tightly packed RGBA8 GPU allocation for one completed draw.
// The caller retains ownership. No renderer buffer aliases the result.
fn rdna_draw_into(d,world,width,height,dst,bytes) {
    if !d || !world || !rdna__target(width,height,dst,bytes,4) {return 0;}
    if rdna_mode(d)==RDNA_PREVIEW {return raster__surface(load64(d+8),world,width,height,0,1,dst);}
    if !rdna__static(d,world,width,height) {return 0;}
    return rdna_resolve_into(d,0,0,4096,dst,bytes);
}
fn rdna__static(d,world,width,height) {
    if !rdna_begin(d,width,height,0) {return 0;}
    let j=0;
    while j<load64(d+40) {
        if !rdna_sample(d,world) {rdna_cancel(d);return 0;}
        world=0;j=j+1;
    }
    return 1;
}
fn rdna_exr(d,path,space,compression) {
    if !d || !load64(d+120) {return 0;}
    return path_exr_write(load64(d+16),path,space,compression);
}
fn rdna_deep(d,path,space) {
    if !d || !load64(d+120) || !load64(d+112) {return 0;}
    return path_deep_write(load64(d+16),path,space);
}
