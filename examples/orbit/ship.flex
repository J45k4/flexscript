import "station.flex";
import "../../libs/assets/surface.flex";
import "../../libs/render/path/host.flex";
// Original courier hull, built as swept elliptical sections and faceted
// lifting surfaces. The same geometry buffer is reused for every escort.
fn ship_tri(dst,a,b,c,m) {
    sc_words(dst,a,24);sc_words(dst+24,b,24);sc_words(dst+48,c,24);store64(dst+72,m);return dst+80;
}
fn ship_loft(q,p,r,sides,material) {
    let i=0;
    while i<sides {
        let j=(i+1)%sides;
        let m=material;
        if material==1 {m=11;if sides==24 && i%6==4 {m=12;}}
        q=ship_tri(q,p+i*24,p+j*24,r+j*24,m);
        q=ship_tri(q,p+i*24,r+j*24,r+i*24,m);
        i=i+1;
    }
    return q;
}
fn ship_section(dst,x,y,z,ry,rz) {
    let i=0;
    while i<24 {
        let angle=i*6283185/24;
        sc_v(dst+i*24,mm(x),mm(y)+sc_cos(angle)*ry/1000,mm(z)+sc_sin(angle)*rz/1000);
        i=i+1;
    }
    return dst;
}
fn ship_fairing(dst,p,x,y,z,length,ry,rz,mat) {
    let j=0;let a=p;let b=p+576;
    while j<=10 {
        let angle=j*3141593/10;let s=sc_sin(angle);
        ship_section(b,x+((length*sc_cos(angle))>>16),y,z,ry*s>>16,rz*s>>16);
        if j {dst=ship_loft(dst,a,b,24,mat);}
        let swap=a;a=b;b=swap;j=j+1;
    }
    return dst;
}
fn ship_wing(dst,p,side) {
    let q=p+96;
    sc_v(p,mm(1000),mm(4),mm(side*220));
    sc_v(p+24,mm(-680),mm(120),mm(side*310));
    sc_v(p+48,mm(-1360),mm(-42),mm(side*280));
    sc_v(p+72,mm(-740),mm(-141),mm(side*260));
    sc_v(q,mm(-1060),mm(235),mm(side*2050));
    sc_v(q+24,mm(-1460),mm(270),mm(side*2060));
    sc_v(q+48,mm(-1850),mm(251),mm(side*2140));
    sc_v(q+72,mm(-1480),mm(220),mm(side*2045));
    dst=ship_loft(dst,p,q,4,1);
    dst=ship_tri(dst,q,q+24,q+48,8);
    dst=ship_tri(dst,q,q+48,q+72,8);
    return dst;
}
fn ship_asset() {
    let mark=h_mark();let src=h_take(20000*80);let p=h_take(1200);let q=p+576;let dst=src;
    ship_section(p,2460,24,0,5,8);ship_section(q,960,38,0,190,361);
    dst=ship_loft(dst,p,q,24,1);
    ship_section(p,-230,0,0,330,506);dst=ship_loft(dst,q,p,24,1);
    ship_section(q,-1020,0,0,300,458);dst=ship_loft(dst,p,q,24,2);
    ship_section(p,-1690,65,0,177,260);dst=ship_loft(dst,q,p,24,1);
    ship_section(q,-1710,65,0,0,0);dst=ship_loft(dst,p,q,24,4);
    dst=ship_fairing(dst,p,300,206,0,800,230,285,13);
    dst=ship_fairing(dst,p,-90,329,0,440,121,199,13);
    dst=ship_canopy(dst,p);
    let side= -1;
    while side<=1 {
        dst=ship_wing(dst,p,side);dst=ship_skin_detail(dst,p,side);dst=ship_rudder(dst,p,side);
        let z=side*806;
        ship_section(p,290,-22,z,3,7);ship_section(q,-481,-13,z,241,185);
        dst=ship_loft(dst,p,q,24,4);
        ship_section(p,-570,-12,z,251,197);dst=ship_loft(dst,q,p,24,8);
        ship_section(q,-1400,0,z,239,203);dst=ship_loft(dst,p,q,24,1);
        ship_section(p,-1480,0,z,229,199);dst=ship_loft(dst,q,p,24,3);
        ship_section(q,-1720,0,z,208,184);dst=ship_loft(dst,p,q,24,2);
        ship_section(p,-1960,0,z,201,168);dst=ship_loft(dst,q,p,24,5);
        ship_section(q,-1950,0,z,158,143);dst=ship_loft(dst,p,q,24,10);
        ship_section(p,-1890,0,z,0,0);dst=ship_loft(dst,q,p,24,6);
        let j=0;
        while j<6 {
            ship_section(p,-1510-j*60,0,z,238-j*5,207-j*4);
            ship_section(q,-1530-j*60,0,z,237-j*5,206-j*4);
            let band=12;if j==5 {band=6;}
            dst=ship_loft(dst,p,q,24,band);j=j+1;
        }
        dst=ship_nozzle(dst,p,z);
        dst=ship_fairing(dst,p,-918,255,z,336,16,24,6);
        dst=ship_fairing(dst,p,-810,243,z+side*58,267,20,20,3);
        dst=ship_fairing(dst,p,-322,-71,z+side*220,823,36,28,5);
        dst=ship_fairing(dst,p,-1250,224,side*1990,260,33,36,7);
        side=side+2;
    }
    dst=ship_fairing(dst,p,-790,282,0,455,96,156,3);
    dst=ship_fairing(dst,p,-1030,362,0,167,34,32,7);
    h_assert(dst<=src+20000*80,"courier capacity");
    // Use the same asset construction path as imported craft. Drop the
    // collapsed triangle at each pole and preserve the sharp control edges.
    let a=asset_create((dst-src)/80,13);h_assert(a,"courier asset");
    let corners=h_take(192);let normal=h_take(24);let t=src;
    while t<dst {
        if ax_face(normal,t,t+24,t+48) {
            let nx=sc_abs(load64(normal));let ny=sc_abs(load64(normal+8));let nz=sc_abs(load64(normal+16));
            let u=0;let v=8;
            if nx>ny && nx>nz {u=16;}else if ny>nz {v=16;}
            let j=0;
            while j<3 {
                let pt=t+j*24;
                ax_corner(corners+64*j,load64(pt),load64(pt+8),load64(pt+16),load64(pt+u),load64(pt+v),0,0,0);
                j=j+1;
            }
            h_assert(asset_append(a,corners,load64(t+72),1),"courier triangle");
        }
        t=t+80;
    }
    h_assert(asset_smooth_normals(a,56800),"courier crease normals");
    let w=scene_new(1,13,1);orb_palette(w);
    let i=1;
    while i<=13 {
        let mat=load64(w+568)+i*96;let dstmat=asset_material(a,i);
        let rgb=load64(mat);
        sc_v(dstmat,rgb&65535,(rgb>>16)&65535,rgb>>32);sc_words(dstmat+24,mat+8,24);
        let e=load64(mat+24);
        if e {sc_v(dstmat+56,((rgb&65535)*e)>>12,(((rgb>>16)&65535)*e)>>12,((rgb>>32)*e)>>12);}
        i=i+1;
    }
    scene_drop(w);h_reset(mark);return a;
}
fn ship_mesh() {
    let a=ship_asset();let n=asset_count(a);let mark=h_mark();let attrs=h_take(128*n);let i=0;
    while i<n {
        sc_words(attrs+i*128,asset_normal(a,i,0),72);
        sc_words(attrs+i*128+72,asset_uv(a,i,0),48);i=i+1;
    }
    let mesh=path_mesh(asset_triangles(a),n,attrs);h_assert(mesh,"courier geometry");
    h_reset(mark);asset_free(a);return mesh;
}
fn ship_place(w,mesh,x,y,z,rx,ry,rz,size) {
    let o=scene_instance(w,mesh,0,mm(x),mm(y),mm(z),mm(size));
    h_assert(o,"spacecraft instance");scene_rotate(o,rx,ry,rz);return o;
}
fn ship_exhaust(w,o,length) {
    let sign= -1;
    while sign<=1 {
        let scale=load64(o+136);
        let x= -1950*scale/1000;let z=806*sign*scale/1000;
        let a=load64(o+40)+sc_axis(o+64,x,0,z);
        let b=load64(o+48)+sc_axis(o+72,x,0,z);
        let c=load64(o+56)+sc_axis(o+80,x,0,z);
        let d= -length*scale/1000;
        scene_jet(w,a,b,c,(d*load64(o+64))>>16,(d*load64(o+72))>>16,(d*load64(o+80))>>16,scale*11/100,sc_rgb(470,1820,4030));
        sign=sign+2;
    }
    return 0;
}

// Parameterise the two triangles of the upper skin. Each detail follows
// the swept chord and the crease across the diagonal of the actual loft.
fn ship_skin(p,u,v,side,lift) {
    let x=1000;let y=4;let z=220;
    if u>=v {
        x=x+(-2060*u-400*v)/1000;y=y+(231*u+35*v)/1000;z=z+(1830*u+10*v)/1000;
    }else {
        x=x+(-1680*v-780*u)/1000;y=y+(116*v+150*u)/1000;z=z+(90*v+1750*u)/1000;
    }
    return sc_v(p,mm(x),mm(y+lift),mm(z*side));
}
fn ship_inlay(dst,p,side,u0,v0,u1,v1,lift,mat) {
    ship_skin(p,u0,v0,side,lift);ship_skin(p+24,u0,v1,side,lift);
    ship_skin(p+48,u1,v1,side,lift);ship_skin(p+72,u1,v0,side,lift);
    dst=ship_tri(dst,p,p+24,p+48,mat);return ship_tri(dst,p,p+48,p+72,mat);
}
fn ship_skin_detail(dst,p,side) {
    // Refractory leading edge and the staggered access covers above each
    // actuator. The high-contrast shapes must still read in silhouette.
    dst=ship_inlay(dst,p,side,140,0,998,34,6,2);
    dst=ship_inlay(dst,p,side,516,34,983,43,9,5);
    dst=ship_inlay(dst,p,side,531,54,670,77,8,8);
    dst=ship_inlay(dst,p,side,365,809,973,998,9,10);
    let i=0;
    while i<5 {
        let u=384+i*117;
        dst=ship_inlay(dst,p,side,u,826,u+102,981,16,12);
        dst=ship_inlay(dst,p,side,u,826,u+18,981,19,3);
        i=i+1;
    }
    dst=ship_inlay(dst,p,side,479,278,660,686,15,2);
    dst=ship_inlay(dst,p,side,498,300,645,675,22,10);
    i=0;
    while i<8 {
        dst=ship_inlay(dst,p,side,506,325+i*41,637,341+i*41,26,12);
        i=i+1;
    }
    dst=ship_inlay(dst,p,side,686,208,705,528,9,2);
    dst=ship_inlay(dst,p,side,691,195,697,402,12,6);
    dst=ship_inlay(dst,p,side,937,24,983,975,20,2);
    dst=ship_inlay(dst,p,side,944,83,959,624,32,8);
    // White double chevron on the orange stripe.
    i=0;while i<2 {
        let u=778+i*53;
        ship_skin(p,u,260,side,15);ship_skin(p+24,u+25,260,side,15);
        ship_skin(p+48,u+55,430,side,15);ship_skin(p+72,u+30,430,side,15);
        dst=ship_tri(dst,p,p+24,p+48,11);dst=ship_tri(dst,p,p+48,p+72,11);
        ship_skin(p,u,600,side,15);ship_skin(p+24,u+25,600,side,15);
        dst=ship_tri(dst,p,p+24,p+48,11);dst=ship_tri(dst,p,p+48,p+72,11);
        i=i+1;
    }
    return dst;
}
fn ship_rudder_section(p,side,t) {
    let x= -645-t*812/1000;let back= -1540-t*280/1000;let y=150+t*452/1000;
    let z=side*(505+t*242/1000);let r=49-(t*32/1000);
    sc_v(p,mm(x),mm(y),mm(z));sc_v(p+24,mm(x-81),mm(y),mm(z+r));
    sc_v(p+48,mm(back),mm(y),mm(z));sc_v(p+72,mm(x-81),mm(y),mm(z-r));return p;
}
fn ship_rudder(dst,p,side) {
    let q=p+96;
    ship_rudder_section(p,side,0);ship_rudder_section(q,side,266);
    dst=ship_loft(dst,p,q,4,10);
    ship_rudder_section(p,side,775);dst=ship_loft(dst,q,p,4,11);
    ship_rudder_section(q,side,862);dst=ship_loft(dst,p,q,4,8);
    ship_rudder_section(p,side,970);dst=ship_loft(dst,q,p,4,2);
    ship_rudder_section(q,side,1000);dst=ship_loft(dst,p,q,4,5);
    dst=ship_tri(dst,q,q+24,q+48,6);return ship_tri(dst,q,q+48,q+72,6);
}
fn ship_nozzle(dst,p,z) {
    let i=0;
    while i<24 {
        let a=i*6283185/24;
        let j=0;
        while j<2 {
            let b=a+j*123000;let c=sc_cos(b);let s=sc_sin(b);
            let u=p+j*96;
            sc_v(u,mm(-1510),c*228/1000,mm(z)+s*197/1000);
            sc_v(u+24,mm(-1580),c*256/1000,mm(z)+s*220/1000);
            sc_v(u+48,mm(-1809),c*228/1000,mm(z)+s*197/1000);
            sc_v(u+72,mm(-1866),c*207/1000,mm(z)+s*175/1000);
            j=j+1;
        }
        let m=12;if i%3==0 {m=5;}
        dst=ship_loft(dst,p,p+96,4,m);
        dst=ship_tri(dst,p,p+24,p+48,2);dst=ship_tri(dst,p+96,p+120,p+144,2);
        i=i+1;
    }
    return dst;
}
fn ship_canopy(dst,p) {
    let q=p+576;let i=0;
    while i<3 {
        let x= -296+i*365;
        // Narrow titanium hoops, partially buried in the glass.
        let k=(x-300)*65536/800;
        let factor=sc_length(k,0,0);
        let r=f64_to_i64_nearest(f64_sqrt(f64_from_i64(4294967296-factor*factor)));
        ship_section(p,x,206,(0),240*r>>16,297*r>>16);
        ship_section(q,x+18,206,0,242*r>>16,298*r>>16);
        dst=ship_loft(dst,p,q,24,5);i=i+1;
    }
    return dst;
}
