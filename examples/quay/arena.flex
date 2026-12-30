// Dimensions are millimetres. Movement and visibility use the same cover.
import "engine";
global q_walls=0;
global q_wall_count=0;
global q_grid=0;
global q_queue=0;
global q_goal= -1;
global q_foes=0;
global q_px=0;
global q_pz=17500;
global q_py=1620;
global q_yaw=0;
global q_pitch=0;
global q_seed=12977;
global q_difficulty=1;
global q_solo_mode= -1;
global q_solo_team=0;
global q_small_map=0;
global q_live_field=0;
global q_field_choice=0;
global q_aim_choice=3;
global q_ally_bots=2;
global q_enemy_bots=3;
global q_grid_revision=0;

fn q_field_name(id) {
    if id==1 {return "VALIMO";}
    if id==2 {return "KASVIHUONE";}
    if id==3 {return "HALLI";}
    if id==4 {return "TUTKA";}
    return "SATAMA";
}
fn q_chosen_field(game) {
    if game==3 {return q_aim_choice;}
    return q_field_choice;
}

fn q_rand(n) {q_seed=(q_seed*1664525+1013904223)&0xffffffff;return (q_seed>>8)%n;}
fn q_dist(x,z) {return fixed3_root(x*x+z*z);}
fn q_alloc() {
    q_walls=alloc(64*40);q_grid=alloc(32*42*8);q_queue=alloc(32*42*8);
    q_foes=alloc(5*96);
    return q_walls>0 && q_grid>0 && q_queue>0 && q_foes>0;
}
fn quay_wall(x,z,hw,hd,height) {
    h_assert(q_wall_count<64 && hw>0 && hd>0 && height>0,"invalid cover");
    let p=q_walls+q_wall_count*40;
    store64(p,x-hw);store64(p+8,x+hw);store64(p+16,z-hd);store64(p+24,z+hd);
    store64(p+32,height);q_wall_count=q_wall_count+1;return 1;
}
fn q_clear(x,z,radius) {
    if q_small_map && (render__abs(x)>9000-radius || render__abs(z)>11500-radius) {return 0;}
    if render__abs(x)>16000-radius || render__abs(z)>21000-radius {return 0;}
    let i=0;
    while i<q_wall_count {
        let p=q_walls+i*40;
        if x>load64(p)-radius && x<load64(p+8)+radius &&
           z>load64(p+16)-radius && z<load64(p+24)+radius {return 0;}
        i=i+1;
    }
    return 1;
}
// Intersect a finite ray with axis-aligned slabs. Direction is in millionths.
fn q_box(x,y,z,dx,dy,dz,x0,x1,y0,y1,z0,z1,limit) {
    let a=0;let b=limit;let axis=0;
    while axis<3 {
        if !dx {
            if x<x0 || x>x1 {return limit;}
        }else {
            let lo=(x0-x)*1000000/dx;let hi=(x1-x)*1000000/dx;
            if lo>hi {let t=lo;lo=hi;hi=t;}
            a=en_max(a,lo);b=en_min(b,hi);if a>b {return limit;}
        }
        x=y;y=z;dx=dy;dy=dz;x0=y0;y0=z0;x1=y1;y1=z1;axis=axis+1;
    }
    return a;
}
fn q_cover(x,y,z,dx,dy,dz,limit) {
    let i=0;
    while i<q_wall_count {
        let p=q_walls+i*40;
        limit=q_box(x,y,z,dx,dy,dz,load64(p),load64(p+8),0,load64(p+32),
                    load64(p+16),load64(p+24),limit);
        i=i+1;
    }
    return limit;
}
// A reverse breadth-first search gives every guard a route to the player.
// Recompute only on crossing a grid boundary. -1 = solid, 0 = unreached.
fn q_cell(x,z) {return (z+21000)/1000*32+(x+16000)/1000;}
fn q_cx(cell) {return cell%32*1000-15500;}
fn q_cz(cell) {return cell/32*1000-20500;}
fn q_grid_init() {
    let i=0;
    while i<1344 {store64(q_grid+i*8,q_clear(q_cx(i),q_cz(i),390)-1);i=i+1;}
    q_goal= -1;q_grid_revision=q_grid_revision+1;return 1;
}
fn q_neighbor(i,k) {
    if k==0 && i%32 {return i-1;}
    if k==1 && i%32<31 {return i+1;}
    if k==2 && i>=32 {return i-32;}
    if k==3 && i<1312 {return i+32;}
    return i;
}
fn q_routes() {
    let goal=q_cell(q_px,q_pz);if goal==q_goal {return 0;}q_goal=goal;
    let i=0;let start=0;let near=10000000000;
    while i<1344 {
        if load64(q_grid+i*8)>=0 {
            store64(q_grid+i*8,0);
            let x=q_cx(i)-q_px;let z=q_cz(i)-q_pz;let dist=x*x+z*z;
            if dist<near {near=dist;start=i;}
        }
        i=i+1;
    }
    store64(q_grid+start*8,1);store64(q_queue,start);
    let at=0;let end=1;
    while at<end {
        let cell=load64(q_queue+at*8);let k=0;
        while k<4 {
            let nb=q_neighbor(cell,k);
            if !load64(q_grid+nb*8) {
                store64(q_grid+nb*8,load64(q_grid+cell*8)+1);
                store64(q_queue+end*8,nb);end=end+1;
            }
            k=k+1;
        }
        at=at+1;
    }
    return 1;
}
fn q_next(x,z) {
    let cell=q_cell(x,z);let next=cell;let best=load64(q_grid+cell*8);
    if best<1 {best=9999;}
    let k=0;
    while k<4 {
        let nb=q_neighbor(cell,k);let cost=load64(q_grid+nb*8);
        if cost>0 && cost<best {next=nb;best=cost;}
        k=k+1;
    }
    return next;
}
// Guard record: feet X,Z, health, yaw, walk phase, hit flash, shot flash,
// death progress, acquisition time, shot cooldown, strafe sign, burst count.
fn q_spawn(i,x,z) {
    let b=q_foes+i*96;gui__zero(b,96);
    h_assert(q_clear(x,z,340),"guard spawn blocked");
    store64(b,x);store64(b+8,z);store64(b+16,100);store64(b+24,180000);
    // Let the first guard engage promptly, but stagger the opening volleys.
    let ready=1150+i*160-(q_difficulty-1)*440;
    if q_difficulty==2 {ready=410+i*360;}
    store64(b+72,ready);store64(b+80,1-2*(i%2));return 1;
}
fn q_guards() {
    if q_small_map {
        gui__zero(q_foes,480);q_spawn(0,0,-9000);q_routes();return 1;
    }
    q_spawn(0,-1450,3800);q_spawn(1,2450,-3600);q_spawn(2,-9500,-3000);
    q_spawn(3,11800,6200);q_spawn(4,-3000,-12100);
    q_routes();return 1;
}
fn q_free(x,z,skip) {
    if !q_clear(x,z,350) {return 0;}
    let i=0;
    while i<5 {
        let b=q_foes+i*96;
        if b!=skip && load64(b+16)>0 {
            let dx=load64(b)-x;let dz=load64(b+8)-z;
            if dx*dx+dz*dz<490000 {return 0;}
        }
        i=i+1;
    }
    if skip && (q_px-x)*(q_px-x)+(q_pz-z)*(q_pz-z)<640000 {return 0;}
    return 1;
}
