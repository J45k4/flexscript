// Quay's first-person props. Local +Y is up, -Z is forward. The camera
// owns one moving mount, two interchangeable silhouettes and a pair of arms.
import "engine";

global qg_scene=0;
global qg_ok=0;
global qg_mount=0;
global qg_ak=0;
global qg_m4=0;
global qg_banana=0;
global qg_boxmag=0;
global qg_hand=0;
global qg_flame=0;
global qg_iron=0;
global qg_edge=0;
global qg_dark=0;
global qg_rubber=0;
global qg_oak=0;
global qg_sand=0;
global qg_brass=0;
global qg_signal=0;
global qg_last_weapon= -1;
global qg_last_reload= -1;

fn qg_group(p,x,y,z) {
    let id=engine_group(qg_scene,p);
    if !id || !engine_position(qg_scene,id,x,y,z) {qg_ok=0;}
    return id;
}
fn qg_part(p,mesh,mat,x,y,z) {
    let id=engine_add(qg_scene,p,mesh,mat);
    if !mesh || !mat || !id || !engine_position(qg_scene,id,x,y,z) ||
       !engine_flags(qg_scene,id,ENGINE_NO_SHADOW) {qg_ok=0;}
    return id;
}
fn qg_turn(id,x,y,z) {
    if !engine_rotation(qg_scene,id,x,y,z) {qg_ok=0;}return id;
}
fn qg_block(p,x,y,z,w,h,d,r,mat) {
    let mesh=engine_rounded_box(qg_scene,w,h,d,r,1);
    return qg_part(p,mesh,mat,x,y,z);
}
fn qg_pipe(p,y,z,r,hole,length,mat) {
    let cut=length>=2 && r-hole>=2;
    let mesh=engine_drum(qg_scene,r,hole,length,cut,20);
    return qg_turn(qg_part(p,mesh,mat,0,y,z),90000,0,0);
}
fn qg_pin(p,x,y,z,r,mat) {
    let mesh=engine_drum(qg_scene,r,0,2,r>=2,12);
    return qg_turn(qg_part(p,mesh,mat,x,y,z),0,0,90000);
}
// Vary streak lengths, pores and warm varnish colour across the fore-end.
fn qg_wood(e) {
    let pixels=engine_buffer(128*64*4);if !pixels {return 0;}
    let i=0;
    while i<128*64 {
        let u=i%128;let v=i/128;
        let wave=fixed3_sin(v*4000+u*1000)/6+fixed3_sin(u*2900-v*2000)/13;
        let grain=fixed3_sin(u*33000+wave)/56000+fixed3_sin(u*84000+wave)/85000;
        let pore=((i*4729+v*173)^((i*3791)>>4))&15;
        let tone=172+grain+pore;let px=pixels+4*i;
        store8(px,tone);store8(px+1,tone*58/100-20);store8(px+2,tone*32/100-24);store8(px+3,255);
        i=i+1;
    }
    let texture=engine_texture(e,pixels,128,64);engine_buffer_free(pixels,128*64*4);
    if !texture {return 0;}
    return engine_pbr(e,0xffffff,0,510,160,40,texture);
}
fn qg_fabric(e) {
    let data=engine_buffer(64*64*4);if !data {return 0;}
    let i=0;
    while i<4096 {
        let x=i%64;let y=i/64;
        let a=fixed3_sin(12000*x+6000*y)+fixed3_cos(14000*y-4000*x);
        let b=fixed3_sin(x*37000+y*16000)+fixed3_cos(y*39000-x*24000);
        let tone=191+24*(a+b/2>550000)-27*(a-b/2< -950000)+((i*73^(i>>3))&15);
        let px=data+i*4;store8(px,tone);store8(px+1,tone);store8(px+2,tone);store8(px+3,255);
        i=i+1;
    }
    let weave=engine_texture(e,data,64,64);engine_buffer_free(data,64*64*4);
    if !weave {return 0;}
    return engine_pbr(e,0x596d73,0,915,0,110,weave);
}

// Sweep a rectangular strip around a bend. Ribs and seams use the same
// arc as the main shape, so the highlight stays continuous on a reload.
fn qg_arc(e,width,depth,offset,radius,arc) {
    let buf=engine_buffer(8*4*6*32);if !buf {return 0;}
    let i=0;
    while i<8*4*6 {
        let edge=i%6;let side=i/6%4;
        let corner=(side+(edge==1 || edge==2 || edge==4))%4;
        let level=i/24+(edge==2 || edge==4 || edge==5);
        let s=fixed3_sin(arc*level/8);let c=fixed3_cos(arc*level/8);
        let x=width*(1-2*(corner>=2));
        let r=radius+offset+depth*(1-2*(corner==1 || corner==2));
        let nx=(side==0)-(side==2);let nz=(side==3)-(side==1);
        engine_vertex(buf,i,x,-r*s/1000000,r*c/1000000-radius,
                      nx*1000,-nz*s/1000,nz*c/1000,corner*333,level*125);
        i=i+1;
    }
    let mesh=engine_mesh(e,buf,i);engine_buffer_free(buf,i*32);return mesh;
}
fn qg_magazine(e,p,curved) {
    let m=qg_group(p,0,-12,-30);
    let radius=230;let arc=13000;let mat=qg_rubber;
    if curved {radius=81;arc=43500;mat=qg_iron;}
    qg_part(m,qg_arc(e,8,13,0,radius,arc),mat,0,0,0);
    let i= -1;
    while i<=1 {
        qg_part(m,qg_arc(e,9,1,7*i,radius,arc),qg_dark,0,0,0);i=i+1;
    }
    let y= -radius*fixed3_sin(arc)/1000000;let z=radius*fixed3_cos(arc)/1000000-radius;
    qg_turn(qg_block(m,0,y,z,20,6,30,1,qg_dark),arc,0,0);
    qg_turn(qg_block(m,0,y+3,z+1,19,3,28,1,qg_edge),arc,0,0);
    qg_block(m,0,0,0,19,8,29,1,qg_dark);
    return m;
}
fn qg_frame(p,wood) {
    let grip=qg_rubber;if wood {grip=qg_oak;}
    qg_block(p,0,0,-2,21,24,90,3,qg_iron);
    qg_block(p,0,-11,-4,22,6,83,1,qg_dark);
    qg_turn(qg_block(p,0,-30,17,17,43,19,4,grip),-18000,0,0);
    qg_block(p,0,-18,-12,6,14,3,1,qg_dark);
    qg_block(p,0,-24,-3,6,3,20,1,qg_dark);
    qg_turn(qg_block(p,0,-17,-1,3,9,3,1,qg_edge),-12000,0,0);
    qg_block(p,0,-4,59,19,22,39,4,grip);
    qg_block(p,0,0,43,22,25,6,2,qg_dark);
    qg_pipe(p,0,-127,4,0,65,qg_iron);
    qg_pipe(p,0,-155,6,3,17,qg_dark);
    qg_pipe(p,0,-149,7,0,4,qg_edge);
    let i=0;
    while i<3 {qg_pipe(p,0,-153-i*4,7,3,2,qg_iron);i=i+1;}
    return 1;
}
fn qg_walnut(e,p) {
    qg_frame(p,1);qg_banana=qg_magazine(e,p,1);
    qg_pipe(p,8,-2,10,0,87,qg_iron);
    qg_block(p,0,12,39,12,6,6,2,qg_dark);
    let i=0;
    while i<3 {
        qg_pipe(p,8,24-i*15,11,0,3,qg_iron);
        qg_pin(p,-11,-6,-37+i*31,2,qg_edge);
        i=i+1;
    }
    qg_block(p,-11,0,-10,2,6,51,0,qg_dark);
    qg_block(p,-12,0,-12,2,3,39,0,qg_iron);
    qg_block(p,-12,5,21,1,1,11,0,qg_edge);
    qg_block(p,-12,5,29,1,1,3,0,qg_brass);
    qg_block(p,-12,8,26,1,1,9,0,qg_edge);
    qg_pin(p,-12,2,32,3,qg_dark);qg_pin(p,-13,2,32,1,qg_brass);
    qg_block(p,0,-3,-77,23,20,64,5,qg_oak);
    qg_block(p,0,8,-77,17,12,55,4,qg_oak);
    qg_block(p,0,4,-78,21,4,54,1,qg_dark);
    i=0;
    while i<5 {qg_block(p,0,5,-58-i*9,22,4,4,1,qg_oak);i=i+1;}
    qg_block(p,0,1,-107,24,24,6,2,qg_iron);
    qg_block(p,0,2,-47,24,28,6,2,qg_dark);
    qg_pipe(p,9,-115,5,0,18,qg_dark);
    qg_turn(qg_block(p,0,6,-125,9,17,8,1,qg_iron),-35000,0,0);
    qg_block(p,0,10,-139,6,18,8,2,qg_dark);
    qg_pipe(p,22,-139,7,5,6,qg_iron);
    qg_block(p,0,19,-139,2,7,2,0,qg_dark);
    qg_block(p,0,22,-139,2,2,2,0,qg_signal);
    qg_block(p,0,16,-38,13,7,24,1,qg_dark);
    qg_block(p,0,20,-28,16,3,5,1,qg_iron);
    i= -1;
    while i<=1 {
        qg_block(p,i*6,22,-28,5,5,4,1,qg_iron);
        qg_block(p,i*5,22,-25,2,2,1,0,qg_brass);
        i=i+2;
    }
    return 1;
}
fn qg_carbine(e,p) {
    qg_frame(p,0);qg_boxmag=qg_magazine(e,p,0);
    qg_block(p,0,9,-3,23,15,85,4,qg_dark);
    qg_block(p,0,-12,-30,23,14,34,2,qg_sand);
    qg_block(p,0,8,-70,17,14,67,3,qg_dark);
    qg_block(p,0,1,-78,22,22,65,5,qg_sand);
    qg_block(p,0,1,-47,26,26,7,3,qg_dark);
    qg_block(p,0,1,-111,24,24,8,2,qg_iron);
    let i=0;
    while i<10 {
        qg_block(p,0,1,-54-i*6,24,24,3,1,qg_sand);
        qg_block(p,0,8,-54-i*6,25,4,3,1,qg_dark);i=i+1;
    }
    qg_block(p,0,16,-34,11,4,143,1,qg_iron);
    i=0;
    while i<24 {qg_block(p,0,18,35-i*6,13,3,4,1,qg_dark);i=i+1;}
    qg_block(p,0,16,34,31,5,7,2,qg_dark);
    qg_block(p,0,20,-8,24,6,40,2,qg_sand);
    qg_block(p,0,24,-8,21,6,27,2,qg_dark);
    // Open sight with a stepped shell, recessed blue glass and luminous pip.
    qg_pipe(p,35,-8,14,10,26,qg_iron);
    qg_pipe(p,35,-20,15,10,6,qg_dark);
    qg_pipe(p,35,4,15,10,6,qg_dark);
    qg_pipe(p,35,7,13,11,2,qg_edge);
    qg_pipe(p,35,-15,10,0,1,engine_surface(e,0x31798c,54,0,250,650));
    qg_pipe(p,35,-13,1,0,1,engine_pbr(e,0xf53c0a,0,900,0,4000,0));
    qg_block(p,0,49,-7,11,4,12,1,qg_dark);
    qg_pin(p,-14,35,-9,7,qg_dark);qg_pin(p,-16,35,-9,5,qg_iron);
    qg_block(p,-17,35,-9,1,1,6,0,qg_edge);
    qg_block(p,-12,6,-3,2,9,38,0,qg_sand);
    qg_block(p,-13,6,-3,2,5,30,0,qg_dark);
    qg_block(p,-14,6,8,1,3,5,0,qg_brass);
    qg_block(p,-14,6,-1,1,1,9,0,qg_edge);
    qg_pin(p,-12,-4,25,3,qg_edge);qg_pin(p,-12,-2,-27,2,qg_dark);
    qg_turn(qg_block(p,-14,-4,17,4,4,15,1,qg_iron),20000,0,0);
    qg_block(p,0,6,-118,9,14,7,1,qg_dark);
    qg_turn(qg_block(p,0,14,-122,5,20,5,1,qg_iron),-27000,0,0);
    qg_block(p,0,12,-128,5,21,5,1,qg_iron);
    qg_block(p,0,22,-127,10,4,5,1,qg_dark);
    qg_block(p,0,25,-127,2,5,2,0,qg_dark);
    return 1;
}
fn qg_arm(e,g,right,jacket) {
    let cuff=engine_pbr(e,0x293941,0,930,0,95,0);
    let leather=engine_pbr(e,0x28272a,0,820,0,100,0);
    let pad=engine_pbr(e,0x51483c,0,735,0,80,0);
    let seam=engine_pbr(e,0x907857,0,840,0,60,0);
    // The wrist and sleeve move with the palm when changing magazines.
    let sleeve=qg_group(g,0,-18,5);
    if right {qg_turn(sleeve,-29000,0,33000);}
    else {qg_turn(sleeve,-37500,0,-40000);}
    qg_block(sleeve,0,-75,0,49,102,46,12,jacket);
    qg_part(sleeve,engine_drum(e,26,0,14,3,18),cuff,0,-36,0);
    qg_part(sleeve,engine_drum(e,24,0,16,2,18),jacket,0,-23,0);
    qg_part(sleeve,engine_drum(e,24,0,3,1,18),cuff,0,-19,0);
    qg_block(sleeve,0,-9,0,39,13,38,5,leather);
    qg_block(sleeve,0,-4,0,38,4,37,1,pad);
    qg_block(sleeve,0,-11,19,21,10,4,1,cuff);
    qg_block(sleeve,0,-11,21,14,4,1,0,qg_brass);
    qg_block(sleeve,-17,-9,16,7,9,7,1,pad);
    qg_block(g,0,-4,0,24,34,33,8,leather);
    qg_block(g,0,-7,15,20,20,5,2,pad);
    qg_block(g,0,-10,18,10,2,1,0,seam);
    let i=0;
    while i<4 {
        if right {
            qg_block(g,-11,6-i*7,-8,26,8,12,3,leather);
            qg_block(g,-22,6-i*7,-3,9,7,12,3,pad);
        }else {
            qg_block(g,13,-8,12-i*8,32,12,9,4,leather);
            qg_block(g,28,-1,12-i*8,11,18,9,4,pad);
            qg_block(g,-9,1,12-i*8,9,15,8,3,pad);
        }
        i=i+1;
    }
    if right {qg_turn(qg_block(g,-10,8,10,25,10,11,4,pad),0,0,19000);}
    else {
        qg_turn(qg_block(g,-1,11,3,13,15,31,5,pad),26000,0,0);
        qg_turn(qg_block(g,0,18,-9,12,12,16,5,leather),26000,0,0);
        qg_turn(qg_block(g,-8,11,3,2,6,19,0,seam),26000,0,0);
    }
    return 1;
}
fn qg_flash(e) {
    let hot=engine_pbr(e,0xffdb74,0,900,0,6300,0);
    let fire=engine_pbr(e,0xff6a11,0,900,0,3400,0);
    let p=qg_group(qg_mount,0,0,-167);
    qg_part(p,engine_sphere(e,9,12),hot,0,0,-4);
    let profile=engine_buffer(48);if !profile {qg_ok=0;return 0;}
    store64(profile,0);store64(profile+8,0);
    store64(profile+16,5);store64(profile+24,6);
    store64(profile+32,0);store64(profile+40,26);
    let ray=engine_lathe(e,profile,3,6);engine_buffer_free(profile,48);
    let i=0;
    while i<7 {
        let arm=qg_group(p,0,0,-3);qg_turn(arm,0,0,360000*i/7);
        let spoke=qg_turn(qg_part(arm,ray,fire,0,0,0),-30000,0,0);
        engine_scale(e,spoke,720+(i*317)%560);
        let core=qg_turn(qg_part(arm,ray,hot,0,1,2),-30000,0,0);
        engine_scale(e,core,590+(i*179)%280);
        i=i+1;
    }
    return p;
}
fn quay_guns(e,eye) {
    qg_scene=e;qg_ok=1;
    qg_last_weapon= -1;qg_last_reload= -1;
    qg_iron=engine_pbr(e,0x424952,655,420,70,55,0);
    qg_edge=engine_pbr(e,0x82919c,700,390,150,45,0);
    qg_dark=engine_pbr(e,0x202831,490,485,80,70,0);
    qg_rubber=engine_pbr(e,0x2d333b,75,825,0,85,0);
    qg_sand=engine_pbr(e,0xb38e5d,100,660,0,70,0);
    qg_brass=engine_pbr(e,0xf0af45,480,455,60,190,0);
    qg_signal=engine_pbr(e,0xff7c14,0,850,0,1450,0);
    qg_oak=qg_wood(e);
    qg_mount=qg_group(eye,0,0,0);
    qg_ak=qg_group(qg_mount,0,0,0);qg_m4=qg_group(qg_mount,0,0,0);
    qg_walnut(e,qg_ak);qg_carbine(e,qg_m4);
    qg_hand=qg_group(qg_mount,0,0,0);
    let fabric=qg_fabric(e);
    qg_arm(e,qg_hand,0,fabric);qg_arm(e,qg_group(qg_mount,12,-27,17),1,fabric);
    qg_flame=qg_flash(e);
    return qg_ok && quay_weapon_pose(e,0,0,0,0,0,0);
}
fn quay_weapon_visible(e,visible) {
    if e!=qg_scene || !qg_ok {return 0;}
    return engine_flags(e,qg_mount,ENGINE_HIDDEN*(!visible));
}
// A millimetre at this distance spans several pixels. Carry the remainder
// through the viewmodel hierarchy instead of snapping each piece separately.
fn qg_place(e,id,x,y,z) {
    let a=(x+500-1000*(x<0))/1000;
    let b=(y+500-1000*(y<0))/1000;
    let c=(z+500-1000*(z<0))/1000;
    return engine_position(e,id,a,b,c) && engine_submm_offset(e,id,x-a*1000,y-b*1000,z-c*1000);
}
fn qg_ease(t,start,length) {
    let u=render__limit((t-start)*1000/length,0,1000);
    return u*u*(3000-2*u)/1000000;
}
fn quay_weapon_pose(e,weapon,kick,reload,bob,aim,flash) {
    if e!=qg_scene || !qg_ok || weapon<0 || weapon>1 {return 0;}
    engine_flags(e,qg_flame,ENGINE_HIDDEN*(!flash));
    // Ease to a stop before changing direction at the grip and magazine well.
    let phase=reload;if phase>500 {phase=1000-phase;}
    let tilt=qg_ease(phase,0,440);
    if weapon!=qg_last_weapon || reload!=qg_last_reload {
        engine_flags(e,qg_ak,ENGINE_HIDDEN*weapon);engine_flags(e,qg_m4,ENGINE_HIDDEN*(1-weapon));
        let grab=qg_ease(phase,35,200);let drop=qg_ease(phase,220,280);
        let mag=qg_banana;if weapon {mag=qg_boxmag;}
        if !qg_place(e,mag,0,-12000-drop*55,-30000-drop*9) ||
           !qg_place(e,qg_hand,-17000,-12000-grab*24-drop*55,-78000+grab*49-drop*9) {return 0;}
        qg_turn(qg_hand,0,0,-24*grab);
        qg_last_weapon=weapon;qg_last_reload=reload;
    }
    let hip=1000-aim;
    let sway=fixed3_sin(bob)*hip/400000;
    let bounce=fixed3_sin(bob*2)*hip/500000;
    let x=68*hip+sway-20*tilt;
    let y= -46000+(24-weapon*13)*aim+bounce+10*tilt+kick*4;
    let z= -122000-aim*8+kick*11-tilt*13;
    if !qg_place(e,qg_mount,x,y,z) {return 0;}
    qg_turn(qg_mount,hip*4+kick*6+tilt*5,hip*11+tilt*16,-hip*6-tilt*54+kick*2);
    return qg_ok;
}
