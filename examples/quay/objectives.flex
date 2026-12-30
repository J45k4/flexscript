import "engine";

global qo_error=0;
global qo_sites=0;
global qo_rescue=0;
global qo_case=0;
global qo_pulse=0;
global qo_rigs=0;
global qo_rubber=0;
global qo_navy=0;
global qo_white=0;
global qo_glass=0;
global qo_mint=0;
global qo_yellow=0;
global qo_orange=0;
global qo_signal=0;
global qo_led=0;

// Area 0 is the return point at the north doors. A and B occupy the
// clear stretches of the western and eastern lanes respectively.
fn qn_site_x(i) {
    if i==1 {return -11200;}if i==2 {return 11100;}return 1000;
}
fn qn_site_z(i) {
    if i==1 {return -1700;}if i==2 {return -4150;}return -17800;
}
fn qn_home_x(i) {if i {return 9550;}return -8100;}
fn qn_home_z(i) {if i {return 14300;}return 14200;}

fn qo_group(e,g,x,y,z) {
    let n=engine_group(e,g);
    if !n || !engine_position(e,n,x,y,z) {qo_error=1;}
    return n;
}
fn qo_shape(e,g,mesh,mat,x,y,z) {
    let id=engine_add(e,g,mesh,mat);
    if !id || !mat || !mesh || !engine_position(e,id,x,y,z) {qo_error=1;}
    return id;
}
fn qo_box(e,g,m,x,y,z,w,h,d,r) {
    return qo_shape(e,g,engine_rounded_box(e,w,h,d,r,1),m,x,y,z);
}

// Worn stencil within a segmented paint ring. Keeping the artwork in one
// alpha-tested plane avoids coplanar pieces and keeps the yard markings
// visible through the gaps. The rim coincides with the trigger radius.
fn qo_symbol(i,x,z) {
    let u=render__abs(x);let v=render__abs(z);
    if i==0 {
        // Plus within a segmented life ring.
        let r=u*u+v*v;
        return (u<25 && v<75) || (u<75 && v<25) ||
               (r<15400 && r>9700 && render__abs(u-v)>18);
    }
    if i==1 {
        if v>117 {return 0;}
        let width=(z+117)*305/1000+27;
        return u<width && (u>width-45 || (z>13 && z<54));
    }
    // A flat upright and two rounded bowls form B.
    if v>114 || x< -88 {return 0;}
    if x< -42 {return 1;}
    let y=v-56;
    if x<=28 {return render__abs(y)>=17;}
    let r=(x-28)*(x-28)+y*y;
    return r<3550 && r>324;
}
fn qo_decal(e,i) {
    let data=engine_buffer(512*512*4);if !data {return 0;}
    let paint=0x1aba99;
    if i==1 {paint=0xffaa18;}if i==2 {paint=0xf05231;}
    let p=0;
    while p<512*512 {
        let x=p%512-256;let z=p/512-256;
        let u=render__abs(x);let v=render__abs(z);
        let r=x*x+z*z;let rgb= -1;
        if r<65536 {
            if r>=45796 {
                rgb=0x162831;
                if r>=60025 || (r<57600 && r>=48400 && u>9 && v>9 &&
                               render__abs(u-v)>13) {rgb=paint;}
                if r>=48400 && r<57600 && (u<6 || v<6) {rgb=0xfff9e3;}
            }else if r<24649 {
                rgb=0x172b33;
                if r>=22201 {rgb=paint;}
                if qo_symbol(i,x,z) {rgb=0xfff8de;}
            }else {
                // Inward chevrons on the four compass points.
                let a=en_min(u,v);let b=en_max(u,v);
                if a<39 && b-a/2>=168 && b-a/2<=186 {rgb=paint;}
            }
        }
        let dst=data+p*4;
        if rgb<0 {store8(dst,0);store8(dst+1,0);store8(dst+2,0);store8(dst+3,0);}
        else {
            let hash=(p*1664525+1013904223)&0x7fffffff;
            let d=((hash^(hash>>13))&31)-16;
            store8(dst,render__limit((rgb>>16)+d,0,255));
            store8(dst+1,render__limit(((rgb>>8)&255)+d,0,255));
            store8(dst+2,render__limit((rgb&255)+d,0,255));store8(dst+3,255);
        }
        p=p+1;
    }
    let tex=engine_texture(e,data,512,512);engine_buffer_free(data,512*512*4);
    if !tex {return 0;}
    return engine_cutout(e,engine_pbr(e,0xffffff,0,910,0,270,tex),128);
}
fn qo_zone(e,g,i) {
    let d=4200;if !i {d=4600;}
    let id=qo_shape(e,g,engine_plane(e,d,d,3,3),qo_decal(e,i),qn_site_x(i),11,qn_site_z(i));
    return engine_flags(e,id,ENGINE_NO_SHADOW);
}

// A sealed match token marked with a pulsing diamond. All luminous
// details share a child group so that a single flag toggles them together.
fn qo_token(e) {
    qo_case=qo_group(e,qo_sites,0,0,0);
    qo_pulse=qo_group(e,qo_case,0,0,0);
    qo_box(e,qo_case,qo_navy,0,225,0,768,410,486,60);
    qo_box(e,qo_case,qo_rubber,0,168,0,785,48,498,20);
    qo_box(e,qo_case,qo_orange,0,402,0,801,126,521,42);
    qo_box(e,qo_case,qo_rubber,0,475,0,402,46,221,22);
    qo_box(e,qo_pulse,qo_signal,0,503,0,342,22,171,10);
    let s= -1;
    while s<=1 {
        qo_box(e,qo_case,qo_rubber,s*304,242,0,116,467,536,49);
        qo_box(e,qo_case,qo_white,s*304,226,0,122,60,546,17);
        qo_box(e,qo_case,qo_orange,s*391,264,0,61,154,224,22);
        let plaque=qo_box(e,qo_case,qo_white,0,247,s*254,142,142,28,12);
        engine_rotation(e,plaque,0,0,45000);
        let inset=qo_box(e,qo_case,qo_navy,0,247,s*270,93,93,17,7);
        engine_rotation(e,inset,0,0,45000);
        let lamp=qo_box(e,qo_pulse,qo_signal,0,247,s*282,67,67,11,5);
        engine_rotation(e,lamp,0,0,45000);
        s=s+2;
    }
    return engine_flags(e,qo_case,ENGINE_HIDDEN);
}

// Dock couriers use a wheelbase and a swivelling scanner. Their mint
// face displays and round silhouette distinguish them from both teams.
// Each 128-byte rig holds the animated group IDs, previous coordinates,
// last move time, heading and accumulated wheel angle.
fn qo_courier(e,i) {
    let p=qo_rigs+i*128;
    let x=qn_home_x(i);let z=qn_home_z(i);
    let skin=qo_mint;if i {skin=qo_yellow;}
    let base=qo_group(e,qo_rescue,x,0,z);store64(p,base);
    let body=qo_group(e,base,0,354,0);store64(p+8,body);
    let head=qo_group(e,body,0,691,0);store64(p+16,head);
    let wheels=qo_group(e,base,0,169,0);store64(p+24,wheels);
    store64(p+48,x);store64(p+56,z);store64(p+64,-1000);
    store64(p+72,20000-40000*i);store64(p+80,0);
    qo_box(e,base,qo_rubber,0,198,0,407,238,411,83);
    qo_box(e,base,skin,0,311,0,439,134,470,55);
    qo_box(e,base,qo_white,0,303,0,451,32,477,14);
    qo_box(e,body,qo_navy,0,54,0,295,149,254,64);
    qo_box(e,body,qo_white,0,299,0,422,477,355,96);
    qo_box(e,body,skin,0,158,0,430,119,362,49);
    qo_box(e,body,qo_navy,0,349,170,215,164,50,24);
    qo_box(e,body,qo_led,0,349,199,100,34,10,4);
    qo_box(e,body,qo_led,0,349,200,34,100,10,4);
    qo_box(e,body,qo_navy,0,501,0,290,151,262,42);
    qo_box(e,body,skin,0,307,-162,293,310,96,44);
    qo_box(e,body,qo_white,0,331,-214,152,45,13,6);
    qo_box(e,body,qo_white,0,332,-215,45,147,13,6);
    qo_box(e,head,qo_white,0,0,0,572,385,421,118);
    qo_box(e,head,skin,0,105,0,560,202,423,97);
    qo_box(e,head,qo_navy,0,7,141,512,287,194,81);
    qo_box(e,head,qo_glass,0,15,160,493,263,178,76);
    qo_box(e,head,qo_led,0,-54,251,62,15,10,4);
    let post=141-282*i;
    qo_box(e,head,qo_navy,post,256,-33,28,185,28,12);
    qo_shape(e,head,engine_sphere(e,43,12),qo_led,post,351,-33);
    let tire=engine_drum(e,168,0,112,24,20);
    let hub=engine_drum(e,94,0,27,9,16);
    let s= -1;
    while s<=1 {
        let n=qo_shape(e,wheels,tire,qo_rubber,s*228,0,0);
        engine_rotation(e,n,0,0,90000);
        n=qo_shape(e,wheels,hub,qo_white,s*294,0,0);
        engine_rotation(e,n,0,0,90000);
        qo_box(e,wheels,skin,s*309,0,0,11,101,41,5);
        let arm=qo_group(e,body,s*260,395,0);
        store64(p+36+s*4,arm);
        qo_box(e,arm,skin,0,0,0,146,166,193,66);
        qo_box(e,arm,qo_navy,0,-119,0,84,177,89,29);
        qo_box(e,arm,qo_white,0,-222,0,137,209,148,65);
        qo_box(e,arm,qo_rubber,0,-326,10,116,85,119,40);
        qo_box(e,head,qo_navy,s*279,0,0,72,187,172,35);
        qo_box(e,head,skin,s*310,0,0,54,134,138,26);
        qo_box(e,head,qo_led,s*100,44,248,42,82,16,7);
        qo_box(e,head,qo_white,s*100,66,257,17,17,7,3);
        n=qo_box(e,head,qo_led,s*42,-46,251,35,14,10,4);
        engine_rotation(e,n,0,0,32000*s);
        s=s+2;
    }
    return base;
}
fn quay_objectives(e) {
    qo_error=0;
    if !qo_rigs {qo_rigs=engine_buffer(256);}
    if !qo_rigs {return 0;}
    qo_rubber=engine_pbr(e,0x151f29,40,890,0,0,0);
    qo_navy=engine_pbr(e,0x16344b,390,470,120,0,0);
    qo_white=engine_pbr(e,0xf5ecd1,80,440,185,35,0);
    qo_glass=engine_pbr(e,0x052a3b,630,175,270,0,0);
    qo_mint=engine_pbr(e,0x26bfad,90,430,95,60,0);
    qo_yellow=engine_pbr(e,0xffbb29,100,460,100,60,0);
    qo_orange=engine_pbr(e,0xea481d,140,455,110,80,0);
    qo_signal=engine_pbr(e,0xff6241,0,410,0,2800,0);
    qo_led=engine_pbr(e,0x39ffe5,0,380,0,1850,0);
    qo_sites=qo_group(e,0,0,0,0);qo_rescue=qo_group(e,0,0,0,0);
    qo_zone(e,qo_sites,1);qo_zone(e,qo_sites,2);qo_token(e);
    qo_zone(e,qo_rescue,0);qo_courier(e,0);qo_courier(e,1);
    engine_flags(e,qo_sites,ENGINE_HIDDEN);engine_flags(e,qo_rescue,ENGINE_HIDDEN);
    return !qo_error;
}
fn qo_follow(e,i,t) {
    let p=qo_rigs+i*128;let base=load64(p);
    if qn_saved(i) {return engine_flags(e,base,ENGINE_HIDDEN);}
    let x=qn_hx(i);let z=qn_hz(i);
    let dx=x-load64(p+48);let dz=z-load64(p+56);
    let distance=fixed3_root(dx*dx+dz*dz);
    if t<load64(p+64) || distance>3000 {
        // A new round or a replicated teleport should not spin the wheels.
        store64(p+64,-1000);store64(p+72,20000-40000*i);store64(p+80,0);
    }else if distance {
        store64(p+64,t);store64(p+72,fixed3_atan2_mdeg(dx,dz));
        store64(p+80,(load64(p+80)+distance*341)%360000);
    }
    store64(p+48,x);store64(p+56,z);
    let rolling=t-load64(p+64)<175;
    let phase=(t%6000)*120+i*180000;
    let turn=fixed3_sin(phase)/56;let bob=fixed3_cos(phase)/125000;
    let arm=fixed3_sin(phase*2)/180;let tilt=0;
    if rolling {turn=0;tilt=7000;arm=fixed3_sin(load64(p+80))/59;}
    engine_flags(e,base,0);engine_position(e,base,x,0,z);
    engine_rotation(e,base,0,load64(p+72),0);
    engine_position(e,load64(p+8),0,354+bob,0);
    engine_rotation(e,load64(p+8),tilt,0,0);
    engine_rotation(e,load64(p+16),-5400,turn,turn/6);
    engine_rotation(e,load64(p+24),load64(p+80),0,0);
    engine_rotation(e,load64(p+32),arm,0,-7700);
    engine_rotation(e,load64(p+40),-arm,0,7700);return 1;
}
fn quay_objective_pose(e,mode,site,t) {
    if !qo_rigs {return 0;}
    engine_flags(e,qo_sites,(mode!=1)*ENGINE_HIDDEN);
    engine_flags(e,qo_rescue,(mode!=2)*ENGINE_HIDDEN);
    if mode==1 {
        if site!=1 && site!=2 {return engine_flags(e,qo_case,ENGINE_HIDDEN);}
        engine_flags(e,qo_case,0);engine_position(e,qo_case,qn_site_x(site),0,qn_site_z(site));
        engine_flags(e,qo_pulse,(t%700>=330)*ENGINE_HIDDEN);
    }
    if mode==2 {qo_follow(e,0,t);qo_follow(e,1,t);}
    return 1;
}
