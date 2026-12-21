import "world.flex";
import "../../libs/physics/checkpoint.flex";
import "../../libs/physics/store.flex";

// Store time inside the 10 ms exchange interval, the secondary fuel
// reservoir and its nozzle as well as both solvers. A mesh is rebuilt
// on demand, so a cache has no dependency on camera, materials or LOD.
fn damage_save(d,path) {
    if !d {return 0;}
    let b=load64(d+16);let bytes=coupled_checkpoint_bytes(b)+80;
    let data=alloc(bytes);if data<=0 {return 0;}
    store64(data,0x315442524f584c46);store64(data+8,bytes);
    store64(data+16,gas_size(load64(d+8)));store64(data+24,load64(load64(d)));
    bytes_copy(data+32,d+64,48);
    let ok=coupled_checkpoint(b,data+80,bytes-80) && sim_store(path,data,bytes);
    syscall(11,data,bytes,0,0,0,0);return ok;
}
fn damage_load(d,path) {
    if !d {return 0;}
    let b=load64(d+16);
    let limit=gas_checkpoint_bytes(load64(d+8))+1048576;
    let data=sim_load(path,limit);if !data {return 0;}
    let bytes=sim_bytes(data);let ok=0;
    if bytes>=256 && load64(data)==0x315442524f584c46 && load64(data+8)==bytes &&
       load64(data+16)==gas_size(load64(d+8)) && load64(data+24)>=0 && load64(data+24)<=3600 &&
       load64(data+24)/10*10==load64(data+152) && coupled_resume(b,data+80,bytes-80) {
        bytes_copy(d+64,data+32,48);store64(load64(d),load64(data+24));
        path_mesh_drop(load64(d+32));store64(d+32,0);ok=1;
    }
    sim_release(data);return ok;
}
// Resolve the very first exposure sample through the edit. A group can
// restart from that time even when its opening frame has motion blur.
fn orbit_cache_time(s,center,shutter,samples) {
    let q=load64(s);let cut=cine_find_cut_us(q,gas_max(0,gas_min(center,ORB_END_MS*1000)));
    h_assert(cut,"timeline gap at checkpoint");
    let us=cine_source_us(q,cut,cine_sample_us(center,shutter,0,samples));
    return gas_max(0,gas_min(3600,cine_value_us(cine_channel(q,ORB_DAMAGE),us)));
}
fn orbit_restore(s,path,time) {
    let d=damage_new(load64(s+24),load64(s+40));
    if !damage_load(d,path) || load64(load64(d))>time {damage_close(d);return 0;}
    damage_close(load64(s+16));store64(s+16,d);return 1;
}
