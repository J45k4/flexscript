import "sequence.flex";
import "traffic.flex";
import "module.flex";
import "ship.flex";
import "station.flex";
import "../../libs/cinema/cinema.flex";
global ORB_COURIER_MM=867;
fn orbital_suns(w) {
    return scene_sun(w,-43100,8200,-50400,sc_rgb(4096,2990,1870),20800,1024) &&
        scene_sun(w,33000,29100,44000,sc_rgb(1550,2440,4096),4800,0);
}
fn orbital_world(w,t,quality) {return orbital_at(w,t,quality,t);}
fn orbital_sky(w) {return scene_planet(w,54000,-30400,-59400,47200,-43100,8200,-50400);}
fn orbital_at(w,t,quality,old) {
    scene_reset(w);store64(w+280,t);
    scene_glare(w,440);scene_lens(w,-970,95);
    orbital_sky(w);
    h_assert(orbital_suns(w),"orbital lights");
    let base=orb_station_at(w,ORB_STATION_X,ORB_STATION_Y,ORB_STATION_Z,t,quality,old);
    return base;
}
fn orbital_camera(w,t) {
    h_assert(cine_look(w,mm(1650),mm(1020),mm(12400),mm(0),mm(-240),0,83000,25700,0,0),"camera");return 0;
}

// Persistent geometry, animation and simulation. The same constructor
// serves the film, interactive viewport and flight controller.
fn orbit_world() {return scene_new(131072,65535,128);}
fn orbit_new(dir,quality,grid) {
    h_assert(quality>=0 && quality<=2 && grid>=16 && grid<=192,"invalid scene quality");
    let s=alloc(304);store64(s,orb_edit());store64(s+8,ship_mesh());
    // Reserved names stay stable as station LOD, traffic and fracture change.
    let i=0;
    while i<5 {store64(s+224+16*i,65536+i);i=i+1;}
    store64(s+232,"Peregrine");store64(s+248,"Escort.Port.01");store64(s+264,"Escort.Starboard.01");
    store64(s+280,"Escort.Port.02");store64(s+296,"Escort.Starboard.02");
    store64(s+24,dir);store64(s+32,quality);store64(s+40,grid);return s;
}
fn orbit_close(s) {
    if !s {return 0;}
    path_mesh_drop(load64(s+56));path_mesh_drop(load64(s+64));
    damage_close(load64(s+16));path_mesh_drop(load64(s+8));cine_sequence_free(load64(s));
    return syscall(11,s,304,0,0,0,0);
}
fn orbit_damage(s,time) {
    let d=load64(s+16);
    if d && time<load64(load64(d)) {damage_close(d);d=0;}
    if !d {d=damage_new(load64(s+24),load64(s+40));store64(s+16,d);}
    h_assert(damage_advance(d,time),"impact integration");return d;
}
fn orbit_layer(s,w,us,old,includeHero) {
    let q=load64(s);let quality=load64(s+32);
    orbital_at(w,us/1000,quality,old/1000);
    let o=0;
    if includeHero {
    o=scene_instance(w,load64(s+8),0,0,0,0,mm(ORB_COURIER_MM));
    h_assert(scene_id(o,65536) && scene_names(w,s+224,5) && cine_pose_us(o+40,q,ORB_ACTOR,us),"courier pose");
    if us!=old {
        let prev=s+128;
        h_assert(cine_pose_us(prev,q,ORB_ACTOR,old) && scene_previous(w,o,prev),"courier motion");
    }
    ship_exhaust(w,o,cine_value_us(cine_channel(q,ORB_DRIVE),us));
    if quality {orb_traffic(s,w,us,old);}
    }
    let time=cine_value_us(cine_channel(q,ORB_DAMAGE),us);
    let now=gas_max(0,gas_min(time,3600));
    let d=orbit_damage(s,now);
    orb_module_at(w,d,quality,gas_min(time,3600),cine_value_us(cine_channel(q,ORB_DAMAGE),old));
    if quality {orb_ice(s,w,us/1000,old/1000);}
    return o;
}
fn orbit_camera(s,w,cut,us,old) {
    h_assert(cine_rig_us(w,load64(s),cine_shot(cut),us),"camera sample");
    h_assert(cine_rig_us(w+128,load64(s),cine_shot(cut),old),"previous camera");return 0;
}

fn orbit_scene(s,w,us,old) {return orbit_layer(s,w,us,old,1);}
