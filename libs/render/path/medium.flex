// Optical grid bake for a scene_volume. Four nonnegative Q16 planes
// share the solver's coordinate system. The GPU input remains borrowed.
import "host.flex";
import "../../assets/vdb.flex";

fn path_medium_create(dir,n,subdivisions) {
    if n<2 || n>256 || (subdivisions!=1 && subdivisions!=2) {return 0;}
    let side=(n-1)*subdivisions+1;if side>256 {return 0;}
    let bytes=32*side*side*side;
    let ctx=alloc(128+bytes);if ctx<=0 {return 0;}
    sc_v(ctx,n,subdivisions,side);store64(ctx+24,bytes);
    sc_v(ctx+32,film_program(dir,"medium"),film_memory(512),film_memory(bytes));
    store64(ctx+64,side);store64(ctx+72,4096/subdivisions);return ctx;
}
fn path_medium_drop(ctx) {
    if !ctx {return 0;}
    hsa_unload_module(load64(ctx+32));film_check(hsa_free(load64(ctx+40)));film_check(hsa_free(load64(ctx+48)));
    return ax_drop(ctx,128+load64(ctx+24));
}
// Fill four OpenVDB descriptors. The caller must write them before the
// next bake or path_medium_drop. One volume index unit is one solver cell.
fn path_medium_grids(ctx,w,grids) {
    if !ctx || !w || !grids || !load64(w+328) || load64(w+320)!=load64(ctx) ||
        load64(w+312)<4096 || load64(w+312)>2147483647 || load64(w+472)>1048576 ||
        load64(w+480)>1048576 {return 0;}
    let input=load64(ctx+40);let output=load64(ctx+48);let bytes=load64(ctx+24);
    film_check(hsa_upload(input,w,512));
    film_dispatch(load64(ctx+32),bytes/32,input,output,ctx+64);
    film_check(hsa_download(ctx+128,output,bytes));
    let n=load64(ctx+16);let voxel=65536/load64(ctx+8);let stride=bytes/4;let data=ctx+128;
    asset_vdb_grid(grids,"extinction",data,n,n,n,0,0,0,voxel);
    asset_vdb_grid(grids+72,"emission_r",data+stride,n,n,n,0,0,0,voxel);
    asset_vdb_grid(grids+144,"emission_g",data+stride*2,n,n,n,0,0,0,voxel);
    asset_vdb_grid(grids+216,"emission_b",data+stride*3,n,n,n,0,0,0,voxel);
    return 1;
}
