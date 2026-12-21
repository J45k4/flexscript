import "world.flex";
import "take.flex";
import "options.flex";
import "../../libs/render/rdna.flex";

// Shared state for film frames, flight replay and evaluated world exports.
// The optional asset at 56 uses an Alembic reader at 64 or a glTF clip at
// 136..152. Bounds at 80..127 stay fixed for the duration of a turntable.
fn orb_project(dir,quality,grid,raster) {
    let c=alloc(208);store64(c,orbit_world());
    h_assert(load64(c),"scene allocation");
    let mode=RDNA_FILM;if raster {mode=RDNA_PREVIEW;}
    store64(c+8,rdna_create(dir,mode));h_assert(load64(c+8),"renderer initialization");
    store64(c+24,dir);store64(c+32,quality);store64(c+40,grid);
    return c;
}
fn orb_show(c) {
    if !load64(c+48) {store64(c+48,orbit_new(load64(c+24),load64(c+32),load64(c+40)));}
    return load64(c+48);
}
fn orb_project_close(c) {
    if !c {return 0;}
    asset_abc_drop(load64(c+64));
    pilot_take_close(load64(c+192));
    path_look_drop(load64(c+184));path_hdr_drop(load64(c+160));scene_drop(load64(c));orbit_close(load64(c+48));path_asset_drop(load64(c+56));
    rdna_destroy(load64(c+8));
    return syscall(11,c,208,0,0,0,0);
}
fn orb_import(c,path) {
    let file=0;
    if load64(c+64) {
        file=asset_abc_snapshot(load64(c+64),0);h_assert(file,"Alembic first pose");
    }else {
        file=asset_read_ex(path,-1,c+176);if !file {h_die(load64(c+176));}
    }
    let a=path_asset(file);h_assert(a,"device mesh upload failed");
    path_asset_drop(load64(c+56));store64(c+56,a);h_assert(asset_bounds(file,c+80),"asset bounds");asset_free(file);
    return a;
}
// The bind-pose framing stays fixed as an actor walks or deforms. An
// Alembic clip reuses the device mesh within a held pose, even for
// progressive exposures and shutter samples requested at different times.
fn orb_motion_asset(c,us) {
    if !load64(c+136) {return 0;}
    let sec=gas_max(0,us)*65536/1000000;let key=sec;let reader=load64(c+64);
    if reader {key=asset_abc_index(reader,sec);}
    if key==load64(c+152) {return 1;}
    let file=0;
    if reader {file=asset_abc_snapshot(reader,key);h_assert(file,"Alembic pose");}
    else {
        file=asset_read_pose_ex(load64(c+136),-1,load64(c+144),sec,c+176);
        if !file {h_die(load64(c+176));}
    }
    let a=path_asset(file);h_assert(a,"pose upload");asset_free(file);
    path_asset_drop(load64(c+56));store64(c+56,a);store64(c+152,key);return 1;
}
fn orb_inputs(c,argc,argv) {
    let path=b_option(argc,argv,"--asset",0);
    let flight=b_option(argc,argv,"--flight",0);
    h_assert(flight || !pilot_impact_option(argc,argv),"--impact requires a flight recording");
    if flight {
        h_assert(!path && !orb_flag(argc,argv,"--edit"),"a flight is a separate camera source");
        let take=pilot_take_open(flight);h_assert(take,"invalid flight recording or simulation checksum mismatch");
        h_assert(pilot_impact_args(load64(take+16),argc,argv,0),"impact cache, grid or preload budget");
        store64(c+192,take);store64(c+200,pilot_rig(b_option(argc,argv,"--rig","chase")));
    }
    if orb_flag(argc,argv,"--animation") {
        h_assert(path,"--animation requires --asset");
        store64(c+136,path);store64(c+144,orb_arg(argc,argv,"--animation","0"));store64(c+152,-1);
        if ax_ext(path,".abc") {
            let r=asset_abc_reader(path);
            h_assert(r && !load64(c+144),"expected Flexscript Alembic cache and animation 0");
            store64(c+64,r);store64(c+152,0);
        }
    }
    if path {orb_import(c,path);orb_motion_asset(c,0);}
    let hdr=b_option(argc,argv,"--hdri",0);
    if hdr {
        let map=path_hdr_open(hdr,orb_arg(argc,argv,"--hdr-gain","4096"));h_assert(map,"HDR environment load");store64(c+160,map);
    }
    return 1;
}
fn orb_product(c,w,us) {
    scene_reset(w);store64(w+280,us/1000);
    let a=load64(c+56);let b=c+80;let first=path_asset_bind(w,a);
    let r=0;let k=0;
    while k<24 {
        r=gas_max(r,load64(b+k+24)-load64(b+k));k=k+8;
    }
    let scale=gas_min(65536*1000,65536*131072/gas_max(1,r));h_assert(scale>0,"asset extent too large");
    let x=(load64(b)+load64(b+24))*scale>>17;let y=(load64(b+8)+load64(b+32))*scale>>17;
    let z=(load64(b+16)+load64(b+40))*scale>>17;
    h_assert(path_asset_instance(w,a,first,-x,-y,-z,0,0,0,scale),"asset instance");
    scene_environment(w,1,sc_rgb(2510,2480,2770));
    scene_sun(w,-3,6,5,sc_rgb(4096,3740,3100),5990,4100);
    scene_sun(w,4,2,-3,sc_rgb(1600,2620,4096),8270,1900);
    let angle=(us%12000000)*6283185/12000000;
    h_assert(cine_look(w,sc_sin(angle)*4,12500,sc_cos(angle)*4,0,0,0,0,37300,0,0),"product camera");
    return 4096;
}
fn orb_sample(c,center,us,frame) {
    orb_motion_asset(c,us);
    let gain=orb_layers(c,center,us,frame);
    if load64(c+160) {path_hdr_bind(load64(c),load64(c+160));}
    return gain;
}
fn orb_layers(c,center,us,frame) {
    let w=load64(c);
    if load64(c+192) {
        pilot_take_scene(load64(c+192),orb_show(c),w,load64(c+32),us,us-frame,load64(c+200));
        return 4096;
    }
    if load64(c+56) {
        orb_product(c,w,us-frame);sc_words(w+128,w,120);return orb_product(c,w,us);
    }
    let s=orb_show(c);let q=load64(s);
    center=gas_max(0,gas_min(center,ORB_END_MS*1000));
    let cut=cine_find_cut_us(q,center);h_assert(cut,"timeline gap");
    let t=cine_source_us(q,cut,us);let old=cine_source_us(q,cut,us-frame);
    orbit_scene(s,w,t,old);orbit_camera(s,w,cut,t,old);
    return cine_value_us(cine_channel(q,ORB_GAIN),t);
}
