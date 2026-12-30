// The house is modelled in millimetres. Y is up, the cooker sits against
// the Z=0 wall, and the casement looks out towards negative X.
import "engine";

// The builder only keeps material IDs while furnishing one room. Poses for
// the moving parts live with the individual scene, in kitchen_build().
global ki_failed=0;
global ki_oak=0;
global ki_walnut=0;
global ki_paint=0;
global ki_plaster=0;
global ki_stone=0;
global ki_glaze=0;
global ki_iron=0;
global ki_enamel=0;
global ki_brass=0;
global ki_copper=0;
global ki_pottery=0;
global ki_cream=0;
global ki_trim=0;
global ki_linen=0;
global ki_cloth=0;
global ki_tile=0;

fn ki_add(e,g,mesh,mat,x,y,z) {
    if !mesh || !mat {ki_failed=1;return 0;}
    let id=engine_add(e,g,mesh,mat);
    if !id || !engine_position(e,id,x,y,z) {ki_failed=1;}
    return id;
}
fn ki_group(e,g,x,y,z,yaw) {
    let n=engine_group(e,g);
    if !n || !engine_position(e,n,x,y,z) || !engine_rotation(e,n,0,yaw,0) {ki_failed=1;}
    return n;
}
fn ki_rotate(e,n,x,y,z) {
    if !engine_rotation(e,n,x,y,z) {ki_failed=1;}
    return n;
}
fn ki_tint(e,n,colour) {
    if !engine_tint(e,n,colour) {ki_failed=1;}
    return n;
}
fn ki_box(e,g,m,x,y,z,w,h,d,r) {
    let steps=1;if r>=5 {steps=3;}
    return ki_add(e,g,engine_rounded_box(e,w,h,d,r,steps),m,x,y,z);
}
fn ki_disc(e,g,m,x,y,z,r,h,bevel) {
    let seg=24;if r>25 {seg=48;}if r>=95 {seg=80;}
    return ki_add(e,g,engine_drum(e,r,0,h,bevel,seg),m,x,y,z);
}
fn ki_ring(e,g,m,x,y,z,r,tube) {
    let seg=32;if r>25 {seg=56;}if r>=95 {seg=96;}
    return ki_add(e,g,engine_torus(e,r,tube,seg,10),m,x,y,z);
}
fn ki_ball(e,g,m,x,y,z,r) {
    let seg=16;if r>12 {seg=32;}
    return ki_add(e,g,engine_sphere(e,r,seg),m,x,y,z);
}
// A turned profile always walks up the exterior, then back down the cavity.
fn ki_profile() {
    let p=engine_buffer(1024);
    if !p {ki_failed=1;}return p;
}
fn ki_pt(p,r,y) {
    if !p || load64(p)>=63 {ki_failed=1;return 0;}
    let i=load64(p);
    store64(p+8+16*i,r);store64(p+16+16*i,y);store64(p,i+1);return 1;
}
fn ki_turn(e,p,steps) {
    if !p {return 0;}
    let mesh=engine_smooth_lathe(e,p+8,load64(p),steps);
    engine_buffer_free(p,1024);return mesh;
}

fn ki_hash(x,y) {
    let z=(x*92837111+y*689287499+34561)&0x7fffffff;
    z=((z^(z>>13))*1103515245)&0x7fffffff;
    return (z^(z>>16))&1023;
}
fn ki_blend(a,b,t) {return a+(b-a)*t/1024;}
fn ki_fade(t) {return t*t*(3072-2*t)/1048576;}
fn ki_noise(x,y) {
    let i=x>>10;let j=y>>10;let u=ki_fade(x&1023);let v=ki_fade(y&1023);
    return ki_blend(ki_blend(ki_hash(i,j),ki_hash(i+1,j),u),
                    ki_blend(ki_hash(i,j+1),ki_hash(i+1,j+1),u),v)-512;
}
fn ki_fbm(x,y) {
    return ki_noise(x,y)+ki_noise(2*x,2*y)/2+ki_noise(4*x,4*y)/4+
        ki_noise(8*x,8*y)/8+ki_noise(16*x,16*y)/16;
}
fn ki_rgb(p,a,b,t) {
    t=render__limit(t,0,1024);
    store8(p,ki_blend(a>>16,b>>16,t));
    store8(p+1,ki_blend((a>>8)&255,(b>>8)&255,t));
    store8(p+2,ki_blend(a&255,b&255,t));store8(p+3,255);return 1;
}
// Quarter sawn and cathedral grain alternate across the width of the
// board. Deflect the fibres with the growth rings before adding pores.
fn ki_fibre(x,y) {
    let warp=ki_noise(x*23,y*7)+ki_noise(x*38,y*17)/5;
    let u=x*1024+warp*17+ki_noise(x*94,y*37);
    let wave=fixed3_sin((u*34+ki_noise(x*31,y*5)*742)%360000)/1000;
    let summer=render__limit(wave-610,0,390);
    let narrow=ki_noise(u/2,y*34);let grain=ki_noise(u,y*73);
    let pore=render__limit(grain-245,0,280);
    return 650+ki_noise(u/26,y*6)/3+ki_noise(u/7,y*13)/4+narrow/3+grain/8-
        summer/2-pore+(ki_hash(x,y)-512)/9;
}
// Deflect the grain around a pair of small knots on individual planks.
fn ki_quartered(x,y) {
    let a=x-134;let b=(y-274)*2/3;
    if y>487 {a=x-361;b=(y-775)*3/4;}
    let r2=a*a+b*b;
    let err=ki_noise(x*52,y*21);
    let r=fixed3_root(r2*10000)+err*2/3;
    let dx=a*10300/(r2+2350);
    let t=ki_fibre(x+dx,y);
    let ring=fixed3_sin(r*24)/12300;
    let shade=ki_fade(render__limit(1280-r/10,0,1024));
    let dark=ki_blend(t,412+ring+err/4,shade);
    return dark-en_max(0,304-render__abs(r)/6);
}
// Generate both the pigment and its very small height variations, so
// light grazes the same features even when an object moves.
fn ki_map(e,kind,w,h,rgb,rough,coat,emission) {
    let mem=engine_buffer(w*h*5);if !mem {ki_failed=1;return 0;}
    let relief=mem+4*w*h;let y=0;
    while y<h {
        let x=0;
        while x<w {
            let i=y*w+x;let p=mem+i*4;let speck=ki_hash(x,y)-512;let height=128;
            if kind==0 || kind==6 {
                let t=0;if kind==6 {t=ki_quartered(x,y);}else {t=ki_fibre(x,y);}
                ki_rgb(p,0x52260f,0xffdb9c,t);height=128+t/26;
            }else if kind==7 {
                let t=ki_noise(x*31,y*5)+ki_noise(x*245,y*27)/2;
                ki_rgb(p,0xd1dad0,0xffffff,761+t/3+speck/12);
                height=128+t/49+speck/93;
            }else if kind==1 {
                let a=ki_fbm(x*24,y*24);let b=ki_fbm(x*98+70000,y*98);
                ki_rgb(p,0xbfb8ab,0xfffdf6,670+a/4+b/9+speck/12);
                height=128+b/55+speck/82;
            }else if kind==2 {
                let a=ki_fbm(x*7,y*7);
                let b=ki_fbm(x*23+a*3,y*20+a*3);
                let vein=render__limit(40-render__abs(b+a/2+110),0,40);
                ki_rgb(p,0x8c8275,0xfffcf4,790+a/6+b/9-vein*8+speck/9);
                height=128+speck/160;
            }else if kind==3 || kind==4 {
                let warp=ki_hash(x,431)-512;let weft=ki_hash(y,137)-512;
                let t=755+speck/5+warp/7+weft/6-85*((x+y)&1);
                height=128+speck/69+warp/62+weft/63+5*((x+y)&1);
                let u=en_min(x,w-1-x);
                if kind==4 && ((u>10 && u<14) || (u>16 && u<27) || (u>30 && u<33)) {
                    ki_rgb(p,0x122637,0x628685,t);
                }else {
                    if u<4 || (u>=8 && u<10) || y<5 || (y>h-27 && y<h-23) {t=t-270;height=height-9;}
                    ki_rgb(p,0xbda280,0xfff9e9,t);
                }
            }else {
                // Uneven glaze and pooled colour at the tile edges.
                let a=ki_fbm(x*37,y*37);let b=ki_noise(x*170,y*170);
                let edge=en_min(en_min(x,w-1-x),en_min(y,h-1-y));
                ki_rgb(p,0xb9c1b0,0xfff8ea,750+a/3+b/16+speck/18-en_max(0,7-edge)*38);
                height=128+a/12+b/42+speck/256-en_max(0,6-edge)*9;
            }
            store8(relief+i,render__limit(height,0,255));x=x+1;
        }
        y=y+1;
    }
    let tex=engine_texture(e,mem,w,h);let i=0;
    while i<w*h {
        let px=relief+i;let out=mem+4*i;
        let dx=load8(px-(i%w>0))-load8(px+(i%w<w-1));
        let dy=load8(px-(i>=w)*w)-load8(px+(i<w*(h-1))*w);
        store8(out,128+dx/2);store8(out+1,128+dy/2);store8(out+2,255);store8(out+3,255);
        i=i+1;
    }
    let normal=engine_texture(e,mem,w,h);engine_buffer_free(mem,w*h*5);
    if !tex || !normal {ki_failed=1;return 0;}
    return engine_maps(e,engine_pbr(e,rgb,0,rough,coat,emission,tex),normal,0);
}
fn ki_materials(e) {
    ki_oak=ki_map(e,0,512,1024,0xffeee0,535,42,0);
    ki_walnut=ki_map(e,0,256,512,0xb27850,512,86,0);
    ki_plaster=ki_map(e,1,512,512,0xfff1de,940,0,0);
    ki_stone=ki_map(e,2,512,512,0xf5ebda,410,85,0);
    ki_linen=engine_translucency(e,ki_map(e,3,384,640,0xfff7e5,922,0,0),430);
    ki_cloth=ki_map(e,4,256,512,0xfff5ec,890,0,0);
    ki_tile=ki_map(e,5,128,128,0xf6f5f2,340,270,0);
    ki_paint=ki_map(e,7,256,256,0x6a8076,536,99,0);
    ki_iron=engine_pbr(e,0x302e29,660,465,0,0,0);
    ki_enamel=engine_pbr(e,0x203535,280,345,430,0,0);
    ki_brass=engine_brush(e,engine_pbr(e,0xf1ad5d,895,320,40,0,0),315);
    ki_copper=engine_pbr(e,0xd67945,915,295,60,0,0);
    ki_cream=engine_pbr(e,0xfaf0df,0,281,510,0,0);
    ki_pottery=engine_pbr(e,0xb46643,0,785,0,0,0);
    ki_glaze=engine_pbr(e,0x497374,0,325,360,0,0);
    ki_trim=engine_pbr(e,0xe9dbbe,0,522,62,0,0);
    return !ki_failed;
}
