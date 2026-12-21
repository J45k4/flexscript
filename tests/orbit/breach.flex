// Compare the native cache player with freshly evaluated live scenes.
// Includes triangle order, the face palette, light placement, all three raw
// gas channels and the four optical grids recomputed from replayed cells.
import "../../examples/orbit/breach-clip.flex";
import "../../examples/orbit/world.flex";
import "../../examples/orbit/options.flex";
import "../../libs/render/path/exchange.flex";
import "../../libs/render/path/medium.flex";

fn check_optics(dir,frame,w,ctx,grids,dst) {
    let path=h_join(dir,layer_fog_name(frame));
    let r=asset_vdb_reader(path);
    h_assert(r && asset_vdb_count(r)==7 && path_medium_grids(ctx,w,grids),"optical cache");
    let i=0;
    while i<4 {
        let grid=grids+72*i;let n=load64(grid+16);let src=load64(grid+8);
        store64(grid+8,dst);h_assert(asset_vdb_read(r,grid),"optical lattice");
        let j=0;
        while j<8*n*n*n {
            let a=load64(src+j);let b=load64(dst+j);
            if a!=b {h_assert(gpu_f32_pack(ax_from_q16(a))==gpu_f32_pack(ax_from_q16(b)),"optical site");}
            j=j+8;
        }
        i=i+1;
    }
    asset_vdb_drop(r);return 1;
}
fn check_recovery(s,live,c,w,i,raw) {
    let row=breach_seek(c,i);h_assert(row && row==breach_seek(c,i),"seek and hold");
    let t=load64(row+24);let d=orbit_damage(s,gas_max(0,gas_min(t,3600)));
    let b=load64(d+16);
    h_assert(coupled_clock(b)==load64(row+32) && coupled_ruptures(b)==load64(row+40) &&
        coupled_first(b)==load64(row+48) && coupled_heat_j(b)==load64(row+56),"reproduce event clock");
    scene_reset(live);orbital_suns(live);orb_palette(live);
    let pose=orb_module_build(live,d,load64(s+32),gas_min(t,3600),t,0);
    scene_reset(w);orbital_suns(w);
    let root=breach_put(w,c,mm(ORB_MODULE_X),mm(ORB_MODULE_Y),mm(ORB_MODULE_Z),0,0,0,BREACH_ALL);
    h_assert(root && h_bytes(root+40,pose+40,96),"mounted pose");
    h_assert(load64(w+256)==load64(live+256) &&
        h_bytes(load64(w+576),load64(live+576),load64(w+256)*80),"flash and suns");
    h_assert(h_bytes(load64(w+568)+96,load64(live+568)+96,load64(live+520)*96),"matching surface palette");
    let before=path_snapshot(live,0,load64(live+512));let after=path_snapshot(w,0,load64(w+512));
    let faces=load64(row+64);
    h_assert(before && after && asset_count(before)==faces && asset_count(after)==faces &&
        h_bytes(asset_triangles(before),asset_triangles(after),faces*80),"face positions and material IDs");
    asset_free(before);asset_free(after);
    let n=load64(w+320);
    h_assert(n==load64(live+320) && (n!=0)==load64(row+120),"volume activation");
    if n {
        h_assert(!load64(w+464) && load64(live+464)==2 && h_bytes(w+288,live+288,40) &&
            h_bytes(w+472,live+472,16) && h_bytes(w+600,live+600,80) && load64(w+504)==load64(live+504),
            "ghost-free gas transform and optical clock");
        let bytes=8*n*n*n;
        h_assert(!gas_download_cells(load64(d+8),raw) && !hsa_download(raw+bytes,load64(w+328),bytes),"download");
        let k=0;
        while k<bytes {
            h_assert((load64(raw+k)&0xffffffffffff)==load64(raw+bytes+k),"smoke, heat and fuel");k=k+8;
        }
        h_assert(!breach_put(w,c,0,0,0,0,0,0,BREACH_PLUME),"do not replace an active volume");
    }
    return faces;
}
fn check_seek(c,w,frames) {
    h_assert(!breach_seek(c,-1) && !breach_seek(c,frames),"out-of-range seek");
    let i=0;while i<3 {
        let at=(frames-1)*(2-i)/2;
        let row=breach_seek(c,at);h_assert(row,"backwards seek");
        scene_reset(w);scene_material(w,1,1,1,0);
        let root=breach_put(w,c,12345,-800,233,13000,89453,-36000,BREACH_ALL);
        let obj=load64(w+560);
        h_assert(root && load64(obj+248)==1 && h_bytes(obj+40,root+40,24) && load64(root+40)==12345,
            "nonzero material offset and relative transform");
        if load64(row+120) {h_assert(h_bytes(root+64,w+608,72),"attached field orientation");}
        scene_reset(w);h_assert(breach_put(w,c,0,0,0,0,0,0,BREACH_METAL) &&
            !load64(w+320) && !load64(w+256) && load64(w+512),"isolated geometry");
        scene_reset(w);h_assert(breach_put(w,c,0,0,0,0,0,0,BREACH_PLUME) &&
            !load64(w+512) && !load64(w+520) && !load64(w+256),"isolated gas");i=i+1;
    }
    return 1;
}
// Warm a short run including the first volume. A seek outside that window
// must leave the uploaded meshes and grids available when we rewind.
fn check_warm(c,w,frames) {
    let i=0;
    while i<frames && !load64(load64(c+24)+i*136+120) {i=i+1;}
    if i==frames {i=0;}
    let count=gas_min(3,frames-i);
    let bytes=breach_budget(c,i,count);
    h_assert(bytes>0 && !breach_budget(c,-1,1) && !breach_budget(c,i,0) && !breach_budget(c,frames,1) &&
        !breach_preload(c,i,count,bytes-1),"reject invalid ranges and underbudget preload");
    h_assert(breach_preload(c,i,count,bytes),"preload window");
    let slot=load64(c+56)+16*i;let mesh=load64(slot);let pose=load64(slot+8);
    h_assert(mesh && breach_preload(c,i,count,bytes) && load64(slot)==mesh && load64(slot+8)==pose,
        "preload is idempotent");
    if frames>count {h_assert(breach_seek(c,(i+count)%frames),"stream outside the pinned window");}
    let j=count;
    while j {
        j=j-1;let at=i+j;let row=breach_seek(c,at);scene_reset(w);
        h_assert(row && breach_put(w,c,0,0,0,0,0,0,BREACH_ALL),"rewind to pinned pose");
        let a=load64(slot+j*16);let fog=load64(slot+j*16+8);
        h_assert(a && load64(load64(w+560)+240)==load64(a+32+96*load64(a)) &&
            (fog!=0)==load64(row+120) && (!fog || load64(w+328)==load64(fog+16)),"reuse pinned GPU allocations");
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(hsa_open(),"HSA");
    let kernels=b_option(argc,argv,"--kernels","build/orbit/");let dir=b_option(argc,argv,"--input",0);
    let n=orb_arg(argc,argv,"--grid","24");let quality=orb_arg(argc,argv,"--quality","1");
    let c=breach_open(dir,n);let count=breach_frames(c);
    h_assert(count && !breach_open(dir,0) && !breach_open("",n),"cache root");
    let s=orbit_new(kernels,quality,n);let live=orbit_world();let w=scene_new(8,128,8);
    h_assert(!breach_put(w,c,0,0,0,0,0,0,BREACH_ALL),"not yet sampled");
    let sub=1;if quality==2 && n<=128 {sub=2;}
    let side=(n-1)*sub+1;let size=8*side*side*side;
    let ctx=path_medium_create(kernels,n,sub);let raw=alloc(16*n*n*n);let dst=alloc(size);
    let grids=h_take(288);h_assert(ctx && raw>0 && dst>0,"comparison buffers");
    let i=0;let triangles=0;let active=0;
    while i<count {
        let mark=h_mark();
        triangles=triangles+check_recovery(s,live,c,w,i,raw);
        if load64(w+320) {check_optics(dir,i,w,ctx,grids,dst);active=active+1;}
        if !(i%24) || i==count-1 {h_print(2,h_cat3("verified frame ",h_int(i),"\n"));}
        h_reset(mark);i=i+1;
    }
    check_seek(c,w,count);check_warm(c,w,count);
    h_print(1,h_cat3(h_int(count)," replay frames with ",h_int(triangles)));
    h_print(1,h_cat3(" triangles and ",h_int(active)," seven-field volume frames passed.\n"));
    ax_drop(raw,16*n*n*n);ax_drop(dst,size);path_medium_drop(ctx);
    scene_drop(live);scene_drop(w);orbit_close(s);breach_drop(c);hsa_close();return 0;
}
