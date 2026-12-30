// Tutka. A rooftop landing pad above the city at dusk.
import "engine";
import "arena.flex";
import "yard.flex";

global qr_dark=0;
global qr_metal=0;
global qr_white=0;
global qr_glass=0;
global qr_beacon=0;
global qr_lamp=0;
global qr_yellow=0;
global qr_blue=0;
global qr_orange=0;

fn qr_sky(e) {
    let data=engine_buffer(256*128*24);if !data {return 0;}
    let i=0;
    while i<256*128 {
        let p=data+i*24;let y=i/256;
        let a=render__limit(y-35,0,29);let h=en_max(0,y-54);
        let noise=qy_grain(i%256,y*5,8)-128;
        let r=520+a*a*11+h*h*380;let g=1250+a*a*15+h*h*74;
        let b=4800+a*a*39-h*h*155;
        if y>64 {r=4600;g=5100;b=11200;}
        else if y>42 {r=r+noise*19;g=g+noise*15;b=b+noise*27;}
        en_vec(p,r,g,b);i=i+1;
    }
    let ok=engine_environment(e,data,256,128);engine_buffer_free(data,256*128*24);
    return ok && engine_sky(e,0,0,1180) && engine_background(e,0x354971) &&
           engine_sun(e,-720,420,360,600,1170) && engine_sun_colour(e,0xffd3a9);
}
fn qr_city(e,angle) {
    let g=qy_group(e,0,0,0,angle);
    let warm=engine_pbr(e,0xffb96e,0,420,0,1280,0);
    let i= -6;
    while i<=6 {
        let x=i*5700;let z= -31500-(i+6)%3*3100;
        let top= -2500+((i+6)*37+angle/30000+17)%11*930;
        let w=3650+((i+8)%3)*600;
        qy_box(e,g,qr_dark,x,top-12500,z,w,25000,4800);
        qy_box(e,g,qr_metal,x,top-90,z,w+74,160,4870);
        qy_box(e,g,qr_glass,x,top-7100,z+2420,w-330,13800,60);
        let k=0;
        while k<10 {
            let m=qr_lamp;if (k+i+8)%4 {m=warm;}
            if (i+k+6)%3 {qy_box(e,g,m,x+(1-2*(k%2))*w/5,top-k*1120-680,z+2460,w/3,140,30);}
            k=k+1;
        }
        if i%3==0 {
            qy_box(e,g,qr_dark,x,top+1250,z,120,2500,120);
            qy_box(e,g,qr_beacon,x,top+2540,z,154,128,154);
        }
        i=i+1;
    }
    return 1;
}
// A double-sided parabolic reflector on a tilting yoke.
fn qr_dish(e,x,z,turn) {
    let g=qy_group(e,x,0,z,turn);
    qy_node(e,g,engine_drum(e,1950,0,4500,100,24),qr_metal,0,920,0);
    let i=0;
    while i<4 {
        qy_node(e,g,engine_drum(e,2020,0,130,28,24),qr_dark,0,560+i*750,0);i=i+1;
    }
    qy_node(e,g,engine_drum(e,1250,0,1700,120,24),qr_white,0,3740,0);
    qy_box(e,g,qr_dark,0,5220,0,930,1960,930);
    let bowl=engine_group(e,g);engine_position(e,bowl,0,5980,0);engine_rotation(e,bowl,59000,0,0);
    let profile=engine_buffer(20*16);
    i=0;
    while i<10 {
        let h=i*i*14;
        store64(profile+i*16,i*440);store64(profile+i*16+8,h);
        store64(profile+(19-i)*16,i*440);store64(profile+(19-i)*16+8,h+94);i=i+1;
    }
    let shell=engine_smooth_lathe(e,profile,20,48);engine_buffer_free(profile,20*16);
    qy_node(e,bowl,shell,qr_white,0,0,0);
    qy_node(e,bowl,engine_drum(e,4010,3880,144,14,48),qr_orange,0,1180,0);
    qy_node(e,bowl,engine_drum(e,2360,2310,42,10,48),qr_metal,0,503,0);
    i=0;
    while i<3 {
        let mount=engine_group(e,bowl);engine_rotation(e,mount,0,i*120000,0);
        let arm=qy_box(e,mount,qr_dark,1480,1920,0,84,3820,84);
        engine_rotation(e,arm,0,0,49200);i=i+1;
    }
    qy_node(e,bowl,engine_drum(e,290,0,730,40,16),qr_dark,0,3140,0);
    qy_node(e,bowl,engine_sphere(e,132,12),qr_beacon,0,3540,0);return 1;
}
fn qr_fence(e,x,z,turn,count) {
    let g=qy_group(e,x,0,z,turn);let w=count*2000;
    qy_box(e,g,qr_dark,0,130,0,w,260,220);
    qy_box(e,g,qr_yellow,0,1260,0,w,82,84);
    qy_box(e,g,qr_metal,0,710,0,w,68,60);
    let i=0;
    while i<=count {
        let at=i*2000-w/2;
        qy_box(e,g,qr_metal,at,640,0,78,1300,78);
        if i%3==0 {qy_box(e,g,qr_beacon,at,1350,0,100,96,100);}
        i=i+1;
    }
    return 1;
}
fn qr_vent(e,x,z,tall,m) {
    let h=1210+1210*tall;quay_wall(x,z,1240,756,h);
    let g=qy_group(e,x,0,z,0);
    qy_box(e,g,qr_dark,0,h/2,0,2440,h,1440);
    let s= -1;
    while s<=1 {
        qy_box(e,g,qr_white,0,h/2,s*718,2330,h-146,56);
        qy_box(e,g,m,s*1190,h/2,0,96,h-42,1500);
        qy_box(e,g,qr_lamp,0,h-103,s*746,1140,41,20);
        let i=0;
        while i<=tall {
            let y=618+1150*i;
            let grille=qy_node(e,g,engine_drum(e,493,415,56,17,28),qr_metal,-483,y,s*756);
            engine_rotation(e,grille,90000,0,0);
            let hub=qy_node(e,g,engine_drum(e,424,0,42,12,28),qr_dark,-483,y,s*760);
            engine_rotation(e,hub,90000,0,0);
            let k=0;
            while k<6 {
                let a=k*60000+i*20000;
                let blade=qy_box(e,g,qr_metal,-483+fixed3_sin(a)/4550,y+fixed3_cos(a)/4550,s*788,106,329,22);
                engine_rotation(e,blade,0,0,19500-a);
                qy_box(e,g,qr_dark,592,y+290-k*118,s*750,768,67,30);k=k+1;
            }
            qy_box(e,g,m,590,y-417,s*752,755,76,34);
            i=i+1;
        }
        s=s+2;
    }
    return 1;
}
fn quay_radar(e) {
    qy_error=0;qy_exterior=1;
    if !qr_sky(e) {return 0;}
    qr_dark=engine_pbr(e,0x192338,310,520,0,0,0);
    qr_metal=engine_pbr(e,0x647792,410,590,0,0,0);
    qr_glass=engine_pbr(e,0x253656,560,270,0,75,0);
    qr_white=engine_pbr(e,0xd7e3ed,170,490,0,32,0);
    qr_beacon=engine_pbr(e,0xff2b22,0,410,0,4200,0);
    qr_lamp=engine_pbr(e,0x90eeff,0,450,0,2100,0);
    qr_yellow=engine_pbr(e,0xffc113,40,670,0,230,0);
    qr_blue=engine_pbr(e,0x0096b8,90,600,0,150,0);
    qr_orange=engine_pbr(e,0xe85216,90,600,0,145,0);
    let i=0;while i<4 {qr_city(e,i*90000);i=i+1;}
    qr_dish(e,-5880,-16100,23000);qr_dish(e,5880,16100,203000);
    let deck=engine_pbr(e,0x546479,120,810,0,0,qy_map(e,1,0xf2f1e9));
    qy_exterior=0;
    qy_box(e,0,qr_dark,0,-162,0,18500,220,23500);
    i=0;while i<48 {
        qy_box(e,0,deck,(2*(i%6)-5)*1500,-31,(2*(i/6)-7)*1440,2986,62,2866);i=i+1;
    }
    qy_node(e,0,engine_drum(e,3270,3050,10,0,72),qr_yellow,0,3,0);
    qy_box(e,0,qr_white,0,3,0,1450,9,455);
    let s= -1;
    while s<=1 {
        let m=qr_blue;if s<0 {m=qr_orange;}
        qy_box(e,0,qr_white,s*936,3,0,455,9,3320);
        qr_fence(e,0,s*11630,0,9);qr_fence(e,s*9130,0,90000,12);
        qy_box(e,0,qr_yellow,s*8550,3,0,108,9,22800);
        qy_box(e,0,m,0,3,s*10110,17000,9,195);
        let k= -4;
        while k<=4 {
            qy_box(e,0,qr_lamp,s*8200,12,k*2350,150,36,310);k=k+1;
        }
        qr_vent(e,0,s*6050,1,m);
        qr_vent(e,s*5000,s*3050,1,m);qr_vent(e,-s*4200,s*1800,0,m);
        s=s+2;
    }
    engine_emitter(e,0,-2500,2700,-7900,0xff6a43,8500,850,1320);
    engine_emitter(e,1,2500,2700,7900,0x46c9ff,8500,850,1320);
    return !qy_error;
}
