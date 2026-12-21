import "damage.flex";
import "refinery.flex";

fn orb_streak(o,x,y,z) {
    // Third column follows the instantaneous velocity of the hot particle.
    let p=o+64;
    if !sc_unit(p+48,x,y,z) {return 0;}
    if !sc_unit(p,z,0,-x) {sc_v(p,65536,0,0);}
    let a=load64(p);let c=load64(p+16);
    sc_unit(p+24,y*c,z*a-x*c,-y*a);return 1;
}
fn orb_sparks(w,d,root,scale,quality,step) {
    let b=load64(d+16);let t=coupled_clock(b);
    if !coupled_ruptures(b) {return 0;}
    let bright=orb_ember_paint(w);let amber=bright+1;let dim=bright+2;
    let i=0;
    while i<load64(b+48) {
        let p=coupled_events(b)+40*i;
        if load64(p) {
            let j=0;
            while j<2+quality*10 {
                let seed=i*31+j;let k=orb_hash(seed+937);
                let age=t-load64(p)-(k*k>>16);
                let life=480+orb_hash(seed+188)/3;
                if age>0 && age<life {
                    let vx=(orb_hash(seed+981)-2048)*2;
                    let vy=(orb_hash(seed+432)-2048)*2;
                    let vz=(orb_hash(seed+809)-1100)*2;
                    let x=load64(b+16)+load64(p+8)*112+mm(vx*age/1000);
                    let y=load64(b+24)+load64(p+16)*112+mm(vy*age/1000);
                    let z=load64(b+32)+load64(p+24)*112+mm(vz*age/1000);
                    let mat=bright;if age*2>life {mat=amber;}if age*4>life*3 {mat=dim;}
                    let r=(10+k/118)*scale/10000;
                    let speed=sc_length(vx,vy,vz);
                    let trail=speed*(2+orb_hash(seed+18)/630)*scale/1000000;
                    let o=scene_box(w,mat,x*scale>>16,y*scale>>16,z*scale>>16,r,r,gas_max(r,trail));
                    h_assert(o,"hot particle capacity");
                    store64(o+16,262144+seed);
                    orb_streak(o,vx,vy,vz);
                    sc_v(o+208,load64(o+40)-vx*scale*step/1000000,load64(o+48)-vy*scale*step/1000000,load64(o+56)-vz*scale*step/1000000);
                    scene_attach(o,root);
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    return 0;
}
fn orb_module(w,d,quality) {return orb_module_at(w,d,quality,load64(load64(d)),load64(load64(d)));}
fn orb_module_at(w,d,quality,time,old) {
    return orb_module_build(w,d,quality,time,old,1);
}
// The cache writer separates the fixed machinery from the animated shell.
fn orb_module_build(w,d,quality,time,old,hardware) {
    let x=mm(ORB_MODULE_X);let y=mm(ORB_MODULE_Y);let z=mm(ORB_MODULE_Z);let scale=mm(ORB_MODULE_SCALE);
    let plate=orb_shell_paint(w);let hot=plate+1;
    store64(d+112,10);
    let root=damage_put(w,d,x,y,z,scale,plate,hot);
    orb_module_turn(root);
    if load64(w+320) {
        scene_volume_rotate(w,root);
        if load64(w+256)>2 {
            let light=load64(w+576)+160;
            orb_flash_place(light,root,scale);
        }
    }
    if hardware {orb_hardware(w,root,quality);}
    orb_sparks(w,d,root,scale,quality,time-old);
    // The impactor is the moving body from the shell solver.
    let f=load64(d);let ball=fem_demo_projectile(f);
    if time || old {
        // Before the solver starts the rigid impactor is in free flight.
        // Extrapolate the same initial state instead of popping it into view.
        let dt=gas_min(0,time);
        let vx=fem_q16(load64(ball+24));let vy=fem_q16(load64(ball+32));let vz=fem_q16(load64(ball+40));
        let a=(fem_q16(load64(ball))+vx*dt/1000)*scale>>16;
        let b=(fem_q16(load64(ball+8))+vy*dt/1000)*scale>>16;
        let c=(fem_q16(load64(ball+16))+vz*dt/1000)*scale>>16;
        let o=scene_sphere(w,3,a,b,c,fem_q16(load64(ball+120))*scale>>16);
        store64(o+16,196608);
        let delta=scale*(time-old)/1000;
        sc_v(o+208,a-(vx*delta>>16),b-(vy*delta>>16),c-(vz*delta>>16));
        scene_attach(o,root);
        if time<860 {
            let length=gas_min(1450,(860-time)*16);
            let dx=mm(-length*18/49);let dy=mm(length*4/49);let dz=mm(length);
            scene_jet(w,load64(o+40),load64(o+48),load64(o+56),sc_axis(root+64,dx,dy,dz),
                sc_axis(root+72,dx,dy,dz),sc_axis(root+80,dx,dy,dz),mm(47),sc_rgb(3910,1030,270));
        }
    }
    return root;
}
