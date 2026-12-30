// Laituri 09 precision hall. Both halves share the same geometry, including
// the cover registered for movement, bot routes and line-of-sight queries.
import "engine";

global qa_ok=0;
global qa_dusk=0;
global qa_frame=0;
global qa_slate=0;
global qa_mist=0;
global qa_led=0;
global qa_gold=0;
global qa_teal=0;
global qa_ice=0;
global qa_orange=0;
global qa_flare=0;

fn qa_piece(e,g,m,mesh,x,y,z) {
    let n=engine_add(e,g,mesh,m);
    if !n || !mesh || !m || !engine_position(e,n,x,y,z) ||
       !engine_flags(e,n,ENGINE_NO_SHADOW) {qa_ok=0;}
    return n;
}
fn qa_box(e,g,m,x,y,z,w,h,d) {return qa_piece(e,g,m,engine_box(e,w,h,d),x,y,z);}
fn qa_frame_at(e,x,z,yaw) {
    let g=engine_group(e,0);
    if !g || !engine_position(e,g,x,0,z) || !engine_rotation(e,g,0,yaw,0) {qa_ok=0;}
    return g;
}

// The pale central gate gives the opponent a contrasting background.
fn qa_gate(e,side,paint,glow) {
    let g=qa_frame_at(e,0,side*11500,(side+1)*90000);
    qa_box(e,g,qa_frame,0,3200,-220,18000,6400,180);
    qa_box(e,g,qa_mist,0,1700,-95,4940,3400,86);
    qa_box(e,g,qa_dusk,0,3750,-70,5310,700,110);
    qa_box(e,g,glow,0,3550,-2,4430,76,40);
    let s= -1;
    while s<=1 {
        qa_box(e,g,qa_dusk,s*2630,1700,-32,333,3400,175);
        qa_box(e,g,glow,s*2540,1720,66,79,3020,35);
        qa_box(e,g,paint,s*4870,2530,-48,4080,5050,122);
        qa_box(e,g,qa_dusk,s*4870,425,-12,4080,850,132);
        qa_box(e,g,qa_slate,s*7980,2570,-55,1830,5080,140);
        qa_box(e,g,glow,s*7980,2680,23,200,4010,50);
        let i=0;
        while i<3 {
            let stripe=qa_box(e,g,qa_mist,s*(3400+560*i),2920,34,296,1890,34);
            engine_rotation(e,stripe,0,0,-s*20000);
            qa_box(e,g,qa_frame,s*5990,1680+i*315,30,1190,130,60);
            i=i+1;
        }
        qa_box(e,g,qa_led,s*4870,4470,37,2800,56,30);
        qa_box(e,g,qa_slate,s*1910,1670,-45,104,3260,28);
        s=s+2;
    }
    // Suspended split target above the entry.
    qa_box(e,g,qa_dusk,0,4670,0,16840,880,180);
    let ring=engine_drum(e,970,820,110,23,56);
    engine_rotation(e,qa_piece(e,g,glow,ring,0,4710,220),90000,0,0);
    engine_rotation(e,qa_piece(e,g,qa_mist,engine_drum(e,556,450,86,20,48),0,4710,230),90000,0,0);
    engine_rotation(e,qa_piece(e,g,glow,engine_drum(e,183,0,110,18,24),0,4710,200),90000,0,0);
    return 1;
}

// Gallery glazing and angled braces above a dark, continuous kick plate.
fn qa_gallery(e,side) {
    let g=qa_frame_at(e,9000*side,0,-90000*side);
    qa_box(e,g,qa_frame,0,3200,-224,23400,6400,190);
    qa_box(e,g,qa_dusk,0,3830,-105,23000,1960,86);
    qa_box(e,g,qa_slate,0,1440,-77,23000,2630,93);
    qa_box(e,g,qa_dusk,0,277,-13,23000,548,140);
    qa_box(e,g,qa_led,0,2791,-12,23000,63,70);
    let i= -3;
    while i<=3 {
        let x=i*3200;let ink=qa_gold;let paint=qa_mist;
        if i*side<0 {ink=qa_flare;paint=qa_orange;}
        if i*side>0 {ink=qa_ice;paint=qa_teal;}
        qa_box(e,g,paint,x,1590,-16,3050,1830,80);
        qa_box(e,g,ink,x,323,64,2860,72,48);
        qa_box(e,g,qa_dusk,x,2590,12,3150,214,106);
        qa_box(e,g,qa_slate,x,3830,-56,2820,1280,48);
        qa_box(e,g,qa_frame,x,3800,6,42,1320,56);
        qa_box(e,g,ink,x,4180,-21,2710,66,42);
        let pillar=x-1600;
        qa_box(e,g,qa_frame,pillar,2500,0,205,5130,180);
        qa_box(e,g,qa_mist,pillar,2150,102,112,3720,82);
        let brace=qa_box(e,g,qa_slate,pillar,5410,630,203,2220,226);
        engine_rotation(e,brace,38500,0,0);
        i=i+1;
    }
    return 1;
}

fn qa_case(e,x,z,tall,paint,glow) {
    let h=1250+1120*tall;let w=2200;let d=1470+410*tall;
    quay_wall(x,z,w/2,d/2,h);
    let g=qa_frame_at(e,x,z,0);
    let core=qa_piece(e,g,qa_frame,engine_rounded_box(e,w-34,h-25,d-34,100,1),0,h/2,0);
    engine_flags(e,core,0);
    let s= -1;
    while s<=1 {
        qa_box(e,g,qa_slate,s*1080,h/2,0,40,h-220,d-290);
        qa_box(e,g,paint,s*1088,h-328,0,38,235,d-230);
        qa_box(e,g,paint,0,h/2,s*(d/2-34),1800,h-396,42);
        qa_box(e,g,qa_dusk,0,h/2,s*(d/2-21),1050,h-592,37);
        qa_box(e,g,glow,0,h-218,s*(d/2-11),1390,68,22);
        let t= -1;
        while t<=1 {
            qa_box(e,g,qa_mist,t*956,h/2,s*(d/2-66),98,h-114,107);
            qa_box(e,g,qa_dusk,t*755,h/2,s*(d/2-17),126,h-330,34);
            qa_box(e,g,qa_frame,0,h/2+t*(h/2-92),s*(d/2-74),1990,152,146);
            let band=qa_box(e,g,qa_mist,t*145,h/2,s*(d/2-7),116,367,28);
            engine_rotation(e,band,0,0,-s*24000);
            t=t+2;
        }
        s=s+2;
    }
    return 1;
}

fn qa_court(e) {
    qa_box(e,0,qa_dusk,0,-135,0,18500,180,23500);
    let tile=engine_box(e,2228,88,2280);
    let floor=engine_pbr(e,0x596a76,190,595,80,0,0);
    let i=0;
    while i<80 {
        qa_piece(e,0,floor,tile,(2*(i%8)-7)*1125,-44,(2*(i/8)-9)*1150);i=i+1;
    }
    qa_piece(e,0,qa_mist,engine_drum(e,2620,2540,8,0,80),0,2,0);
    qa_piece(e,0,qa_gold,engine_drum(e,2420,2395,8,0,80),0,2,0);
    qa_piece(e,0,qa_mist,engine_drum(e,625,531,8,0,48),0,2,0);
    qa_box(e,0,qa_gold,0,3,0,198,8,198);
    let s= -1;
    while s<=1 {
        qa_box(e,0,qa_mist,s*8050,3,0,94,8,21200);
        qa_box(e,0,qa_mist,s*5600,3,0,5940,8,96);
        qa_box(e,0,qa_mist,0,3,s*10550,16100,8,112);
        let paint=qa_teal;let glow=qa_ice;
        if s<0 {paint=qa_orange;glow=qa_flare;}
        // Both duel starts are behind solid, head-high cover. Leave a
        // walkable exit on each side and a clear lane inside the court.
        qa_case(e,0,6180*s,1,paint,glow);
        let t= -1;
        while t<=1 {
            qa_case(e,3850*t,4450*s,0,paint,glow);
            qa_box(e,0,paint,7080*t,3,6120*s,540,8,8520);
            qa_box(e,0,qa_mist,1090*t,3,6730*s,59,8,7570);
            let k=0;
            while k<6 {
                qa_box(e,0,qa_mist,(600+555*k)*t,4,7940*s,104,9,425);
                k=k+1;
            }
            t=t+2;
        }
        qa_case(e,s*5180,0,1,qa_slate,qa_gold);
        s=s+2;
    }
    return 1;
}

fn quay_aim_map(e) {
    qa_ok=1;
    qa_dusk=engine_pbr(e,0x101b2c,60,650,0,0,0);
    qa_frame=engine_pbr(e,0x26374a,200,500,0,0,0);
    qa_slate=engine_pbr(e,0x42546a,220,470,0,0,0);
    qa_mist=engine_pbr(e,0xe3ede9,130,620,0,98,0);
    qa_led=engine_pbr(e,0xbfeaff,0,420,0,2450,0);
    qa_gold=engine_pbr(e,0xffc356,50,565,0,720,0);
    qa_teal=engine_pbr(e,0x0289ac,70,480,0,220,0);
    qa_ice=engine_pbr(e,0x25e5ff,0,450,0,2400,0);
    qa_orange=engine_pbr(e,0xe1441f,70,480,0,170,0);
    qa_flare=engine_pbr(e,0xff5921,0,480,0,2200,0);
    engine_background(e,0x26374a);
    engine_sun(e,120,1000,0,565,850);
    engine_sun_colour(e,0xe4eeff);
    engine_emitter(e,0,0,3420,-8440,0xff9967,7200,720,1150);
    engine_emitter(e,1,0,3420,8440,0x82e6ff,7200,720,1150);
    qa_gate(e,-1,qa_orange,qa_flare);qa_gate(e,1,qa_teal,qa_ice);
    qa_gallery(e,-1);qa_gallery(e,1);
    qa_box(e,0,qa_dusk,0,6530,0,18400,270,23500);
    let i= -4;
    while i<=4 {
        qa_box(e,0,qa_frame,0,6180,i*2540,18400,405,219);
        qa_box(e,0,qa_led,-5340,5945,i*2540,5220,90,137);
        qa_box(e,0,qa_led,5340,5945,i*2540,5220,90,137);
        i=i+1;
    }
    qa_box(e,0,qa_frame,0,5730,0,1150,600,22700);
    qa_box(e,0,qa_led,0,5420,0,180,80,22300);
    qa_piece(e,0,qa_frame,engine_drum(e,3590,3110,384,52,80),0,5080,0);
    qa_piece(e,0,qa_led,engine_drum(e,3450,3230,120,34,80),0,4870,0);
    qa_piece(e,0,qa_gold,engine_drum(e,2990,2920,85,13,80),0,5050,0);
    qa_court(e);
    return qa_ok;
}
