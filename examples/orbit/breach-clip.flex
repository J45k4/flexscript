// Read one centre-of-exposure sample without integrating the solver.
// Seek first, then add its geometry and/or volume to an ordinary world.
// The clip owns both GPU resources. Finish drawing before the next seek.
import "refinery.flex";
import "impact-input.flex";
import "../../libs/render/path/assets.flex";
import "../../libs/render/path/fog.flex";

global BREACH_METAL=1;
global BREACH_PLUME=2;
global BREACH_LIGHT=4;
global BREACH_ALL=7;

// Clip: arena, directory, ABC handle, timeline, GPU fog, GPU mesh, row,
// resident pairs, borrowed root and parent transforms for the volume.
fn breach_drop(c) {
    if !c {return 0;}
    let slots=load64(c+56);let i=0;
    while slots && i<breach_frames(c) {
        path_asset_drop(load64(slots+16*i));path_fog_drop(load64(slots+16*i+8));i=i+1;
    }
    path_asset_drop(load64(c+40));path_fog_drop(load64(c+32));
    asset_abc_drop(load64(c+16));return ax_release(load64(c));
}
fn breach_frames(c) {if !c {return 0;}return asset_abc_frames(load64(c+16));}
fn breach_open(dir,grid) {
    if !hsa_is_open || !ax_len(dir) || ax_len(dir)>4000 || grid<16 || grid>192 {return 0;}
    let pool=ax_pool();let c=ax_take(pool,576);if !c {return ax_release(pool);}
    store64(c,pool);store64(c+8,ax_string(pool,dir));
    if !load64(c+8) {return breach_drop(c);}
    let mark=h_mark();
    store64(c+16,asset_abc_reader(h_join(dir,"Breach.abc")));
    let file=ax_read(pool,h_join(dir,"Timeline.tsv"));h_reset(mark);
    store64(c+24,breach_timeline(pool,file,breach_frames(c),grid));
    if !load64(c+24) {return breach_drop(c);}
    store64(c+56,ax_take(pool,16*breach_frames(c)));
    if !load64(c+56) {return breach_drop(c);}
    store64(c+32,path_fog_create(grid));if !load64(c+32) {return breach_drop(c);}
    return c;
}
fn breach_gas(c,row) {
    if !load64(row+120) {return 1;}
    let mark=h_mark();let path=h_join(load64(c+8),layer_fog_name(load64(row)));
    let r=asset_vdb_reader(path);h_reset(mark);
    let ok=breach_fields(r,row) &&
        path_fog_read(load64(c+32),r,"density","heat","fuel",0,0,0);
    asset_vdb_drop(r);return ok;
}
fn breach_seek(c,index) {
    if index<0 || index>=breach_frames(c) {return 0;}
    let row=load64(c+24)+index*136;
    if load64(c+48)==row {return row;}
    if load64(load64(c+56)+16*index) {store64(c+48,row);return row;}
    let a=asset_abc_snapshot(load64(c+16),index);
    if !a || asset_count(a)!=load64(row+64) || asset_material_count(a)>27 {return asset_free(a);}
    // Centre the archived world positions on the mount. Preserve baked
    // orientation, normals, face materials and the relative particle paths.
    let i=0;let x=mm(ORB_MODULE_X);let y=mm(ORB_MODULE_Y);let z=mm(ORB_MODULE_Z);
    while i<asset_count(a) {
        let t=asset_triangle(a,i);let j=0;
        while j<72 {
            sc_v(t+j,load64(t+j)-x,load64(t+j+8)-y,load64(t+j+16)-z);j=j+24;
        }
        i=i+1;
    }
    let asset=path_asset(a);asset_free(a);if !asset {return 0;}
    if !breach_gas(c,row) {path_asset_drop(asset);return 0;}
    path_asset_drop(load64(c+40));store64(c+40,asset);store64(c+48,row);return row;
}
// Charge a conservative device budget before loading. Without textures or
// tangents each face takes 128 bytes of attributes, 64 of intersection data
// and at most two packed 32-byte nodes. Each tree and cube is page aligned.
fn breach_budget(c,first,count) {
    if first<0 || count<1 || first>breach_frames(c)-count {return 0;}
    let i=first;let bytes=0;let cube=(load64(load64(c+32)+8)+4095)&-4096;
    while i<first+count {
        let row=load64(c+24)+136*i;let faces=load64(row+64);
        bytes=bytes+faces*256+((faces+65534)/65535)*12288+cube*load64(row+120);i=i+1;
    }
    return bytes;
}
// Prepare before starting the game clock. Other frames can still stream.
// On failure earlier slots remain usable and breach_drop owns all storage.
fn breach_preload(c,first,count,limit) {
    let bytes=breach_budget(c,first,count);if !bytes || bytes>limit {return 0;}
    let i=first;
    while i<first+count {
        let slot=load64(c+56)+16*i;
        if !load64(slot) {
            let row=breach_seek(c,i);if !row {return 0;}
            if load64(row+120) {
                let fog=path_fog_pin(load64(c+32));if !fog {return 0;}
                store64(slot+8,fog);
            }
            store64(slot,load64(c+40));store64(c+40,0);
        }
        i=i+1;
    }
    return 1;
}
// The optional transform is relative to the original mounting orientation.
// The returned pose is borrowed until the next placement. Materials append
// after any already present in the caller's world.
fn breach_put(w,c,x,y,z,rx,ry,rz,layers) {
    if !w || !c || !load64(c+48) || layers<1 || layers>BREACH_ALL {return 0;}
    let row=load64(c+48);let asset=load64(c+40);let fog=load64(c+32);
    let slot=load64(c+56)+16*load64(row);
    if load64(slot) {asset=load64(slot);fog=load64(slot+8);}
    if (layers&BREACH_METAL) && (load64(w+520)+27>load64(w+536) ||
        load64(w+512)+load64(asset+8)>load64(w+528)) {return 0;}
    if (layers&BREACH_PLUME) && load64(row+120) && load64(w+320) {return 0;}
    if (layers&BREACH_LIGHT) && load64(row+128) && load64(w+256)>=load64(w+544) {return 0;}
    let root=h_zero(c+64,256);let parent=h_zero(c+320,256);
    sc_v(parent+40,x,y,z);sc_v(parent+208,x,y,z);scene_rotate(parent,rx,ry,rz);
    orb_module_turn(root);scene_attach(root,parent);
    if layers&BREACH_METAL {
        let first=orb_palette(w);orb_shell_paint(w);orb_ember_paint(w);
        if !path_asset_instance(w,asset,first,x,y,z,rx,ry,rz,65536) {return 0;}
    }
    let scale=mm(ORB_MODULE_SCALE);
    if (layers&BREACH_PLUME) && load64(row+120) {
        if !path_fog_bind(w,fog,x+(ORB_VOLUME_X*scale>>16),y+(ORB_VOLUME_Y*scale>>16),
            z+(ORB_VOLUME_Z*scale>>16),ORB_VOLUME_EDGE*scale>>16,ORB_VOLUME_DENSITY,ORB_VOLUME_HEAT) ||
            !scene_volume_rotate(w,root) || !scene_volume_detail(w,load64(row+32),ORB_VOLUME_DETAIL) {return 0;}
    }
    if (layers&BREACH_LIGHT) && load64(row+128) {
        let flash=gas_max(0,115-load64(row+32)+load64(row+48));
        let light=scene_bulb(w,x,y,z,orb_flash_hue(flash),load64(row+128),0);
        if !light {return 0;}orb_flash_place(light,root,scale);
    }
    return root;
}
