// Check the conversion of the native base-two transmittance and the
// integrated RGB source to world-space OpenVDB coefficients.
import "../../scripts/lib/build.flex";
import "../../libs/render/path/medium.flex";
import "../../libs/render/path/fog.flex";
import "../../libs/physics/fluids/fields.flex";

fn medium_test(dir) {
    let n=16;let bytes=n*n*n*8;let src=h_zero(h_take(bytes),bytes);let i=0;
    while i<bytes {store64(src+i,gas_cell(4096,4751,0,0));i=i+8;}
    let cells=film_upload(src,bytes);let w=scene_new(1,1,1);
    let ctx=path_medium_create(dir,n,2);let fields=h_take(288);
    h_assert(ctx && !path_medium_create(dir,129,2) && !path_medium_create(dir,2,0),"optical lattice size");
    h_assert(!path_medium_grids(ctx,w,fields),"no grid");
    h_assert(scene_volume(w,cells,n,0,0,0,0,65536,4096,512),"unit cube");
    h_assert(path_medium_grids(ctx,w,fields),"medium readback");
    let side=31;let samples=side*side*side;
    let j=0;
    while j<4 {
        let p=fields+72*j;
        h_assert(load64(p+16)==side && load64(p+24)==side && load64(p+32)==side &&
            load64(p+64)==32768,"aligned half steps");
        j=j+1;
    }
    // A unit fog coefficient over one metre transmits 1/2. For a 3/64 m
    // step the Q12 opacity is 131. Integrating the three exported sources
    // over that step should reproduce the camera's Q12 sample.
    let values=h_take(24);sc_v(values,3076,388,77);
    i=0;
    while i<samples {
        let extinction=load64(load64(fields+8)+8*i);
        h_assert(extinction==45426,"ln(2) in Q16");
        j=0;while j<3 {
            let source=load64(load64(fields+80+72*j)+8*i);
            let integrated=(source*131+extinction/2)/extinction;
            h_assert(sc_abs(integrated-load64(values+8*j))<=1,"homogeneous radiance");j=j+1;
        }
        i=i+1;
    }
    // Change the borrowed field in place. A red hot, optically thin
    // plane must radiate even when its extinction rounds to zero.
    h_zero(src,bytes);store64(src,gas_cell(0,4751,0,0));film_check(hsa_upload(cells,src,bytes));
    h_assert(path_medium_grids(ctx,w,fields),"empty and optically thin cells");
    h_assert(!load64(load64(fields+8)) && load64(load64(fields+80))==1048576 &&
        load64(load64(fields+80)+8)>0 && !load64(load64(fields+80)+16),"zero extinction limit and interpolation");
    store64(w+320,17);
    h_assert(!path_medium_grids(ctx,w,fields),"check borrowed field resolution");
    scene_drop(w);path_medium_drop(ctx);film_check(hsa_free(cells));return 1;
}
fn fog_cache_test(path) {
    let fields=h_take(216);let src=h_zero(h_take(64),64);let dst=h_take(64);
    store64(src,7);store64(src+8,8);store64(src+48,1048560);store64(src+56,65536);
    asset_vdb_grid(fields,"a",src,2,2,2,-1,-1,-1,4096);
    asset_vdb_grid(fields+72,"b",src,2,2,2,-1,-1,-1,2048);
    asset_vdb_grid(fields+144,"overflow",src,2,2,2,-1,-1,-1,4096);
    let bad=h_zero(h_take(64),64);store64(bad+56,1048576);store64(fields+152,bad);
    h_assert(asset_vdb_write_grids(path,fields,3),"fog fixture");
    let r=asset_vdb_reader(path);let w=scene_new(1,1,1);let f=path_fog_create(2);
    h_assert(r && w && f && !path_fog_create(1) && !path_fog_create(257),"fog dimensions");
    h_assert(!path_fog_bind(w,f,0,0,0,8192,4096,0) && !path_fog_pin(f),"uninitialised fog");
    h_assert(path_fog_read(f,r,"a",0,0,-1,-1,-1) && path_fog_bind(w,f,0,0,0,8192,4096,0),"single field");
    h_assert(!path_fog_read(f,r,"a","b",0,-1,-1,-1) && !path_fog_read(f,r,"a","bad",0,-1,-1,-1) &&
        !path_fog_read(f,r,"a",0,0,0,0,0) && !path_fog_read(f,r,0,0,0,0,0,0) &&
        !path_fog_read(f,r,"a","overflow",0,-1,-1,-1),"reject incompatible fields");
    film_check(hsa_download(dst,load64(w+328),64));
    h_assert(!load64(dst) && load64(dst+8)==1 && load64(dst+48)==65535 && load64(dst+56)==4096,
        "Q16 rounding and last good GPU state");
    let pose=path_fog_pin(f);
    h_assert(pose && !path_fog_pin(pose) && !path_fog_pin(f) && !path_fog_read(pose,r,"a",0,0,-1,-1,-1) &&
        !path_fog_bind(w,f,0,0,0,8192,4096,0),"pinned fog is read-only and the new staging buffer is empty");
    h_assert(path_fog_read(f,r,0,"a","a",-1,-1,-1),"emission without smoke");
    asset_vdb_drop(r);
    h_assert(path_fog_bind(w,f,0,0,0,8192,4096,0),"second upload");
    film_check(hsa_download(dst,load64(w+328),64));
    h_assert(load64(dst+56)==gas_cell(0,4096,4096,0),"owned upload after reader close");
    path_fog_drop(f);
    h_assert(path_fog_bind(w,pose,0,0,0,8192,4096,0),"independent pinned volume");
    film_check(hsa_download(dst,load64(w+328),64));
    h_assert(load64(dst+48)==65535 && load64(dst+56)==4096,"pinned cells survive staging reuse and close");
    scene_drop(w);path_fog_drop(pose);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(hsa_open(),"HSA");
    medium_test(b_option(argc,argv,"--kernels","build/orbit/"));
    fog_cache_test(b_option(argc,argv,"--output",h_join(h_dir(load64(argv)),"medium.vdb")));
    hsa_close();h_print(1,"Volume extinction and emitted radiance passed.\n");return 0;
}
