// Fixed-clock impact shot. Independent of a renderer, camera or scene graph.
import "surface.flex";

fn fem_demo_world(state) { return state+128; }
fn fem_demo_projectile(state) { return load64(state+24); }
fn fem_demo_hash(i) {
    let a=(i*1103515245+12345)&0x7fffffff;
    a=((a^(a>>13))*2246822519)&0x7fffffff;
    return a^(a>>16);
}
fn fem_demo_face(w,a,b,c,m) {
    let e=fem_add_shell(w,a,b,c,fem_ratio(24,1000),m);
    if !e { return 0; }
    fem_strength(e,fem_ratio(72+fem_demo_hash(fem_element_count(w)+791)%57,100));
    return e;
}
fn fem_demo_panel(w,m,nx,ny) {
    let j=0;
    while j<=ny {
        let i=0;
        while i<=nx {
            let seed=fem_demo_hash(j*(nx+1)+i+17);
            let edge=i==0 || i==nx || j==0 || j==ny;
            let x=i*4000/nx-2000; let y=j*3000/ny-1500; let z=0;
            if !edge {
                // Three press-formed ribs and two transverse swages. Vary
                // the triangulation independently from the surface relief.
                if i%5==0 { z=z+42; } else { x=x+seed%71-35; }
                if j%5==0 { z=z+27; } else { y=y+(seed/71)%71-35; }
            }
            let p=fem_add_node(w,fem_ratio(x,1000),fem_ratio(y,1000),fem_ratio(z,1000));
            if !p { return 0; }
            if edge { fem_pin(p,1); }
            i=i+1;
        }
        j=j+1;
    }
    j=0;
    while j<ny {
        let i=0;
        while i<nx {
            let k=j*(nx+1)+i;
            let a=fem_node(w,k); let b=fem_node(w,k+1);
            let c=fem_node(w,k+nx+1); let d=fem_node(w,k+nx+2);
            if fem_demo_hash(k+873)&1 {
                if !fem_demo_face(w,a,b,d,m) || !fem_demo_face(w,a,d,c,m) { return 0; }
            } else {
                if !fem_demo_face(w,a,b,c,m) || !fem_demo_face(w,b,d,c,m) { return 0; }
            }
            i=i+1;
        }
        j=j+1;
    }
    return 1;
}
fn fem_demo_close(state) {
    if !state { return 0; }
    return syscall(11,state,load64(state+16),0,0,0,0);
}
fn fem_demo_new() {
    let nx=20; let ny=15;
    let nodes=(nx+1)*(ny+1); let elements=2*nx*ny;
    let bytes=fem_world_bytes(nodes,elements,1);
    let state=alloc(128+bytes);
    if state<=0 { return 0; }
    store64(state+16,128+bytes);
    let w=fem_world_init(fem_demo_world(state),bytes,nodes,elements,1);
    // Effective plate parameters are deliberately compliant for a visible
    // impact at a film timescale. These are not a calibrated alloy.
    let m=fem_material(w,fem_i(1400),fem_i(540000),fem_ratio(29,100));
    fem_plasticity(m,fem_i(14500),fem_i(26000),fem_ratio(4,100),fem_ratio(17,100),fem_ratio(18,100));
    fem_thermal(m,fem_i(1600),fem_i(500),fem_i(293),fem_i(1350),fem_i(2600),fem_i(230000),fem_i(4400000),fem_ratio(18,1000000));
    fem_response(m,fem_ratio(6,10000),fem_i(2),fem_ratio(9,10),fem_ratio(7,10));
    if !fem_demo_panel(w,m,nx,ny) || !fem_prepare(w) { fem_demo_close(state); return 0; }
    fem_gravity(w,0,fem_ratio(-32,10),0);
    fem_contact_settings(w,fem_ratio(31,100),fem_ratio(28,100),fem_ratio(8,100));
    fem_plane(w,0,fem_one(),0,fem_ratio(-15,10));
    fem_ambient(w,fem_i(180),fem_i(293));
    let ball=fem_sphere(w,fem_ratio(-126,100),fem_ratio(32,100),fem_ratio(405,100),fem_ratio(44,100),fem_i(90));
    if !ball { fem_demo_close(state); return 0; }
    fem_velocity(ball,fem_ratio(18,10),fem_ratio(112,100),fem_ratio(-49,10));
    fem_sphere_heat(ball,fem_i(85000),fem_i(2700),fem_i(45000));
    store64(state+24,ball);
    return state;
}
fn fem_demo_step(state,ms) {
    if !state || ms<0 { return 0; }
    let w=fem_demo_world(state);
    let dt=fem_ratio(1,1000);
    let i=0;
    while i<ms {
        if !fem_step(w,dt) { return 0; }
        i=i+1;
    }
    store64(state,load64(state)+ms);
    return 1;
}

// The rigid clamp covers the pinned boundary. Its rounded-over rails and
// chamfered hex fasteners are render geometry, not extra contact shapes.
fn fem_demo_pair(s,i,vertical,offset,half,y,z) {
    let a=s+24*i; let b=a+144;
    let u=fem_ratio(half,1000); let v=fem_ratio(y+offset,1000); let h=fem_ratio(z,1000);
    if vertical {
        fem_vec(a,fem_neg(v),fem_neg(u),h); fem_vec(b,fem_neg(v),u,h);
    } else {
        fem_vec(a,fem_neg(u),v,h); fem_vec(b,u,v,h);
    }
    return 0;
}
fn fem_demo_rail(s,writer,vertical,offset,half) {
    let id=load64(writer+24);
    fem_demo_pair(s,0,vertical,offset,half,-65,-40);
    fem_demo_pair(s,1,vertical,offset,half,65,-40);
    fem_demo_pair(s,2,vertical,offset,half,65,40);
    fem_demo_pair(s,3,vertical,offset,half,50,55);
    fem_demo_pair(s,4,vertical,offset,half,-50,55);
    fem_demo_pair(s,5,vertical,offset,half,-65,40);
    let i=0;
    while i<6 {
        let a=s+i*24; let b=s+((i+1)%6)*24;
        fem_quad(writer,a,b,b+144,a+144,id);
        if i>0 && i<5 {
            fem_emit(writer,s,b,a,id); fem_emit(writer,s+144,a+144,b+144,id);
        }
        i=i+1;
    }
    return 0;
}
fn fem_demo_bolt(s,writer,x,y) {
    let id=load64(writer+24); let i=0;
    x=fem_ratio(x,1000); y=fem_ratio(y,1000);
    while i<6 {
        let angle=f64_mul(fem_i(i),0x3ff0c152382d7366);
        let c=f64_cos(angle); let d=f64_sin(angle);
        let a=s+i*24;
        fem_vec(a,f64_add(x,f64_mul(c,fem_ratio(34,1000))),f64_add(y,f64_mul(d,fem_ratio(34,1000))),fem_ratio(55,1000));
        fem_copy(a+144,a); store64(a+160,fem_ratio(76,1000));
        fem_vec(a+288,f64_add(x,f64_mul(c,fem_ratio(28,1000))),f64_add(y,f64_mul(d,fem_ratio(28,1000))),fem_ratio(82,1000));
        i=i+1;
    }
    let center=fem_vec(s+432,x,y,fem_ratio(82,1000));
    i=0;
    while i<6 {
        let a=s+i*24; let b=s+((i+1)%6)*24;
        fem_quad(writer,a,b,b+144,a+144,id);
        fem_quad(writer,a+144,b+144,b+288,a+288,id);
        fem_emit(writer,center,a+288,b+288,id);
        i=i+1;
    }
    return 0;
}
fn fem_demo_rim(w,writer) {
    let s=load64(w+104); let sign=-1;
    while sign<=1 && !fem_full(writer) {
        fem_demo_rail(s,writer,0,sign*1470,2045);
        fem_demo_rail(s,writer,1,sign*1980,1405);
        sign=sign+2;
    }
    sign=-1;
    while sign<=1 && !fem_full(writer) {
        let i=-3;
        while i<=3 && !fem_full(writer) {
            fem_demo_bolt(s,writer,i*645,sign*1470); i=i+1;
        }
        i=-2;
        while i<=2 && !fem_full(writer) {
            fem_demo_bolt(s,writer,sign*1980,i*585); i=i+1;
        }
        sign=sign+2;
    }
    return load64(writer+16);
}
fn fem_demo_capacity() { return 600*8+128+4*20+24*30; }
fn fem_demo_show_projectile(state,visible) { store64(state+32,!visible); return state; }
fn fem_demo_triangles(state,dst,capacity,material,hotMaterial) {
    if !state { return 0; }
    let w=fem_demo_world(state);
    let writer=fem_writer(w,dst,capacity,material,hotMaterial,fem_i(650));
    if !writer { return 0; }
    fem_surface_emit(w,writer,!load64(state+32));
    return fem_demo_rim(w,writer);
}
