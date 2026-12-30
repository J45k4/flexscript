// Valimo. The two casting lines cross the floor at different distances from
// the central pour. The north side carries the blue enamel, the south ochre.
import "engine";
import "arena.flex";

global qf_ok=0;
global qf_shadow=0;
global qf_coal=0;
global qf_iron=0;
global qf_steel=0;
global qf_blue=0;
global qf_orange=0;
global qf_gold=0;
global qf_milk=0;
global qf_lamp=0;
global qf_hot=0;
global qf_whitehot=0;
global qf_hatch=0;
global qf_name=0;
global qf_north=0;
global qf_south=0;
global qf_fire=0;
global qf_ribs=0;
global qf_tiles=0;
global qf_flow=0;
global qf_screen=0;

fn qf_piece(e,g,m,shape,x,y,z) {
    let n=engine_add(e,g,shape,m);
    if !shape || !m || !n || !engine_position(e,n,x,y,z) {qf_ok=0;}
    if !qf_shadow {engine_flags(e,n,ENGINE_NO_SHADOW);}
    return n;
}
fn qf_box(e,g,m,x,y,z,w,h,d) {return qf_piece(e,g,m,engine_box(e,w,h,d),x,y,z);}
fn qf_tilt(e,n,angle) {return engine_rotation(e,n,0,0,angle);}
fn qf_group(e,x,y,z,yaw) {
    let g=engine_group(e,0);
    if !g || !engine_position(e,g,x,y,z) || !engine_rotation(e,g,0,yaw,0) {qf_ok=0;}
    return g;
}
fn qf_face(e,g,m,x,y,z,w,h,yaw) {
    let n=qf_piece(e,g,m,engine_plane(e,w,h,1,1),x,y,z);
    return engine_rotation(e,n,90000,yaw,0);
}
fn qf_noise(x,y) {
    let a=(x*82793+y*6962347+917)&0x7fffffff;
    a=((a^(a>>11))*22695477)&0x7fffffff;
    return (a^(a>>14))&255;
}
fn qf_field(x,y,k) {
    let i=x/k;let j=y/k;let u=x%k;let v=y%k;
    return ((qf_noise(i,j)*(k-u)+qf_noise(i+1,j)*u)*(k-v)+
            (qf_noise(i,j+1)*(k-u)+qf_noise(i+1,j+1)*u)*v)/(k*k);
}
fn qf_sign(x,y) {
    // Six punched letters and a paired billet mark on the overhead bridge.
    let a=(x-119)/11;let b=(y-62)/21;
    if x>=119 && y>=62 && b<6 && a<30 && a%5<4 {
        if a<4 {
            let edge=(y-62)/9;
            let dist=render__abs(x-141);
            return dist<=22-edge && dist>=10-edge;
        }
        let c=0x699f99;
        if a/5==2 {c=0x88888f;}
        if a/5==3 {c=0xf6666f;}if a/5==4 {c=0x9ff999;}if a/5==5 {c=0x699996;}
        return (c>>(23-b*4-a%5))&1;
    }
    return 0;
}
// Mottled mill scale, expansion joints, chipped hazard paint, fluted sheet,
// incandescent slag and an open steel grate. All surfaces share these maps.
fn qf_texture(e,kind) {
    let data=engine_buffer(512*256*4);if !data {qf_ok=0;return 0;}
    let i=0;
    while i<512*256 {
        let x=i%512;let y=i/512;let v=qf_noise(x,y);let a=255;
        let d=(v-128)/7;let c=0xe7e6db;
        if kind==0 {
            d=d+(qf_field(x,y,32)-128)/7+(qf_field(x,y/4,8)-128)/7;
            if qf_noise(x,y/62)<21 {d=d-17;}
            if v<7 {d=d-59;}
        }else if kind==1 {
            c=0x89929a;d=d+(qf_field(x,y,32)-128)/6+(qf_field(x,y,8)-128)/10;
            if v<20 {d=d-18;}
            if y<3 || x%256<3 {d=d-72;}
            else if x%256==3 || y==3 {d=d+22;}
            if (x%256<14 || x%256>242) && (y<14 || y>242) {d=d-36;}
        }else if kind==2 {
            c=0xfdb121;if (x+(256-y)/4)%128<64 {c=0x1e222b;}
            if y<10 || y>245 || v<12 {c=0x433c37;}
        }else if kind==3 {
            c=0x475465;d=d/2+(qf_field(x,y,16)-128)/11;
            if x%32<6 {d=d-38;}else if x%32<12 {d=d+24;}
            if y<7 || y>248 {d=d-26;}
        }else if kind==4 {
            c=0x132331;
            if qf_sign(x,y) {c=0xffecd3;}
            let u=x+y/8;
            if u>36 && u<108 && y>65 && y<187 && u%36<21 {c=0xff791c;}
            if y<9 || y>246 || x<5 || x>506 {c=0xff9f2d;}
            if v<3 {c=0x746052;}
        }else if kind==5 {
            let flow=qf_field(x/2,y,16)+qf_field(x/3,y,6)/2+v/6;
            c=0xff7b0b;
            if flow<140 {c=0xe83b03;}if flow<108 {c=0x711902;}
            if flow>214 {c=0xffa423;}if flow>292 {c=0xffda73;}
            d=d/2;
        }else if kind==6 {
            c=0x242b33;let u=x%32;let b=y%64;
            if u>12 && b>8 {a=0;}
            if u<2 || b<2 {c=0x9b6244;}if u==11 || b==8 {c=0x151720;}
        }else {
            c=0x102635;
            let stripe=0x14b8cf;let digit=0x262227;
            if kind==8 {stripe=0xff7224;digit=0x69924f;}
            let u=render__abs(x-256);let v=render__abs(y-128);
            if x>=176 && x<338 && y>=35 && y<221 {
                let bit=(x-176)/18;let code=0x699996;
                if bit>=5 {bit=bit-5;code=digit;}
                if bit<4 && ((code>>(23-4*((y-35)/31)-bit))&1) {c=0xfff6df;}
            }
            if u>100 && u<232 && v<71 && (u+v/2)%45<27 {c=stripe;}
            if y<11 || y>244 {c=stripe;}
        }
        let p=data+i*4;
        store8(p,render__limit((c>>16)+d,0,255));
        store8(p+1,render__limit(((c>>8)&255)+d,0,255));
        store8(p+2,render__limit((c&255)+d,0,255));store8(p+3,a);i=i+1;
    }
    let tex=engine_texture(e,data,512,256);engine_buffer_free(data,512*256*4);
    if !tex {qf_ok=0;}return tex;
}
fn qf_materials(e) {
    let steel=qf_texture(e,0);
    qf_iron=engine_pbr(e,0x4a5560,440,530,65,0,steel);
    qf_coal=engine_pbr(e,0x1a232e,330,610,0,0,steel);
    qf_steel=engine_pbr(e,0xabb7bb,525,490,80,0,steel);
    qf_orange=engine_pbr(e,0xf16224,140,600,0,75,steel);
    qf_blue=engine_pbr(e,0x0d788b,130,570,0,90,steel);
    qf_milk=engine_pbr(e,0xf2eed9,55,725,0,72,steel);
    qf_gold=engine_pbr(e,0xffb52b,150,580,0,83,steel);
    qf_lamp=engine_pbr(e,0xc3eeff,0,440,0,2100,0);
    qf_hot=engine_pbr(e,0xff4606,0,570,0,2700,0);
    qf_whitehot=engine_pbr(e,0xffb543,0,570,0,3900,0);
    qf_hatch=engine_pbr(e,0xffffff,180,725,0,95,qf_texture(e,2));
    qf_ribs=engine_pbr(e,0xffffff,330,630,0,0,qf_texture(e,3));
    qf_tiles=engine_pbr(e,0xffffff,195,719,105,0,qf_texture(e,1));
    qf_name=engine_pbr(e,0xffffff,95,680,0,370,qf_texture(e,4));
    qf_north=engine_pbr(e,0xffffff,95,680,0,395,qf_texture(e,7));
    qf_south=engine_pbr(e,0xffffff,95,680,0,395,qf_texture(e,8));
    let fire=qf_texture(e,5);
    qf_fire=engine_pbr(e,0xffffff,0,590,0,1720,fire);
    qf_flow=engine_pbr(e,0xffffff,0,590,0,1020,fire);
    qf_screen=engine_cutout(e,engine_pbr(e,0xffffff,490,490,0,0,qf_texture(e,6)),112);
    return qf_ok;
}

fn qf_channel(e,z) {
    let flow=engine_plane(e,2000,1100,1,1);
    let stripe=engine_plane(e,2000,196,1,1);
    let i= -8;
    while i<8 {
        let x=1000+i*2000;
        qf_piece(e,0,qf_flow,flow,x,1,z);
        qf_piece(e,0,qf_screen,flow,x,6,z);
        qf_box(e,0,qf_steel,x-966,4,z,68,8,1130);
        let s= -1;
        while s<=1 {
            qf_piece(e,0,qf_hatch,stripe,x,4,z+s*731);s=s+2;
        }
        i=i+1;
    }
    qf_box(e,0,qf_coal,0,2,z,32000,6,104);
    let s= -1;
    while s<=1 {
        qf_box(e,0,qf_iron,0,3,z+s*579,32000,8,103);
        qf_box(e,0,qf_gold,0,2,z+s*973,32000,6,70);s=s+2;
    }
    return 1;
}
fn qf_apron(e) {
    let slab=engine_plane(e,4000,2000,2,1);let i=0;
    while i<168 {qf_piece(e,0,qf_tiles,slab,(i%8)*4000-14000,0,(i/8)*2000-20000);i=i+1;}
    qf_channel(e,5400);qf_channel(e,-8800);
    let side= -1;
    while side<=1 {
        let paint=qf_blue;if side>0 {paint=qf_gold;}
        qf_box(e,0,paint,0,2,side*16540,31800,4,125);
        let s= -1;
        while s<=1 {
            qf_box(e,0,qf_milk,s*2160,2,side*11750,86,4,9370);
            qf_box(e,0,qf_gold,s*15100,2,side*14100,98,4,13500);
            i=0;
            while i<7 {
                let stripe=qf_box(e,0,paint,s*(2420+i*640),2,side*15580,201,4,1080);
                engine_rotation(e,stripe,0,side*s*30000,0);i=i+1;
            }
            i=0;
            while i<2 {
                let arrow=qf_box(e,0,qf_milk,s*387,2,side*(15100-i*680),940,4,170);
                engine_rotation(e,arrow,0,-side*s*34000,0);i=i+1;
            }
            s=s+2;
        }
        side=side+2;
    }
    return 1;
}

// A continuous mill wall sits just outside the playable rectangle. Service
// glazing and the galleries are above the jump envelope.
fn qf_wall(e,x,z,yaw,bays) {
    let g=qf_group(e,x,0,z,yaw);let width=32000;if bays==7 {width=42000;}
    let span=width/bays;
    qf_box(e,g,qf_coal,0,5800,-320,width+400,11600,294);
    qf_box(e,g,qf_iron,0,380,-94,width,760,168);
    qf_box(e,g,qf_gold,0,720,-6,width,93,30);
    qf_box(e,g,qf_iron,0,4360,210,width,290,1310);
    qf_box(e,g,qf_gold,0,5540,771,width,86,84);
    qf_box(e,g,qf_steel,0,4980,771,width,54,60);
    let i=0;
    while i<bays {
        let u=(2*i-bays+1)*span/2;
        let m=qf_blue;if i>=bays/2 {m=qf_orange;}
        qf_box(e,g,qf_ribs,u,7930,-106,span-105,6710,113);
        qf_box(e,g,qf_steel,u,2500,-90,span-115,3380,104);
        qf_box(e,g,m,u,1320,-33,span-125,985,28);
        qf_box(e,g,qf_coal,u,7590,-28,span-160,2420,74);
        qf_box(e,g,qf_lamp,u,7590,20,span-440,1960,46);
        qf_box(e,g,qf_iron,u,7590,87,span-255,76,108);
        let k= -1;
        while k<=1 {
            qf_box(e,g,qf_coal,u+k*span/4,7550,124,91,2240,154);
            qf_box(e,g,qf_gold,u+k*span/3,5000,770,58,1120,66);k=k+1;
        }
        let post=u-span/2;
        qf_box(e,g,qf_iron,post,5590,-46,416,11180,170);
        qf_box(e,g,qf_coal,post,5590,55,240,11180,52);
        qf_box(e,g,qf_lamp,u,4170,390,span*2/3,62,220);
        if bays==7 {
            qf_box(e,g,qf_coal,u,2940,-22,2350,1060,85);
            k=0;
            while k<5 {qf_box(e,g,qf_iron,u,2550+k*190,25,2240,112,58);k=k+1;}
        }
        i=i+1;
    }
    if bays!=7 {
        qf_box(e,g,qf_coal,0,2070,-8,6110,4140,145);
        qf_box(e,g,qf_ribs,0,1930,63,5620,3860,117);
        qf_box(e,g,qf_steel,0,2000,129,117,4000,45);
        let s= -1;
        while s<=1 {
            qf_box(e,g,qf_gold,s*2920,1920,98,160,3840,137);
            qf_box(e,g,qf_lamp,s*2790,2930,142,41,1610,65);
            qf_face(e,g,qf_hatch,s*1450,1020,143,2670,255,0);s=s+2;
        }
        qf_box(e,g,qf_coal,0,5410,947,8210,2060,266);
        let sign=qf_north;if z>0 {sign=qf_south;}
        qf_face(e,g,sign,0,5410,1090,8020,1860,0);
    }
    return 1;
}
fn qf_roof(e) {
    qf_wall(e,0,-21000,0,6);qf_wall(e,0,21000,180000,6);
    qf_wall(e,-16000,0,90000,7);qf_wall(e,16000,0,-90000,7);
    qf_box(e,0,qf_coal,0,11600,0,32900,400,42600);
    let i= -3;
    while i<=3 {
        let z=i*6000;
        qf_box(e,0,qf_iron,0,11020,z,32000,540,470);
        qf_box(e,0,qf_steel,0,9250,z,32000,260,500);
        let k=0;
        while k<16 {
            let b=qf_box(e,0,qf_iron,k*2000-15000,10130,z,2490,182,242);
            qf_tilt(e,b,38500*(1-2*(k%2)));k=k+1;
        }
        let s= -1;
        while s<=1 {
            qf_box(e,0,qf_lamp,s*8980,9080,z,6500,84,252);
            let arm=qf_box(e,0,qf_iron,s*14500,8170,z,3830,335,462);
            qf_tilt(e,arm,-s*39000);s=s+2;
        }
        i=i+1;
    }
    let s= -1;
    while s<=1 {
        qf_box(e,0,qf_iron,s*8430,8530,0,830,981,42000);
        qf_box(e,0,qf_orange,s*8430,8100,0,1060,203,42000);
        qf_box(e,0,qf_steel,s*3690,9950,0,624,803,42000);
        s=s+2;
    }
    return 1;
}

// Each furnace is backed against the wall and occupies a solid refractory
// plinth. The tap opens directly onto a grated casting line.
fn qf_furnace(e,side,z) {
    let x=side*14000;
    let g=qf_group(e,x,0,z,-side*90000);
    quay_wall(x,z,2000,2540,7450);
    qf_shadow=1;
    qf_box(e,g,qf_coal,0,3570,-240,5040,7140,3520);
    qf_shadow=0;
    qf_box(e,g,qf_iron,0,1870,1420,4820,3700,612);
    qf_box(e,g,qf_orange,0,4920,1490,4930,2120,537);
    qf_box(e,g,qf_coal,0,1240,1680,3550,2380,227);
    qf_box(e,g,qf_fire,0,1060,1802,3030,2090,64);
    qf_box(e,g,qf_whitehot,0,260,1843,2790,511,61);
    let s= -1;
    while s<=1 {
        qf_box(e,g,qf_iron,s*2140,3150,1760,471,6300,360);
        qf_box(e,g,qf_steel,s*2140,3120,1950,166,6110,82);
        qf_box(e,g,qf_gold,s*2240,1020,1910,510,2040,142);
        qf_box(e,g,qf_coal,s*2490,3200,0,97,6240,3430);
        qf_box(e,g,qf_hot,s*2500,1020,0,61,195,3110);
        qf_piece(e,g,qf_steel,engine_drum(e,638,0,3750,12,16),s*1270,9140,-350);
        qf_box(e,g,qf_hot,s*2460,4720,1440,126,1260,140);
        s=s+2;
    }
    let i= -3;
    while i<=3 {
        qf_box(e,g,qf_coal,i*433,1180,1910,91,1780,154);
        qf_box(e,g,qf_iron,i*461,4910,1780,289,1660,113);
        qf_box(e,g,qf_hot,i*461,4900,1840,146,1320,39);i=i+1;
    }
    qf_box(e,g,qf_coal,0,3510,1640,4980,409,680);
    qf_face(e,g,qf_hatch,0,3510,1990,4840,280,0);
    qf_box(e,g,qf_steel,0,2630,1740,3610,495,360);
    qf_box(e,g,qf_hot,0,2360,1920,3100,91,104);
    return 1;
}

// Travelling bridge and pivoting ladle. The molten stream falls into the
// mould in the middle of the central block, visible from both spawns.
fn qf_pour(e) {
    let g=qf_group(e,0,0,-600,0);
    quay_wall(0,-600,1830,1350,1960);
    qf_shadow=1;
    qf_box(e,g,qf_iron,0,980,0,3450,1920,2540);
    qf_shadow=0;
    qf_box(e,g,qf_coal,0,260,0,3660,520,2700);
    qf_box(e,g,qf_steel,0,1820,0,3650,280,2700);
    qf_box(e,g,qf_hot,0,1510,0,3570,154,2640);
    qf_box(e,g,qf_fire,0,1941,0,3160,61,2200);
    qf_box(e,g,qf_gold,0,7770,0,18100,931,1760);
    qf_box(e,g,qf_iron,0,7190,0,18170,270,1820);
    qf_box(e,g,qf_coal,930,6870,0,5370,446,2140);
    let s= -1;
    while s<=1 {
        qf_face(e,g,qf_hatch,0,830,s*1290,3180,352,(1-s)*90000);
        qf_face(e,g,qf_name,0,7590,s*940,6610,1560,(1-s)*90000);
        qf_box(e,g,qf_lamp,s*6050,6960,0,2110,137,436);
        qf_box(e,g,qf_iron,1240,5590,s*1280,395,2370,246);
        qf_box(e,g,qf_steel,1240,5630,s*1410,150,2170,102);
        let axle=qf_piece(e,g,qf_gold,engine_drum(e,372,0,337,29,20),1240,4570,s*1310);
        engine_rotation(e,axle,90000,0,0);
        s=s+2;
    }
    let pot=qf_group(e,1240,4570,-600,0);qf_tilt(e,pot,52800);
    qf_piece(e,pot,qf_coal,engine_drum(e,1140,0,1890,130,24),0,0,0);
    qf_piece(e,pot,qf_orange,engine_drum(e,1170,0,1110,39,24),0,0,0);
    qf_piece(e,pot,qf_fire,engine_drum(e,1080,0,97,26,24),0,944,0);
    s= -1;
    while s<=1 {
        qf_piece(e,pot,qf_steel,engine_drum(e,1190,0,190,20,24),0,s*761,0);
        qf_piece(e,pot,qf_hot,engine_drum(e,1176,0,62,9,24),0,s*612,0);s=s+2;
    }
    qf_box(e,pot,qf_fire,-1060,943,0,577,117,524);
    qf_piece(e,g,qf_fire,engine_drum(e,250,0,2540,27,13),-251,3210,0);
    qf_piece(e,g,qf_whitehot,engine_drum(e,134,0,2340,12,12),-380,3110,0);
    let i=0;
    while i<37 {
        let a=i*137500;let r=315+qf_noise(i,4)*3;
        let n=qf_box(e,g,qf_whitehot,-251+r*fixed3_cos(a)/1000000,2070+qf_noise(i,9)*3,
                     r*fixed3_sin(a)/1000000,19,32+qf_noise(i,7)/3,19);
        engine_rotation(e,n,0,-a,-34000);i=i+1;
    }
    return 1;
}

// Freestanding die presses form offset islands between the two casting
// lines. The paired hydraulic rams are recessed within a solid backplate.
fn qf_press(e,x,z,turn,paint) {
    let g=qf_group(e,x,0,z,turn*90000);
    if turn {quay_wall(x,z,1070,2200,3080);}
    else {quay_wall(x,z,2200,1070,3080);}
    qf_shadow=1;
    qf_box(e,g,qf_iron,0,1510,0,4250,3000,1640);
    qf_shadow=0;
    qf_box(e,g,paint,0,2560,0,4400,1040,2110);
    qf_box(e,g,qf_coal,0,285,0,4400,570,2140);
    let s= -1;
    while s<=1 {
        qf_box(e,g,paint,0,730,s*865,4140,432,317);
        qf_box(e,g,qf_coal,0,1350,s*834,3850,1380,116);
        qf_face(e,g,qf_hatch,0,792,s*1028,3820,221,(1-s)*90000);
        qf_box(e,g,qf_coal,0,2540,s*1050,1240,598,26);
        qf_box(e,g,qf_lamp,0,2530,s*1065,740,83,10);
        qf_box(e,g,qf_steel,s*2110,1320,0,146,2240,1640);
        qf_box(e,g,qf_iron,s*2180,1400,0,40,950,1250);
        let k2= -2;
        while k2<=2 {
            qf_box(e,g,qf_coal,s*2200,1400+k2*156,0,18,77,1020);
            k2=k2+1;
        }
        qf_face(e,g,qf_hatch,s*2203,2140,0,1620,172,s*90000);
        qf_box(e,g,qf_coal,s*2200,2670,0,18,240,1060);
        qf_box(e,g,qf_lamp,s*2210,2670,0,10,72,820);
        let k= -1;
        while k<=1 {
            qf_piece(e,g,qf_steel,engine_drum(e,136,0,1100,10,10),k*1040,1460,s*925);
            qf_box(e,g,qf_iron,k*1040,1820,s*908,455,398,315);
            k=k+1;
        }
        qf_box(e,g,qf_iron,0,1040,s*897,3600,137,311);
        s=s+2;
    }
    return 1;
}

// Strapped stacks of cast billets, either crouch cover or standing cover.
fn qf_stack(e,x,z,tall) {
    let h=1120+960*tall;
    quay_wall(x,z,1000,870,h);
    let g=qf_group(e,x,0,z,0);
    qf_shadow=1;
    qf_box(e,g,qf_coal,0,h/2,0,1930,h-50,1680);
    qf_shadow=0;
    let i=0;
    while i<4+tall*4 {
        qf_box(e,g,qf_steel,0,262+i*240,0,1990,196,1700);i=i+1;
    }
    let s= -1;
    while s<=1 {
        qf_box(e,g,qf_gold,s*612,h/2,0,112,h,1740);
        qf_box(e,g,qf_iron,0,96,s*672,1990,192,218);
        qf_box(e,g,qf_iron,0,h/2,s*850,312,258,33);
        qf_box(e,g,qf_milk,0,h/2+40,s*864,189,64,12);s=s+2;
    }
    return 1;
}

fn quay_foundry(e) {
    qf_ok=1;qf_shadow=0;
    if !qf_materials(e) {return 0;}
    engine_background(e,0x243849);engine_sun(e,320,1000,245,565,839);
    engine_sun_colour(e,0xe2edff);
    engine_emitter(e,0,-10900,1360,5400,0xff3905,9400,1420,2130);
    engine_emitter(e,1,10900,1360,-8800,0xff3905,9400,1420,2130);
    engine_emitter(e,2,-350,3040,550,0xff5009,8600,930,1760);
    engine_emitter(e,3,-350,3040,-1770,0xff5009,8600,930,1760);
    qf_apron(e);qf_roof(e);qf_pour(e);
    qf_furnace(e,-1,5400);qf_furnace(e,1,-8800);
    qf_press(e,-5000,11000,0,qf_orange);qf_press(e,5900,10400,0,qf_orange);
    qf_press(e,-4900,-14150,0,qf_blue);qf_press(e,5700,-12800,0,qf_blue);
    qf_press(e,-6620,-700,1,qf_blue);qf_press(e,6570,2410,1,qf_orange);
    qf_press(e,-11200,-8520,0,qf_blue);qf_press(e,12500,9150,0,qf_orange);
    qf_stack(e,-3650,7480,0);qf_stack(e,3970,7470,1);
    qf_stack(e,-10990,11220,1);qf_stack(e,12900,12720,0);
    qf_stack(e,-8700,3320,0);qf_stack(e,11600,1190,1);
    qf_stack(e,-4240,-5320,1);qf_stack(e,5000,-4740,0);
    qf_stack(e,-11000,-13100,0);qf_stack(e,11500,-14550,1);
    qf_stack(e,2720,-7200,1);qf_stack(e,-4200,3660,0);
    return qf_ok;
}
