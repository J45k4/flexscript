// The same program runs on native and Wasm, without a renderer or assets.
import "../../libs/game/destruction.flex";
import "../../libs/game/fracture-volume.flex";

fn check_cuts(){
    if destruction_create(0) || destruction_create(257) {return 1;}
    let a=destruction_create(32);let b=destruction_create(32);let c=destruction_create(32);
    if destruction_begin_box(a,0,500,700,1,1) || destruction_begin_box(b,500,500,500,33,1) {return 2;}
    let source=destruction_solid();
    if destruction_box(source,0,0,0,0,5,10) || !destruction_box(source,0,0,0,3200,2100,1800) {return 3;}
    if destruction_volume6(source)!=6*6400*4200*3600 || destruction_triangles(source)!=12 {return 4;}
    if !destruction_begin(a,source,18,722) || !destruction_begin_box(b,3200,2100,1800,18,722) ||
       !destruction_begin_box(c,3200,2100,1800,18,548) {return 5;}
    if destruction_prepare(a,0)!= -1 || destruction_prepare(b,1000)!=1 {return 6;}
    let tries=0;
    while !destruction_ready(a) || !destruction_ready(c) {
        if destruction_prepare(a,1)<0 || destruction_prepare(c,3)<0 || tries>200 {return 7;}
        tries=tries+1;
    }
    if destruction_count(a)!=18 || destruction_count(c)!=18 || destruction_piece(b,-1) || destruction_piece(a,18) {return 8;}
    let i=0;let differences=0;
    while i<18 {
        let p=destruction_piece(a,i);let q=destruction_piece(b,i);
        if p==q || destruction_volume6(p)!=destruction_volume6(q) || ds_distance(p+72,q+72) {return 9;}
        if destruction_volume6(p)!=destruction_volume6(destruction_piece(c,i)) {differences=differences+1;}
        // Euler's formula for closed convex polyhedra. Each edge occurs twice.
        if destruction_vertices(p)+destruction_faces(p)!=load64(p+16)/2+2 {return 10;}
        if !destruction_radius(p) || !destruction_volume6(p) {return 11;}
        i=i+1;
    }
    if differences<12 || game_abs(destruction_source_volume6(a)-destruction_total_volume6(a))*500>destruction_source_volume6(a) {return 12;}
    let radii=game_vector(alloc(24),0,1000,0);
    if !destruction_begin_profile(a,radii,3,2000,12,4,8,2) || destruction_prepare(a,128)!=1 {return 13;}
    if destruction_count(a)<4 || destruction_count(a)>8 {return 14;}
    store64(radii+8,0);
    if destruction_begin_profile(a,radii,3,2000,8,4,4,4) {return 15;}
    // Existing breakable lattices remain usable in the same game.
    if !fracture_shapes(fracture_grid(1,1,1),1) {return 16;}
    if !destruction_begin_box(a,250,250,250,8,79) || destruction_prepare(a,128)!=1 ||
       destruction_count(a)!=8 {return 17;}
    if !destruction_box(source,90000,110000,-40000,40000,49000,38000) {return 18;}
    let centre=destruction_center(source);
    if game_x(centre)!=90000 || game_y(centre)!=110000 || game_z(centre)!= -40000 ||
       game_abs(load64(source+112)-(49000*49000+38000*38000)/300)>2 {return 19;}
    return 0;
}
fn check_solid(){
    let p=destruction_solid();let d=destruction_create(4);
    if !destruction_box(p,0,0,0,600,800,400) || !destruction_finish(p) {return 61;}
    // Leave out a face. Then replace it with a duplicate of the opposite
    // one. That passes the edge count check but leaves an open mesh.
    store64(p+8,5);store64(p+16,20);
    if destruction_finish(p) || destruction_begin(d,p,4,91) {return 62;}
    ds_box(p,0,0,0,600,800,400);store64(p+8,5);store64(p+16,20);
    ds_quad(p,0,2,3,1);
    if destruction_finish(p) || destruction_begin(d,p,4,91) {return 63;}
    ds_box(p,0,0,0,600,800,400);
    game_vector(destruction_point(p,7),0,0,0);
    if destruction_finish(p) || destruction_begin(d,p,4,91) {return 64;}
    if !destruction_box(p,0,0,0,200000,200000,200000) ||
       destruction_volume6(p)!=384000000000000000 ||
       game_abs(load64(p+112)-266666666)>2 {return 65;}
    return 0;
}
fn check_field(){
    if destruction_ground(31,0,0) || destruction_ground(65,0,0) {return 20;}
    let a=destruction_ground(256,-25617,-25341);let b=destruction_ground(64,1200,1200);
    destruction_uploaded(a);
    if destruction_rows(a) || destruction_crater(a,100000,100000,1100,550,1) || destruction_rows(a) {return 21;}
    if !destruction_crater(a,-17,259,1200,550,8) || destruction_soil(a,-17,259)>= -500 {return 22;}
    let y=destruction_soil(a,-17,259);
    if !destruction_rows(a) || destruction_rows(a)>28 || destruction_node(a,257,0) {return 23;}
    if !destruction_kick(a,-17,259,5100,5300) || destruction_active(b) {return 24;}
    let first=0;let i=0;
    while i<450 {
        i=i+1;destruction_step_ground(a);
        if !first && destruction_offset(a,17983,259) {first=i;}
    }
    if first<10 || first>40 || destruction_active(a) || destruction_peak(a) || destruction_soil(a,-17,259)!=y {return 25;}
    let p=destruction_pit(6200,4800);let q=destruction_pit(2100,1200);
    if !destruction_excavate(p,a,-17,259) || !destruction_excavate(q,b,7600,7600) {return 26;}
    if !destruction_excavate_step(p,19) || destruction_excavate_step(p,19) || destruction_soil(a,-17,259)> -4650 {return 27;}
    destruction_ground_reset(b);
    if destruction_excavate_step(q,5) || destruction_soil(b,7600,7600) {return 28;}
    let mark=alloc(destruction_impact_bytes());
    if !destruction_impact(b,mark,100,7600,7600,200000,850,8800,-2000,5) || !destruction_active(b) {return 29;}
    if destruction_impact_energy(mark)!=200000 || load64(mark+56)<=0 || load64(mark+64)>=0 {return 30;}
    // The impact's live position is copied to the existing propagation queue.
    let m=sa_create(24000,4);let pcm=gr_zero(alloc(128),128);game_short(pcm,10000);
    let clip=sa_clip(pcm,64,24000,-1);sa_listener(m,7600,0,11030,0);
    if !sa_propagation(m,343000,32) || !sa_emit_at(m,clip,mark,1000,1000,3) {return 31;}
    game_vector(mark,0,0,0);
    let samples=alloc(1024);sa_mix(m,samples,239);
    if !sa_pending(m) || sa_active(m) {return 32;}
    sa_mix(m,samples,8);
    if sa_pending(m) || !sa_active(m) {return 33;}
    return 0;
}
fn check_dynamics(){
    let g=destruction_ground(128,-12800,-12800);
    let w=destruction_world(12,512,g);let d=destruction_create(16);
    if !destruction_begin_box(d,1750,2500,1200,12,123) || destruction_prepare(d,1000)!=1 {return 41;}
    if destruction_spawn_all(w,d,0,7000,0,11)!= -1 || destruction_bodies(w) {return 42;}
    if destruction_spawn_all(w,d,0,7000,0,12000)!=0 || destruction_bodies(w)!=12 {return 43;}
    if destruction_spawn(w,destruction_piece(d,0),0,0,0,3)!= -1 || destruction_state(w,12) {return 44;}
    if destruction_blast(w,0,3900,0,12000,3250000)!=12 {return 45;}
    let count=0;let j=0;let first=0;
    while j<720 {
        if !destruction_step(w) {return 46;}
        let i=0;
        while i<destruction_events(w){
            let hit=destruction_event(w,i);
            if !hit || destruction_impact_energy(hit)<500 || load64(hit+24)!=j+1 {return 47;}
            if !first {first=j+1;}
            count=count+1;i=i+1;
        }
        if destruction_event(w,i) {return 48;}
        j=j+1;
    }
    if first<20 || count<2 || destruction_resting(w)!=12 || destruction_active(g) {return 49;}
    if !destruction_push(w,1,0,0,0,0,5500000,0) || !destruction_step(w) || destruction_resting(w)==12 {return 50;}
    let state=destruction_state(w,0);let ground=destruction_ground_version(g);
    destruction_reset(w);
    if destruction_state(w,0)!=state || destruction_bodies(w) || destruction_events(w) || destruction_shape(w,0) {return 51;}
    if destruction_ground_version(g)!=ground || destruction_spawn_all(w,d,0,7000,0,12000)!=0 {return 52;}
    return 0;
}
fn main(){
    let result=check_cuts();if result {return result;}
    result=check_solid();if result {return result;}
    result=check_field();if result {return result;}
    return check_dynamics();
}
