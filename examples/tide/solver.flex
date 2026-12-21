// TIDEKEEPER. Three independent physical experiments in the same frame.
// World coordinates are metres. Construction values are in millimetres.
import "../../libs/physics/render.flex";
import "../../libs/assets/subdivide.flex";

fn tide_m(n) {return part_ratio(n,1000);}
fn tide_q(n) {return ax_round(n*65536,1000);}
fn tide_noise(i) {return aw_mix(i+0x528cc241ab1)&0x7fffffff;}
fn tide_vessel(w) {
    let up=part_one();
    h_assert(w && part_plane(w,0,up,0,0),"basin");
    part_gravity(w,0,tide_m(-9810),0);
    part_settings(w,2,tide_m(60),part_ratio(1,240));
    let globe=part_rigid(w,0,tide_m(349),0,tide_m(232),0);
    h_assert(globe,"fixed sphere");return globe;
}
// Opposing bronze nozzles: tangent (1,1.58,0), a 30 mm particle
// spacing and one inlet slice every 8 ms. Aim the left jet just past
// the crown of the globe and the right jet at its shoulder.
fn tide_emit(w,elapsed,side) {
    let sign=1;if side {sign= -1;}
    let i=0;
    while i<9 {
        let j=i%3-1;let k=i/3-1;
        if j*j+k*k<2 {
            let seed=tide_noise(elapsed*13+i+1207*side);
            let x=sign*(-624-j*25);let y=116+j*16;let z=k*30+sign*64;
            let p=part_liquid(w,tide_m(x),tide_m(y),tide_m(z),tide_m(15));
            h_assert(p,"liquid capacity");
            part_velocity(p,tide_m(sign*(2000+seed%42)),
                tide_m(3070+((seed>>8)%63)-side*310),
                tide_m(sign*(-85)+(seed>>18)%61-30));
        }
        i=i+1;
    }
    return 1;
}
fn tide_water(ms) {
    let w=part_world(1200,65536);let globe=tide_vessel(w);
    part_fluid(w,part_i(1000),part_i(14),part_ratio(1,10000),part_ratio(72,1000));
    let now=0;
    while now<=ms {
        tide_emit(w,now,0);tide_emit(w,now,1);
        let dt=ms-now;if dt>8 {dt=8;}
        h_assert(part_advance(w,tide_m(dt))>=0,"water integration");
        now=now+8;
    }
    h_assert(part_check(w),"water consistency");
    h_print(2,h_cat3("Water samples ",h_int(part_count(w)-1),h_cat3("   steps ",h_int(part_ticks(w)),"\n")));
    if ms>=300 {h_assert(part_len(part_reaction(globe))>0,"sphere received no water");}
    return w;
}
fn tide_surface(w,dx) {
    let field=part_field_new(2400/dx+1,1600/dx+1,2000/dx+1,
        tide_m(-1200),tide_m(-120),tide_m(-1000),tide_m(dx));
    h_assert(field,"liquid grid");
    let a=sim_liquid_asset(w,field,part_ratio(22,100));
    part_field_close(field);h_assert(a,"surface extraction");return a;
}
fn tide_sand(ms) {
    let w=part_world(800,16384);let globe=tide_vessel(w);
    part_surface(globe,tide_m(420),tide_m(370),tide_m(50),tide_m(620));
    let i=0;
    while i<504 {
        // A perforated feed above the clock. Vary size, speed, and the
        // initial spin. A few dark grains catch narrow metallic highlights.
        let seed=tide_noise(9000+i);let x=i%7;let y=i/7;
        let r=tide_m(3+seed%5);
        let p=part_grain(w,tide_m(35+18*x+(seed>>8)%7),tide_m(720+y*20),
            tide_m((i%3)*17+(seed>>16)%12-19),r,f64_mul(part_i(32000),part_cube(r)));
        h_assert(p,"grain capacity");
        part_tag(p,1+((seed>>9)%4==0));
        part_surface(p,tide_m(520),tide_m(390),tide_m(65),tide_m(560));
        part_velocity(p,tide_m((seed>>8)%227-126),tide_m(-190-(seed>>12)%590),
            tide_m((seed>>9)%308-140));
        part_spin(p,0,tide_m((seed>>3)%9000),0);i=i+1;
    }
    h_assert(part_advance(w,tide_m(ms))>=0 && part_check(w),"grain integration");return w;
}
fn tide_curtain(ms) {
    // A pleated silk banner hangs from discrete pins. The remaining
    // nodes can swing under gravity and a sideways pressure load.
    let nx=28;let ny=22;
    let w=fem_world((nx+1)*(ny+1),nx*ny*2,0);h_assert(w,"cloth allocation");
    let mat=fem_material(w,fem_i(430),fem_i(178000),fem_ratio(32,100));
    h_assert(mat && fem_response(mat,fem_ratio(1,4000),0,0,0),"cloth material");
    fem_gravity(w,0,tide_m(-9810),0);fem_contact_settings(w,0,tide_m(350),fem_i(2));
    let j=0;
    while j<=ny {
        let i=0;
        while i<=nx {
            let x= -2680+i*51;let y=1430-j*63;
            let z= -1540+95*sc_sin(i*784000+j*21000)/65536;
            let p=fem_add_node(w,tide_m(x),tide_m(y),tide_m(z));
            h_assert(p,"cloth node");
            if !j && !(i%4) {fem_pin(p,1);}
            else {
                let breeze=61*sc_sin(i*277000-j*237000)/65536;
                fem_load(p,tide_m(14+j),0,tide_m(18+breeze/2));
            }
            if i && j {
                let k=j*(nx+1)+i;let a=fem_node(w,k-nx-2);let b=fem_node(w,k-nx-1);let d=fem_node(w,k-1);
                h_assert(fem_add_shell(w,a,d,b,tide_m(2),mat) && fem_add_shell(w,b,d,p,tide_m(2),mat),"silk panel");
            }
            i=i+1;
        }
        j=j+1;
    }
    let steps=fem_advance(w,tide_m(ms));h_assert(steps>=0 && fem_check(w),"silk integration");
    let shell=sim_fem_asset(w,fem_i(450),0,27000);h_assert(shell,"cloth surface");
    // The first pass of the FEM shell writer follows the original grid.
    // Weave a narrow contrasting hem into the last row of the front face.
    let i=0;
    while i<nx*ny*2 {
        let u=(i/2)%nx;let v=i/(nx*2);
        if u==nx-2 || v==ny-2 {store64(asset_triangle(shell,i)+72,2);}
        i=i+1;
    }
    let cloth=asset_loop_subdivide(shell,2);asset_free(shell);
    h_assert(cloth,"silk subdivision");
    fem_close(w);h_print(2,h_cat3("Cloth steps ",h_int(steps),"\n"));return cloth;
}

// Portable geometry for one exposure of a simulation layer.
fn tide_mesh(kind,ms,cell) {
    if kind==1 {
        let w=tide_water(ms);let a=tide_surface(w,cell);part_close(w);return a;
    }
    if kind==2 {
        let w=tide_sand(ms);let a=sim_sphere_asset(w,1,8,5);part_close(w);return a;
    }
    if kind==3 {return tide_curtain(ms);}
    return 0;
}
