// Optional visual event beside the seventh gate. Read the stored camera
// samples according to distance flown, so time seeks, varying frame rates
// and film shutter samples give the same pose at the same pilot position.
// The effect has no influence on steering, gates or the FXRP protocol.
import "breach-clip.flex";
import "options.flex";

global PILOT_IGNITION_Z= -22500;
global PILOT_MODULE_Z= -33800;

fn pilot_impact_load(s,dir,n,preload) {
    if !s || load64(s+640) {return 0;}
    let c=breach_open(dir,n);if !c {return 0;}
    if !breach_span(load64(c+24),breach_frames(c),asset_abc_fps(load64(c+16)),s+648) {return breach_drop(c);}
    let low=load64(s+656);let high=load64(s+664);
    let bytes=breach_budget(c,low,high-low+1);
    if preload {
        // Leave most device memory available for the render targets.
        let limit=gas_min(1610612736,hsa_vram_total()/4);
        if !bytes || bytes>limit {return breach_drop(c);}
        h_print(2,h_cat3("Loading impact frames, up to ",h_int((bytes+1048575)>>20)," MiB of device data\n"));
        if !breach_preload(c,low,high-low+1,limit) {return breach_drop(c);}
    }
    store64(s+640,c);return 1;
}
fn pilot_impact_option(argc,argv) {
    return orb_flag(argc,argv,"--impact") || orb_flag(argc,argv,"--impact-grid") || orb_flag(argc,argv,"--preload-impact");
}
fn pilot_impact_args(s,argc,argv,window) {
    let dir=b_option(argc,argv,"--impact",0);
    if !dir {return !pilot_impact_option(argc,argv);}
    return pilot_impact_load(s,dir,orb_arg(argc,argv,"--impact-grid","96"),window || orb_flag(argc,argv,"--preload-impact"));
}
fn pilot_impact_index(s) {
    let c=load64(s+640);if !c {return -1;}
    // First rupture at -22.5 m. The edit advances one second per six metres.
    let z=PILOT_IGNITION_Z*120-load64(s+16);
    let at=load64(s+648)+ax_round(z*asset_abc_fps(load64(c+16)),120*6000);
    return ax_clamp(at,load64(s+656),load64(s+664));
}
fn pilot_impact(s,w,quality) {
    let c=load64(s+640);if !breach_seek(c,pilot_impact_index(s)) {return 0;}
    let p=s+128;let x=mm(-2020);let y=mm(810);let z=mm(PILOT_MODULE_Z);
    let root=breach_put(w,c,load64(p+40)+sc_axis(p+64,x,y,z),load64(p+48)+sc_axis(p+72,x,y,z),
        load64(p+56)+sc_axis(p+80,x,y,z),ORB_STATION_RX,ORB_STATION_RY,ORB_STATION_RZ,BREACH_ALL);
    if !root {return 0;}
    orb_hardware(w,root,quality);return 1;
}
