import "layer-io.flex";
// Frame-centre cache for interchange. All geometry, clocks, light and VDB
// values come from the same functions used in the film. No document or UI.
import "motion.flex";
import "../../libs/render/path/exchange.flex";
import "../../libs/render/path/medium.flex";

// Per frame: 16 scalar measurements, optional 80-byte flash light at 128,
// up to 11 jet records at 208, then 190 Q16 matrices at 1024 (two rings,
// four escorts and 184 instanced ice chunks). The actor is in the shot layer.
global ORB_LAYER_STRIDE=25344;
fn layer_track(p,index) {return p+1024+128*index;}
fn layer_mesh(w,start,end,dir,name) {
    let a=path_snapshot(w,start,end);
    let ok=a && asset_write_usda(a,h_join(dir,name));
    asset_free(a);return ok;
}
fn layer_rings(w,quality,dir) {
    scene_reset(w);let mark=h_mark();let frame=h_zero(h_take(256),256);
    let root=h_zero(h_take(256),256);sc_identity(root+64);
    let inner=orb_habitat(w,root,frame,orb_palette(w),0,quality,0);
    let ok=layer_mesh(w,0,inner,dir,"Habitat.usda") &&
        layer_mesh(w,inner,load64(w+512),dir,"Flywheel.usda");
    h_reset(mark);return ok;
}
fn layer_ice_name(i) {
    if !(i%7) {if i&1 {return "ShaleB.usda";}return "ShaleA.usda";}
    if i&1 {return "FrostB.usda";}return "FrostA.usda";
}
fn layer_motion(s,w,p,dir,streak) {
    let mark=h_mark();let root=h_zero(h_take(256),256);let tmp=h_zero(h_take(256),256);
    let us=load64(p+16);let t=us/1000;
    orb_station_pose(root,ORB_STATION_X,ORB_STATION_Y,ORB_STATION_Z);
    orb_frame(tmp,root,t*ORB_OUTER_RATE,0,0);orbit_export_matrix(layer_track(p,0),tmp+40,65536);
    orb_frame(tmp,root,t*ORB_INNER_RATE,0,0);orbit_export_matrix(layer_track(p,1),tmp+40,65536);
    let begin=load64(w+512);let objects=load64(w+560);
    orb_traffic(s,w,us,us);
    let end=load64(w+512);let i=0;
    if end-begin>4 {h_reset(mark);return 0;}
    store64(p+104,end-begin);
    while i<end-begin {
        let o=objects+(begin+i)*256;
        orbit_export_matrix(layer_track(p,2+i),o+40,load64(o+136));i=i+1;
    }
    let count=load64(w+488);if count>11 || streak>1 || count<streak {h_reset(mark);return 0;}
    // Keep the game world's order of hero, escorts, then impact streak.
    store64(p+96,count);sc_words(p+208,w+1024+72*streak,(count-streak)*72);
    if streak {sc_words(p+208+72*(count-1),w+1024,72);}
    scene_reset(w);orb_ice(s,w,t,t);
    if load64(w+512)!=184 {h_reset(mark);return 0;}
    i=0;
    while i<184 {
        let o=objects+256*i;
        orbit_export_matrix(layer_track(p,6+i),o+40,load64(o+136));
        // Snapshot each shape/paint combination just once, in local space.
        if !load64(p) && (i==0 || i==1 || i==2 || i==7) {
            sc_v(o+40,0,0,0);sc_identity(o+64);sc_v(o+136,65536,65536,65536);
            if !layer_mesh(w,i,i+1,dir,layer_ice_name(i)) {h_reset(mark);return 0;}
        }
        i=i+1;
    }
    h_reset(mark);return 1;
}
// v holds the local grid corner, orientation, width, resolution and the
// inclusive active frame range, biased by one so zero means "never active".
fn layer_fog(s,w,d,p,v,scratch,dir) {
    if !load64(w+320) {return 1;}
    let n=load64(w+320);let cells=n*n*n;let g=load64(d+8);
    if n!=gas_size(g) || !load64(w+600) || gas_download_cells(g,scratch) {return 0;}
    if !load64(v+112) {
        sc_words(v,w+288,24);sc_words(v+24,w+608,72);
        store64(v+96,load64(w+312));store64(v+104,n);store64(v+112,load64(p)+1);
    }
    store64(v+120,load64(p)+1);
    let fields=scratch+cells*24;let smoke=scratch;let heat=smoke+8*cells;let fuel=heat+8*cells;
    layer_gas_grids(fields,scratch,n);
    let i=0;let a=0;let b=0;let c=0;
    while i<8*cells {
        let word=load64(scratch+i);let x=gas_smoke(word);let y=gas_energy(word);let z=gas_fuel(word);
        a=a+(x>0);b=b+(y>0);c=c+(z>0);
        store64(smoke+i,x*16);store64(heat+i,y*16);store64(fuel+i,z*16);i=i+8;
    }
    sc_v(p+72,a,b,c);store64(p+120,1);
    if !load64(v+128) {
        let detail=1;if load64(s+32)>1 && n<=128 {detail=2;}
        store64(v+128,path_medium_create(load64(s+24),n,detail));
    }
    return path_medium_grids(load64(v+128),w,fields+216) &&
        asset_vdb_write_grids(h_join(dir,layer_fog_name(load64(p))),fields,7);
}
fn layer_sample(s,w,shot,stream,palette,p,v,scratch,dir) {
    let mark=h_mark();let q=load64(s);let cut=cine_find_cut_us(q,load64(p+8));
    let hero=h_zero(h_take(256),256);let pose=hero+40;let m=h_take(128);let cam=h_take(120);
    if !cut || !orbit_export_pose(q,load64(p+8),pose,m,shot,cam) {h_reset(mark);return 0;}
    let us=cine_source_us(q,cut,load64(p+8));
    let time=cine_value_us(cine_channel(q,ORB_DAMAGE),us);
    let d=orbit_damage(s,gas_max(0,gas_min(time,3600)));
    let b=load64(d+16);let quality=load64(s+32);
    sc_v(p+16,us,time,coupled_clock(b));sc_v(p+40,coupled_ruptures(b),coupled_first(b),coupled_heat_j(b));
    store64(p+112,cine_value_us(cine_channel(q,ORB_GAIN),us));
    scene_reset(w);orbital_suns(w);orb_palette(w);
    let root=orb_module_build(w,d,quality,gas_min(time,3600),time,0);
    let count=load64(w+512);let a=path_snapshot(w,0,count);
    let ok=a && asset_abc_frame(stream,a);
    if ok {
        store64(p+64,asset_count(a));
        if asset_material_count(a)>asset_material_count(load64(palette)) {
            asset_free(load64(palette));store64(palette,a);a=0;
        }
    }
    asset_free(a);
    if ok && !load64(p) {
        orb_hardware(w,root,quality);
        ok=layer_mesh(w,count,load64(w+512),dir,"Refinery.usda");
    }
    if load64(w+256)>2 {sc_words(p+128,load64(w+576)+160,80);}
    // The impactor's streak (if any) was registered by orb_module_build.
    // Append the hero exhaust and the escort pairs in scene coordinates.
    let streak=load64(w+488);store64(hero+136,mm(ORB_COURIER_MM));
    ship_exhaust(w,hero,cine_value_us(cine_channel(q,ORB_DRIVE),us));
    ok=ok && layer_fog(s,w,d,p,v,scratch,dir) && layer_motion(s,w,p,dir,streak);
    h_reset(mark);return ok;
}
fn layer_measurements(dir,frames,n) {
    let pool=ax_pool();if !pool {return 0;}
    let w=ae_open(pool,h_join(dir,"Timeline.tsv"));if !w {return ax_release(pool);}
    ae_text(w,layer_head());
    let i=0;while i<n {
        let p=frames+i*ORB_LAYER_STRIDE;
        layer_log_row(w,p,load64(p+168));i=i+1;
    }
    let ok=ae_close(w,1);ax_release(pool);return ok;
}
