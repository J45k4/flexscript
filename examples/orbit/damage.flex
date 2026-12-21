import "refinery.flex";
import "../../libs/physics/coupled.flex";
import "../../libs/physics/continuum/demo.flex";
import "../../libs/render/path/host.flex";
// Local-space fracture of a pressurised service module. The shell's own
// collision response places the vents. The film controls only the clock.
fn damage_new(dir,n) {
    let f=fem_demo_new();h_assert(f,"shell initialization");
    let w=fem_demo_world(f);let ball=fem_demo_projectile(f);
    fem_gravity(w,0,0,0);fem_plane_off(w);fem_velocity(ball,fem_ratio(18,10),fem_ratio(-42,100),fem_ratio(-49,10));
    fem_demo_show_projectile(f,0);
    let g=gas_new(n,dir);h_assert(g,"gas initialization");
    gas_solver(g,18000,12,6740,1);gas_forces(g,650,48,500,45100);
    gas_diffusion(g,gas_max(550,n*n/6),4096);gas_combustion(g,730,13900,6270,3900,6650,2010);
    h_assert(!gas_vent(g,1),"vent boundary");
    let b=coupled_new(w,g,ORB_VOLUME_X,ORB_VOLUME_Y,ORB_VOLUME_Z,ORB_VOLUME_EDGE);h_assert(b,"simulation coupling");
    coupled_rates(b,5000,3500);coupled_chamber(b,10500,0,-38000,178,103);
    let d=alloc(128);
    store64(d,f);store64(d+8,g);store64(d+16,b);
    store64(d+24,alloc(fem_demo_capacity()*80));return d;
}
// Secondary fuel feed. Each open element increases the effective nozzle
// area. Find the centre of the first tear once, then empty the tank into
// the grid through it. With an intact pressure shell there is no feed.
fn damage_feed(d) {
    let b=load64(d+16);let g=load64(d+8);let count=coupled_ruptures(b);
    if !count {return 1;}
    let age=coupled_clock(b)-coupled_first(b);
    if age<70 || age>=1180 {store64(d+104,0);return 1;}
    if !load64(d+64) {
        let i=0;
        while i<load64(b+48) {
            let evt=coupled_events(b)+40*i;
            if load64(evt) {
                let k=0;
                while k<24 {store64(d+72+k,load64(d+72+k)+load64(evt+8+k));k=k+8;}
            }
            i=i+1;
        }
        i=0;while i<24 {store64(d+72+i,load64(d+72+i)/count);i=i+8;}
        store64(d+64,1);store64(d+96,71000);
    }
    let mass=gas_min(load64(d+96),gas_min(count,42)*24);
    let scale=mass*gas_min(4096,load64(d+96)/5)>>12;
    let fuel=gas_max(0,scale);
    store64(d+96,load64(d+96)-mass);store64(d+104,scale*23);
    if !scale {return 1;}
    let i=0;
    while i<4 {
        let angle=i*1570796+age*2930;
        let x=sc_cos(angle)>>4;let y=sc_sin(angle)>>4;
        let t=age*11000+i*1234279;
        let wave=sc_sin(t)>>4;let size=248+((wave+4096)>>6);
        let a=load64(d+72)+(x*180>>12);let b0=load64(d+80)+(y*226>>12);
        let z=load64(d+88)+95+(wave>>6);
        let kick=gas_velocity(((x*3-y)*scale)>>12,((x+y*3)*scale)>>12,scale*5+(wave*scale>>11));
        let charge=gas_velocity(scale*3/5,scale/5,fuel*3/11);
        if gas_inject(g,a,b0,z,size,charge,kick,i==3) {return 0;}
        i=i+1;
    }
    return 1;
}
fn damage_advance(d,t) {
    let b=load64(d+16);let f=load64(d);
    // Always split at the same boundaries, including after a seek or cut.
    if t<load64(f) {return 0;}
    while load64(f)<t {
        let k=gas_min(t-load64(f),10-load64(f)%10);
        if !fem_demo_step(f,k) {return 0;}
        if !(load64(f)%10) {
            if !damage_feed(d) || !coupled_exchange(b,10,1) {return 0;}
        }
    }
    return 1;
}
fn damage_mesh(d,steel,hot) {
    let f=load64(d);
    if load64(d+32) && load64(d+40)==load64(f) && load64(d+48)==steel && load64(d+56)==hot {return load64(d+32);}
    let body=fem_demo_world(f);
    let writer=fem_writer(body,load64(d+24),fem_demo_capacity(),steel,hot,fem_i(650));
    h_assert(writer,"shell surface");
    if load64(d+112) {h_assert(fem_writer_ramp(writer,165,load64(d+112)),"temperature palette");}
    fem_surface_emit(body,writer,0);
    let n=fem_demo_rim(body,writer);
    h_assert(n && n<fem_demo_capacity(),"shell triangle budget");
    let m=path_mesh(load64(d+24),n,0);h_assert(m,"deforming mesh");
    path_mesh_drop(load64(d+32));store64(d+32,m);store64(d+40,load64(f));
    store64(d+48,steel);store64(d+56,hot);return m;
}
fn damage_close(d) {
    if !d {return 0;}
    path_mesh_drop(load64(d+32));syscall(11,load64(d+24),fem_demo_capacity()*80,0,0,0,0);
    coupled_close(load64(d+16));gas_close(load64(d+8));fem_demo_close(load64(d));return syscall(11,d,128,0,0,0,0);
}
fn damage_put(w,d,x,y,z,scale,steel,hot) {
    let o=scene_instance(w,damage_mesh(d,steel,hot),0,x,y,z,scale);h_assert(o,"fracture instance");
    let b=load64(d+16);let g=load64(d+8);
    if coupled_ruptures(b) && coupled_clock(b)<3600 {
        let originX=x+(load64(b+16)*scale>>16);let originY=y+(load64(b+24)*scale>>16);let originZ=z+(load64(b+32)*scale>>16);
        h_assert(scene_volume(w,gas_cells_gpu(g),gas_size(g),2,originX,originY,originZ,load64(b+40)*scale>>16,ORB_VOLUME_DENSITY,ORB_VOLUME_HEAT),"plume");
        scene_volume_detail(w,coupled_clock(b),ORB_VOLUME_DETAIL);
        let intensity=gas_min(51000,coupled_glow(b)/6+load64(d+104));
        let age=coupled_clock(b)-coupled_first(b);
        // Initial contact flash followed by the slower, fuel-fed burn.
        let flash=gas_max(0,115-age);let arc=flash*flash*6;
        let hue=orb_flash_hue(flash);
        if intensity || arc {scene_bulb(w,x,y,z+scale/2,hue,(((intensity+arc)*scale>>16)*scale>>16),0);}
    }
    return o;
}
