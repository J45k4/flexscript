import "../../../lib/hsa.flex";
import "../../../scripts/lib/host.flex";
import "samples.flex";
import "verify.flex";

fn rt_ok(status) {
    if status {h_die(hsa_error());}
    return 0;
}
fn rt_alloc(bytes) {
    let p=hsa_alloc_gpu(bytes);
    if !p {h_die(hsa_error());}
    return p;
}
fn rt_upload(host,bytes) {
    let p=rt_alloc(bytes);
    rt_ok(hsa_upload(p,host,bytes));
    return p;
}
fn rt_launch(name,n,src,dst,arg0,arg1) {
    let path=h_cat3("build/rdna_bake/",name,".hsaco");
    let mod=hsa_load_hsaco_file(path);
    if !mod {h_die(hsa_error());}
    let args=h_zero(h_take(64),64);
    store64(args,arg0);store64(args+8,arg1);
    h_print(1,h_cat3("Dispatch ",name,"\n"));
    rt_ok(hsa_dispatch_3d(mod,n/64,1,1,64,1,1,0,src,dst,n,args,1));
    rt_ok(hsa_unload_module(mod));
    return 0;
}
fn main() {
    if !hsa_open() {h_die(hsa_error());}
    h_print(1,h_cat3("HSA device ",hsa_device_name(),"\n"));
    h_assert(h_equal(hsa_device_name(),"gfx1201"),"this bake requires gfx1201");
    let queries=4096*192;let pixels=4096*2000;let bytes=4096*2048*4;
    let host=alloc(queries*48);let energy=alloc(4096*8);let table=alloc(32768*8);
    rt_samples(host,energy);rt_uv_table(table);
    let rays=rt_upload(host,queries*48);
    let hits=rt_alloc(queries*8);
    rt_launch("trace",queries,rays,hits,0,0);
    let probe=alloc(queries*8);
    rt_ok(hsa_download(probe,hits,queries*8));
    rt_verify(host,probe,queries);
    rt_ok(hsa_free(rays));
    let flux=rt_upload(energy,4096*8);let normals=rt_upload(table,32768*8);
    let a=rt_alloc(pixels*8);let b=rt_alloc(pixels*8);
    rt_launch("visibility",pixels,hits,a,flux,0);
    rt_launch("bounce",pixels,a,b,hits,normals);
    rt_launch("bounce",pixels,b,a,hits,normals);
    let out=rt_alloc(bytes);
    rt_ok(hsa_zero_gpu(out,bytes));
    rt_launch("resolve",pixels,a,out,0,0);
    rt_ok(hsa_download(host,out,bytes));
    rt_verify_atlas(host);
    h_save_bytes("build/rdna_bake/light.rgba",host,bytes,420);
    rt_ok(hsa_free(out));rt_ok(hsa_free(a));rt_ok(hsa_free(b));
    rt_ok(hsa_free(flux));rt_ok(hsa_free(normals));rt_ok(hsa_free(hits));
    hsa_close();return 0;
}
