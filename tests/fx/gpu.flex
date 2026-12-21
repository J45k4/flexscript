import "../../libs/fx/gpu.flex";
import "../../libs/render/numeric.flex";
import "../../scripts/lib/build.flex";

fn ember_texture(d,format) {
    let p=alloc(8);
    render_gl(d,"glCreateTextures",0x0de1,1,p,0,0,0);
    let id=render_track(d,4,gui__u32(p));
    render_gl(d,"glTextureStorage2D",id,1,format,256,144,0);
    return id;
}
fn ember_energy(d,target,pixels) {
    render_gl(d,"glGetTextureImage",target,0,0x1903,0x1406,256*144*4,pixels);
    h_assert(!(render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff),"FX GL error");
    let i=0;let sum=0;
    while i<256*144 {sum=sum+render_load_f32(pixels+i*4,10000);i=i+1;}
    return sum;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let d=render_open_headless(256,144,1);h_assert(d,gui_error);
    h_assert(!fx_gpu_new(d,0),"Reject empty emitter");
    let g=fx_gpu_new(d,2049);h_assert(g,gui_error);
    let target=ember_texture(d,0x881a);let depth=ember_texture(d,0x81a6);
    let p=alloc(16);let pixels=alloc(256*144*4);
    render_gl(d,"glCreateFramebuffers",1,p,0,0,0,0);
    let fbo=render_track(d,5,gui__u32(p));
    render_gl(d,"glNamedFramebufferTexture",fbo,0x8ce0,target,0,0,0);
    render_gl(d,"glBindFramebuffer",0x8d40,fbo,0,0,0,0);
    gui__put32(p,render_f32(1,1));
    render_gl(d,"glClearTexImage",depth,0,0x1902,0x1406,p,0);
    render_gl(d,"glClearTexImage",target,0,0x1908,0x1406,0,0);
    h_assert(fx_gpu_draw(g,1234,256,144,depth),"Draw particles");
    let full=ember_energy(d,target,pixels);h_assert(full>0,"Visible particles");
    fx_gpu_draw(g,1234,256,144,depth);
    let twice=ember_energy(d,target,pixels);
    h_assert(twice>full*19/10 && twice<full*21/10,"Additive HDR");
    render_gl(d,"glClearTexImage",target,0,0x1908,0x1406,0,0);
    fx_gpu_draw(g,1876,256,144,depth);
    h_assert(ember_energy(d,target,pixels)!=full,"Animated particles");
    render_gl(d,"glClearTexImage",target,0,0x1908,0x1406,0,0);
    fx_gpu_depth(g,12000,10000);
    fx_gpu_draw(g,1234,256,144,depth);
    let soft=ember_energy(d,target,pixels);
    h_assert(soft>0 && soft<full/2,"Soft intersection fade");
    render_gl(d,"glClearTexImage",target,0,0x1908,0x1406,0,0);
    render_gl(d,"glClearTexImage",depth,0,0x1902,0x1406,0,0);
    fx_gpu_draw(g,1234,256,144,depth);
    h_assert(!ember_energy(d,target,pixels),"Opaque occlusion");
    fx_gpu_close(g);fx_gpu_close(g);
    h_assert(!fx_gpu_draw(g,0,256,144,depth),"Closed handle");
    render_close(d);h_print(1,"GPU particle tests passed\n");return 0;
}
