// From repository root, build this host test with the compiler under test,
// then run it with --compiler build/flexscript-rt. Requires gfx1201 HSA.
import "lib/build.flex";
import "../lib/gpu.flex";
import "../lib/hsa.flex";

fn rt_leaf(p,z,reverse) {
    // Triangle x>0, y>0, x+y<16 in a constant-z plane.
    let b=12;let c=28;
    if reverse {b=16;c=24;}
    gpu_store_u32(p+b,gpu_f32_from_i64(16));
    gpu_store_u32(p+c,gpu_f32_from_i64(16));
    let i=0;
    while i<3 {gpu_store_u32(p+i*12+8,gpu_f32_from_i64(z));i=i+1;}
    gpu_store_u32(p+60,9);
    return 0;
}
fn rt_ray(p,i) {
    let z=3+2*(i&1);
    let ox=2;let oy=3;let oz=0;let dx=0;let dy=0;let dz=1;let limit=32;
    let mode=(i/2)%9;
    if mode==1 {ox=18;}
    if mode==2 {limit=2;}
    if mode==3 {oz=10;dz=-1;}
    if mode==4 {dz=-1;}
    if mode==5 {dx=1;dy=2;dz=3;}
    if mode==6 {dy=-2;}
    if mode==7 {dz=0;dx=1;}
    if mode==8 {dx=-1;ox=11;dy=1;dz=2;}
    gpu_store_u32(p,gpu_f32_from_i64(limit));
    gpu_store_u32(p+4,gpu_f32_from_i64(ox));
    gpu_store_u32(p+8,gpu_f32_from_i64(oy));
    gpu_store_u32(p+12,gpu_f32_from_i64(oz));
    gpu_store_u32(p+16,gpu_f32_from_i64(dx));
    gpu_store_u32(p+20,gpu_f32_from_i64(dy));
    gpu_store_u32(p+24,gpu_f32_from_i64(dz));
    // Exact CPU plane intersection and inside test, avoiding edge cases.
    let n=z-oz;
    if dz<0 {n=-n;dz=-dz;}
    if dz==0 || n<=0 || n>=limit*dz {return 0;}
    let x=ox*dz+dx*n;let y=oy*dz+dy*n;
    if x<=0 || y<=0 || x+y>=16*dz {return 0;}
    return gpu_f32_div(gpu_f32_from_i64(n),gpu_f32_from_i64(dz));
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let compiler=b_option(argc,argv,"--compiler","build/flexscript-rt");
    let image="build/rt-test.hsaco";
    h_ok(h_args(compiler,"--target","rdna-gfx1201","scripts/test-rdna-ray-kernel.flex","-o",image));
    let count=67;let bytes=128+96*32;
    let input=h_zero(h_take(bytes),bytes);let output=h_take(96*8);
    let expected=h_take(count*8);
    rt_leaf(input,3,0);rt_leaf(input+64,5,1);
    let i=0;
    while i<count {store64(expected+i*8,rt_ray(input+128+i*32,i));i=i+1;}
    i=0;while i<96 {store64(output+i*8,-1);i=i+1;}
    h_assert(hsa_open(),"HSA unavailable");
    h_assert(h_equal(hsa_device_name(),"gfx1201"),"requires gfx1201");
    let module=hsa_load_hsaco_file(image);h_assert(module,"HSA load failed");
    let a=hsa_alloc_gpu(bytes);let b=hsa_alloc_gpu(96*8);
    h_assert(a>0 && a+bytes<=0x1000000000000 && !(a&63) && b>0,"invalid GPU allocation");
    h_assert(!hsa_upload(a,input,bytes) && !hsa_upload(b,output,96*8),"HSA upload failed");
    h_assert(!hsa_dispatch_3d(module,3,1,1,32,1,1,0,a,b,count,0,1),"HSA launch failed");
    h_assert(!hsa_download(output,b,96*8),"HSA download failed");
    hsa_free(b);hsa_free(a);hsa_unload_module(module);hsa_close();
    i=0;let hits=0;
    while i<count {
        let t=load64(output+i*8);let ref=load64(expected+i*8);
        h_assert(t>=0 && t<=0xffffffff,"expected zero-extended F32");
        if t>=gpu_load_u32(input+128+i*32) {t=0;}
        if ref {hits=hits+1;}
        if (!ref && t) || t<ref-2 || t>ref+2 {
            h_print(2,h_cat3("ray ",h_int(i)," differs from CPU\n"));
            h_print(2,h_cat3(h_int(t)," vs ",h_int(ref)));return 1;
        }
        i=i+1;
    }
    while i<96 {h_assert(load64(output+i*8)==-1,"inactive lane wrote output");i=i+1;}
    h_print(1,h_cat3("gfx1201 BVH64 passed 67 rays, ",h_int(hits)," hits and 29 guard lanes\n"));
    return 0;
}
