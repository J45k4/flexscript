// Laituri 09 dock patrol. Local -Z is forward, and the ground is Y=0.
import "engine";

global qc_rigs=0;
global qc_parts=0;
global qc_mesh_count=0;
global qc_error=0;
global qc_rubber=0;
global qc_navy=0;
global qc_plate=0;
global qc_steel=0;
global qc_coral=0;
global qc_white=0;
global qc_light=0;
global qc_hot=0;

// Reuse the same bevelled meshes on both sides and on every patrol unit.
fn qc_box(e,parent,mat,x,y,z,w,h,d,r) {
    let key=w+(h<<12)+(d<<24)+(r<<36);
    let p=qc_parts;let end=p+16*qc_mesh_count;
    while p<end && load64(p)!=key {p=p+16;}
    if p==end {
        if qc_mesh_count>=128 {qc_error=1;return 0;}
        store64(p,key);store64(p+8,engine_rounded_box(e,w,h,d,r,1));
        qc_mesh_count=qc_mesh_count+1;
    }
    let id=engine_add(e,parent,load64(p+8),mat);
    if !id || !engine_position(e,id,x,y,z) {qc_error=1;}
    return id;
}
fn qc_joint(e,parent,p,x,y,z) {
    let id=engine_group(e,parent);store64(p,id);
    if !id || !engine_position(e,id,x,y,z) {qc_error=1;}
    return id;
}

fn qc_leg(e,hip,p,s,paint) {
    let thigh=qc_joint(e,hip,p,s*122,0,0);
    qc_box(e,thigh,qc_navy,0,-203,0,197,404,217,58);
    qc_box(e,thigh,qc_plate,0,-205,-74,180,221,104,34);
    qc_box(e,thigh,qc_rubber,0,-252,0,203,51,238,17);
    qc_box(e,thigh,qc_navy,s*99,-212,3,68,176,154,25);
    qc_box(e,thigh,qc_steel,s*134,-176,3,10,26,96,0);
    let shin=qc_joint(e,thigh,p+8,0,-388,0);
    qc_box(e,shin,qc_navy,0,-144,0,170,365,180,48);
    qc_box(e,shin,qc_rubber,0,-20,-62,188,153,151,41);
    qc_box(e,shin,qc_plate,0,-17,-117,166,135,74,27);
    store64(paint,qc_box(e,shin,qc_coral,0,-6,-155,96,23,9,0));
    qc_box(e,shin,qc_plate,0,-207,-59,148,192,109,24);
    let foot=qc_joint(e,shin,p+16,0,-337,0);
    qc_box(e,foot,qc_rubber,0,15,2,190,157,211,38);
    qc_box(e,foot,qc_navy,0,-33,-56,199,119,311,40);
    qc_box(e,foot,qc_rubber,0,-92,-56,205,46,325,15);
    qc_box(e,foot,qc_plate,0,-36,-192,173,60,55,18);
    return 1;
}

fn qc_helmet(e,body,p,index,paint) {
    let head=qc_joint(e,body,p,0,781,-55);
    qc_box(e,head,qc_rubber,0,-33,0,282,260,286,72);
    qc_box(e,head,qc_plate,0,81,4,345,183,352,76);
    store64(paint,qc_box(e,head,qc_coral,0,104,1,80,150,360,35));
    qc_box(e,head,qc_navy,0,43,-92,355,56,238,22);
    qc_box(e,head,qc_rubber,0,-9,-124,306,96,113,36);
    store64(p+8,qc_box(e,head,qc_light,0,-8,-169,261,40,52,16));
    qc_box(e,head,qc_hot,78,-7,-196,56,26,6,0);
    qc_box(e,head,qc_plate,0,-102,-113,157,133,126,37);
    let i=0;
    while i<3 {qc_box(e,head,qc_rubber,0,-73-i*28,-179,98-i*14,14,9,0);i=i+1;}
    let s= -1;
    while s<=1 {
        qc_box(e,head,qc_navy,s*157,-11,11,69,173,136,30);
        store64(paint+12+s*4,qc_box(e,head,qc_coral,s*188,-2,11,22,125,94,10));
        qc_box(e,head,qc_steel,s*102,-105,-114,55,82,74,22);
        s=s+2;
    }
    let side=1-2*(index%2);
    qc_box(e,head,qc_rubber,side*152,84,86,20,189,22,5);
    qc_box(e,head,qc_light,side*152,179,86,21,26,23,4);
    return 1;
}

fn qc_vest(e,hip,body,p,paint) {
    qc_box(e,hip,qc_navy,0,9,0,408,226,250,59);
    qc_box(e,body,qc_navy,0,331,0,437,531,287,82);
    qc_box(e,body,qc_rubber,0,579,0,278,178,236,48);
    store64(paint,qc_box(e,body,qc_plate,0,424,-105,417,295,156,56));
    store64(paint+16,qc_box(e,body,qc_coral,0,499,-180,334,96,25,11));
    qc_box(e,body,qc_white,0,497,-196,137,19,10,0);
    qc_box(e,body,qc_navy,0,385,146,364,378,164,50);
    store64(paint+8,qc_box(e,body,qc_plate,0,411,217,278,256,61,24));
    store64(paint+24,qc_box(e,body,qc_coral,0,458,252,238,62,18,6));
    qc_box(e,body,qc_light,0,385,251,118,22,12,0);
    qc_box(e,hip,qc_rubber,0,87,0,465,99,321,25);
    qc_box(e,hip,qc_steel,0,88,-161,111,84,31,9);
    let s= -1;
    while s<=1 {
        qc_box(e,body,qc_rubber,s*160,414,-164,51,329,72,17);
        qc_box(e,body,qc_navy,s*84,260,-154,147,178,111,22);
        qc_box(e,body,qc_plate,s*84,303,-199,152,79,51,15);
        qc_box(e,body,qc_steel,s*84,277,-225,36,29,8,0);
        qc_box(e,hip,qc_navy,s*223,56,11,104,172,211,19);
        store64(paint+36+s*4,qc_box(e,body,qc_coral,s*277,484,-36,189,195,264,66));
        qc_box(e,body,qc_white,s*277,473,-37,193,35,270,16);
        s=s+2;
    }
    store64(p,qc_box(e,body,qc_coral,0,424,-188,126,42,18,5));
    return 1;
}

// The forearms, hands and muzzle flash move together when the weapon kicks.
fn qc_carbine(e,body,p) {
    let shoulders=qc_joint(e,body,p+16,0,0,0);
    engine_rotation(e,qc_box(e,shoulders,qc_navy,-267,362,-164,161,398,187,45),44000,0,-6000);
    engine_rotation(e,qc_box(e,shoulders,qc_navy,293,359,-83,162,352,178,44),24000,0,6000);
    let gun=qc_joint(e,shoulders,p,153,514,-245);
    engine_rotation(e,qc_box(e,gun,qc_plate,-231,-169,-210,146,151,482,37),21000,-44000,0);
    engine_rotation(e,qc_box(e,gun,qc_plate,89,-201,13,145,163,321,38),37000,35000,0);
    store64(p+24,qc_box(e,gun,qc_rubber,0,-7,11,85,129,223,19));
    qc_box(e,gun,qc_steel,0,0,-189,92,116,319,16);
    let optic=qc_joint(e,gun,p+48,0,0,0);
    qc_box(e,optic,qc_rubber,0,63,-211,72,21,359,5);
    qc_box(e,optic,qc_navy,0,109,-117,68,85,106,17);
    qc_box(e,optic,qc_light,0,113,-171,40,45,7,0);
    engine_rotation(e,qc_box(e,optic,qc_rubber,0,-124,-215,68,175,102,13),11000,0,0);
    let iron=qc_joint(e,gun,p+40,0,0,0);
    engine_rotation(e,qc_box(e,iron,qc_navy,0,-96,-219,72,119,108,14),15000,0,0);
    engine_rotation(e,qc_box(e,iron,qc_navy,0,-183,-261,72,126,108,14),37000,0,0);
    engine_rotation(e,qc_box(e,iron,qc_steel,0,-226,-293,78,28,114,10),37000,0,0);
    qc_box(e,iron,qc_rubber,0,49,-576,25,83,42,8);
    qc_box(e,iron,qc_rubber,0,62,-104,67,43,50,9);
    engine_flags(e,iron,ENGINE_HIDDEN);
    store64(p+32,qc_box(e,gun,qc_rubber,0,0,-411,99,102,193,18));
    let i=0;
    while i<3 {qc_box(e,gun,qc_steel,0,16,-362-i*37,101,28,15,0);i=i+1;}
    qc_box(e,gun,qc_coral,0,0,-488,103,105,30,9);
    qc_box(e,gun,qc_steel,0,0,-572,51,52,175,12);
    qc_box(e,gun,qc_rubber,0,0,-677,78,78,95,24);
    qc_box(e,gun,qc_navy,0,0,-724,43,43,8,0);
    qc_box(e,gun,qc_rubber,19,-102,-77,137,139,145,39);
    qc_box(e,gun,qc_rubber,-35,-81,-388,149,127,148,41);
    let flash=qc_joint(e,gun,p+8,0,0,-774);
    qc_box(e,flash,qc_hot,0,0,-52,94,99,291,39);
    engine_rotation(e,qc_box(e,flash,qc_light,0,0,0,332,42,62,12),0,0,29000);
    engine_rotation(e,qc_box(e,flash,qc_hot,0,0,0,46,371,47,12),0,0,29000);
    return engine_flags(e,flash,ENGINE_HIDDEN);
}

fn quay_crew(e) {
    if !qc_rigs {qc_rigs=engine_buffer(5*256);}
    if !qc_rigs {return 0;}
    qc_parts=engine_buffer(128*16);
    if !qc_parts {return 0;}
    qc_error=0;qc_mesh_count=0;
    qc_rubber=engine_pbr(e,0x141b27,50,830,0,0,0);
    qc_navy=engine_pbr(e,0x293950,110,740,0,0,0);
    qc_plate=engine_pbr(e,0x425974,300,480,100,0,0);
    qc_steel=engine_pbr(e,0x8396a6,530,360,120,0,0);
    qc_coral=engine_pbr(e,0xee4424,170,480,180,90,0);
    qc_white=engine_pbr(e,0xf7deab,50,510,0,0,0);
    qc_light=engine_pbr(e,0xff4811,0,390,0,1800,0);
    qc_hot=engine_pbr(e,0xffda73,0,390,0,2900,0);
    let i=0;
    while i<5 {
        // Per slot: moving joints, weapon parts, last colour/weapon, paint panels.
        let p=qc_rigs+256*i;
        let root=qc_joint(e,0,p,0,0,0);
        let hip=qc_joint(e,root,p+8,0,840,0);
        let body=qc_joint(e,hip,p+16,0,0,0);
        qc_leg(e,hip,p+24,-1,p+240);qc_leg(e,hip,p+48,1,p+248);
        qc_helmet(e,body,p+72,i,p+216);qc_vest(e,hip,body,p+88,p+168);
        if !qc_carbine(e,body,p+96) {qc_error=1;}
        store64(p+152,-1);store64(p+160,-1);
        i=i+1;
    }
    engine_buffer_free(qc_parts,128*16);qc_parts=0;
    return !qc_error;
}

// Bend the knee as the boot swings forward, cancelling pitch at the ankle.
fn qc_step(e,p,stride,bend,lift,tilt) {
    if lift>0 {bend=bend+17*lift;}
    engine_rotation(e,load64(p),24*stride+bend,0,tilt);
    engine_rotation(e,load64(p+8),-2*bend,0,0);
    return engine_rotation(e,load64(p+16),-24*stride+bend,0,0);
}

// A negative tint and weapon restore the original dock patrol kit.
fn qc_outfit(e,p,color,weapon) {
    if color!=load64(p+152) {
        let panel= -1;if color>=0 {panel=((color&0xfefefe)>>1)+0x142032;}
        engine_tint(e,load64(p+168),panel);engine_tint(e,load64(p+176),panel);
        let i=184;
        while i<256 {engine_tint(e,load64(p+i),color);i=i+8;}
        store64(p+152,color);
    }
    if weapon!=load64(p+160) {
        let stock= -1;let grip= -1;
        if weapon==0 {stock=0x9b4725;grip=0xc66831;}
        if weapon==1 {grip=0xc59b63;}
        engine_tint(e,load64(p+120),stock);engine_tint(e,load64(p+128),grip);
        engine_flags(e,load64(p+136),ENGINE_HIDDEN*(weapon!=0));
        engine_flags(e,load64(p+144),ENGINE_HIDDEN*(weapon==0));
        store64(p+160,weapon);
    }
    return 1;
}

fn quay_remote_muzzle(index) {return load64(qc_rigs+index*256+104);}
fn quay_remote(e,index,active,x,z,yaw,pitch,walk,hit,fire,death,crouch,jump,weapon,color) {
    if !qc_rigs || index<0 || index>=5 {return 0;}
    let p=qc_rigs+index*256;let alive=1000-death;
    let root=load64(p);
    if !active {return engine_flags(e,root,ENGINE_HIDDEN);}
    if !engine_flags(e,root,0) || !engine_position(e,root,x,jump*alive/1000,z) ||
       !engine_rotation(e,root,0,yaw,0) {return 0;}
    qc_outfit(e,p,color,weapon);
    crouch=crouch*alive/1000;pitch=pitch*alive/1000;
    let stride=fixed3_sin(walk)*alive/1000000;
    let lift=0;if walk {lift=fixed3_cos(walk)*alive/1000000;}
    stride=stride*(1000-crouch/2)/1000;lift=lift*(1000-crouch)/1000;
    let reach=stride;if reach<0 {reach= -reach;}
    // Let the knees give first. Ease the back onto the floor and lower
    // the carbine across the chest instead of leaving it aimed vertically.
    let settle=death*death*(3000-2*death)/1000000;
    let fall=90*settle;
    let buckle=fixed3_sin(death*180)/1000;
    // Solve the knee angle from the live eye-height drop and 725 mm leg span.
    let drop=535*crouch/1000;let bend=6*reach*(1000-crouch)/1000;
    if drop {bend=bend+fixed3_atan2_mdeg(fixed3_root(drop*(1450-drop)),725-drop);}
    let height=231+(609-drop)*fixed3_cos(fall)/1000000-reach*reach/15000-buckle*60/1000;
    let fold=(12*buckle+4*settle)*alive/1000+6*settle;
    bend=bend+fold;
    let torso=pitch/6-8*crouch;let aim=pitch-torso;
    engine_position(e,load64(p+8),0,height,death/4);
    engine_rotation(e,load64(p+8),fall,0,0);
    engine_rotation(e,load64(p+16),hit*12+torso,3*stride,hit*7);
    let tuck=jump*alive/1000;
    qc_step(e,p+24,stride+tuck-settle/3,bend+34*tuck,lift,-10*settle);
    qc_step(e,p+48,-stride-tuck-settle/3,bend+21*tuck+4*settle,-lift,6*settle);
    engine_rotation(e,load64(p+72),hit*9+aim/2,-3*stride+19*settle,settle*15);
    aim=aim-53*settle;
    // Pivot both arms about the shoulders and clear the helmet at steep angles.
    let s=fixed3_sin(aim);let c=1000000-fixed3_cos(aim);
    engine_position(e,load64(p+112),aim*aim/79000000,(514*c-36*s)/1000000,(-36*c-514*s)/1000000);
    engine_rotation(e,load64(p+112),aim,0,0);
    engine_position(e,load64(p+96),153+aim*aim/133000000,514,-245);
    engine_rotation(e,load64(p+96),fire*4900-settle*15,settle*4,settle*8);
    let visor=qc_light;let trim=qc_coral;
    if hit>300 {visor=qc_hot;trim=qc_hot;color= -1;}
    engine_tint(e,load64(p+80),color);engine_tint(e,load64(p+88),color);
    engine_set_material(e,load64(p+80),visor);
    engine_set_material(e,load64(p+88),trim);
    let flags=ENGINE_HIDDEN;if fire && !death {flags=0;}
    return engine_flags(e,load64(p+104),flags);
}
fn quay_bot_pose(e,index,x,z,yaw,walk,hit,fire,death) {
    return quay_remote(e,index,1,x,z,yaw,0,walk,hit,fire,death,0,0,-1,-1);
}
