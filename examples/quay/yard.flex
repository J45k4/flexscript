import "engine";

// Laituri 09. All dimensions in millimetres. Every solid on the apron is
// placed and registered together. The skyline lives outside the perimeter.
global qy_error=0;
global qy_exterior=0;
global qy_paint=0;
global qy_steel=0;
global qy_iron=0;
global qy_ivory=0;
global qy_amber=0;
global qy_red=0;
global qy_glass=0;
global qy_wood=0;
global qy_mark=0;
global qy_wire=0;
global qy_sheet=0;
global qy_badge=0;
global qy_number=0;

fn qy_node(e,g,mesh,m,x,y,z) {
    let n=engine_add(e,g,mesh,m);
    if !mesh || !m || !n || !engine_position(e,n,x,y,z) {qy_error=1;}
    if qy_exterior {engine_flags(e,n,ENGINE_NO_SHADOW);}
    return n;
}
fn qy_box(e,g,m,x,y,z,w,h,d) {
    return qy_node(e,g,engine_box(e,w,h,d),m,x,y,z);
}
fn qy_group(e,x,y,z,a) {
    let g=engine_group(e,0);
    if !g || !engine_position(e,g,x,y,z) || !engine_rotation(e,g,0,a,0) {qy_error=1;}
    return g;
}
fn qy_beam(e,g,m,x,y,xx,yy,z,t) {
    let dx=xx-x;let dy=yy-y;
    let n=qy_box(e,g,m,(x+xx)/2,(y+yy)/2,z,fixed3_root(dx*dx+dy*dy),t,t);
    engine_rotation(e,n,0,0,fixed3_atan2_mdeg(dy,dx));return n;
}
fn qy_hash(x,y) {
    let n=(x*92837111+y*689287499+31741)&0x7fffffff;
    n=((n^(n>>13))*1103515245)&0x7fffffff;
    return (n^(n>>16))&255;
}
fn qy_grain(x,y,k) {
    let i=x/k;let j=y/k;let a=x%k;let b=y%k;
    let next=i+1;if next*k==512 {next=0;}
    return ((qy_hash(i,j)*(k-a)+qy_hash(next,j)*a)*(k-b)+
            (qy_hash(i,j+1)*(k-a)+qy_hash(next,j+1)*a)*b)/(k*k);
}
fn qy_pixel(p,rgb,d) {
    store8(p,render__limit((rgb>>16)+d,0,255));
    store8(p+1,render__limit(((rgb>>8)&255)+d,0,255));
    store8(p+2,render__limit((rgb&255)+d,0,255));store8(p+3,255);return 1;
}
// Six-row stencil. The shipping marks follow the folds in the metal.
fn qy_letter(code,x,y) {
    if x<0 || y<0 || x>=4 || y>=6 {return 0;}
    return (code>>(23-4*y-x))&1;
}
fn qy_logo(x,y) {
    if x<24 || x>485 || y<62 || y>=182 {return 0;}
    if x<132 {
        let u=x-24;let v=y-62;
        return u+v/2>51 && u+v/2<152 && (u+v/2)%34<23;
    }
    if x<151 {return 0;}
    let i=(x-151)/17;let j=(y-62)/20;
    return qy_letter(0x699f99,i,j) || qy_letter(0x99f999,i-5,j) ||
           qy_letter(0xf66666,i-10,j) || qy_letter(0xf6666f,i-15,j);
}
fn qy_stencil(x,y,rgb) {
    let cream=0xfff6dc;let ink=0x203945;
    // Load plates and reflective tabs on the bottom rail.
    if y>220 && y<233 && (x+28)%112<34 {return cream;}
    if x>437 && x<494 && y>20 && y<60 {
        if x>442 && x<489 && (y-20)%8<4 {return cream;}
        return ink;
    }
    if rgb==0x186371 {
        if qy_logo(x,y) {return cream;}
    }else if rgb==0xe29b2f {
        let u=x-118;let v=y-46;
        if u>0 && v>0 && u<283 && v<152 {
            if u<6 || v<6 || u>276 || v>145 {return ink;}
            let a=(u-22)/16;let b=(v-24)/17;
            if u>=22 && v>=24 && (qy_letter(0xe99e88,a,b) ||
               qy_letter(0x699996,a-5,b) || qy_letter(0x69971e,a-10,b)) {return ink;}
        }
    }else {
        // A white compass rose and two thin waterlines on the red fleet.
        let dx=render__abs(x-256);let dy=render__abs(y-125);
        let r=dx*dx+dy*dy;
        if r>3969 && r<5329 {return cream;}
        if dx*3+dy<90 || dx+dy*3<90 {return cream;}
        if dy>4 && dy<13 && dx>95 && dx<206 {return cream;}
    }
    return rgb;
}
fn qy_map(e,kind,rgb) {
    let w=512;let h=256;
    if !kind {h=512;}
    let data=engine_buffer(w*h*4);if !data {qy_error=1;return 0;}
    let i=0;
    while i<w*h {
        let x=i%w;let y=i/w;let p=data+i*4;let c=rgb;
        let grain=qy_hash(x,y);let d=(grain-128)/9;
        if !kind {
            d=(grain-128)/5+(qy_grain(x,y,12)-128)/7+(qy_grain(x,y,64)-128)/6;
            if grain<14 {d=d-29;}
            if x<2 || y<2 {d=d-40;}
            if (x+y/7)%267<42 {d=d-12;}
        }else if kind==1 {
            d=d+(qy_grain(x,y,32)-128)/10;
            if y>194 {d=d-(y-194)/3;}
            if qy_hash(x,y/50)<30 {d=d-12;}
        }else if kind==2 {
            d=(grain-128)/10+(qy_grain(x/6,y,5)-128)/4;
            if y%52<3 {d=d-60;}
        }else if kind==3 {
            d=(qy_grain(x/6,y,4)-128)/3+(grain-128)/13;
            if d>38 {d=d+57;}
        }else if kind==4 {
            qy_pixel(p,c,d);
            if (x+y)%32>=3 && (x+256-y)%32>=3 {store8(p+3,0);}
        }else if kind==5 {
            if grain>5 {c=qy_stencil(x,y,rgb);}
            if y>218 {d=d-(y-218);}
            if grain<34 && (y<8 || y>247 || x<6 || x>505) {c=0x8c4c32;}
            if qy_hash(x,y/70)<26 {d=d-14;}
        }else {
            let a=(x-76)/40;let b=(y-26)/34;
            if x>=76 && y>=26 && (qy_letter(0x699996,a,b) || qy_letter(0x69971e,a-5,b)) {c=0xfff7dc;}
            if x<12 || y<12 || x>=500 || y>=244 {c=0xfeb039;}
        }
        if kind!=4 {qy_pixel(p,c,d);}
        i=i+1;
    }
    let t=engine_texture(e,data,w,h);engine_buffer_free(data,w*h*4);
    if !t {qy_error=1;}return t;
}
fn qy_sky(e) {
    let bytes=512*256*24;let data=engine_buffer(bytes);if !data {return 0;}
    let i=0;
    while i<512*256 {
        let x=i%512;let y=i/512;let p=data+i*24;
        let a=render__limit(y-84,0,44);
        // Wrap each octave at the panorama seam. Fade both poles to
        // a uniform colour so rays meeting there agree at every yaw.
        if x==511 {x=0;}
        let cloud=render__limit(qy_grain(x,y*3,16)+qy_grain(x,y*2,8)/2+
                                qy_grain(x,y*2,4)/4+qy_grain(x,y,2)/9-231,0,140);
        cloud=cloud*render__limit(y,0,48)/48;
        let r=6600+a*a*18+cloud*265;let g=17300+a*a*14+cloud*230;
        let b=32000+a*a*8+cloud*190;
        if y>128 {
            let t=render__limit(y-128,0,9);
            r=r+(13900-r)*t/9;g=g+(16200-g)*t/9;b=b+(17400-b)*t/9;
        }
        store64(p,r);store64(p+8,g);store64(p+16,b);i=i+1;
    }
    let ok=engine_environment(e,data,512,256);engine_buffer_free(data,bytes);
    return ok && engine_sky(e,0,0,1150) && engine_background(e,0xaccfe4) &&
           engine_sun(e,-660,840,410,470,1130) && engine_sun_colour(e,0xffe6c6) &&
           engine_sun_radius(e,18);
}
// Flat strips and sloping folds have separate normals but continuous UVs.
fn qy_fold(e) {
    let count=20*4*6;let data=engine_buffer(count*32);if !data {return 0;}
    let i=0;
    while i<count {
        let k=i%6;let j=i/6;let edge=j+(k==1 || k==2 || k==5);
        let top=k==0 || k==1 || k==4;
        let x=edge/4*290-2900;let z=0;let a=edge%4;
        if a==1 {x=x+91;}
        if a==2 {x=x+145;z=42;}
        if a==3 {x=x+236;z=42;}
        let nx=0;let nz=1000;
        if j%4==1 {nx= -614;nz=789;}
        if j%4==3 {nx=614;nz=789;}
        engine_vertex(data,i,x,top*2360-1180,z,nx,0,nz,(x+2900)*1000/5800,(1-top)*1000);
        i=i+1;
    }
    let id=engine_mesh(e,data,count);engine_buffer_free(data,count*32);return id;
}
fn qy_skin(e,rgb) {return engine_pbr(e,0xffffff,140,670,55,0,qy_map(e,5,rgb));}
fn qy_enamel(e,rgb) {return engine_pbr(e,rgb,185,610,75,0,qy_paint);}
fn qy_container(e,x,z,turn,skin,rgb,stack) {
    let angle=0;if turn {angle=90000;}
    let g=qy_group(e,x,stack*2590,z,angle);let m=qy_enamel(e,rgb);
    qy_box(e,g,m,0,1295,0,5850,2490,2330);
    let s= -1;
    while s<=1 {
        let side=qy_node(e,g,qy_sheet,skin,0,1295,s*1167);
        if s<0 {engine_rotation(e,side,0,180000,0);}
        let t= -1;
        while t<=1 {
            qy_box(e,g,m,0,1295+t*1227,s*1165,6000,136,104);
            qy_box(e,g,m,s*2940,1295,t*1142,123,2580,150);
            qy_box(e,g,qy_iron,s*2980,1295+t*1215,0,86,125,2400);
            qy_box(e,g,m,s*2945,1295,t*537,71,2260,1040);
            qy_box(e,g,qy_steel,s*3000,1295,t*755,45,2300,52);
            qy_box(e,g,qy_steel,s*3000,1295,t*210,45,2300,52);
            qy_box(e,g,qy_iron,s*3010,1030,t*475,60,74,586);
            qy_box(e,g,qy_ivory,s*3015,1900,t*476,28,192,340);
            qy_box(e,g,qy_iron,s*3030,1930,t*476,14,55,247);
            qy_box(e,g,qy_amber,s*3015,1650,t*476,28,97,340);
            qy_box(e,g,qy_iron,s*3000,2240,t*986,62,116,238);
            qy_box(e,g,qy_iron,s*3000,420,t*986,62,116,238);
            qy_box(e,g,qy_steel,s*2940,130,t*1150,177,183,146);
            qy_box(e,g,qy_steel,s*2940,2460,t*1150,177,183,146);
            t=t+2;
        }
        s=s+2;
    }
    return g;
}
fn qy_hold(e,x,z,turn,skin,rgb,high) {
    qy_container(e,x,z,turn,skin,rgb,0);
    if high {qy_container(e,x,z,turn,qy_badge,0x186371,1);}
    let w=3040;let d=1220;if turn {w=1220;d=3040;}
    quay_wall(x,z,w,d,2590*(1+high));return 1;
}

// Wooden cargo cases with galvanised edge bands and diagonal bracing.
fn qy_cases(e,x,z,levels) {
    let n=0;
    while n<levels {
        let g=qy_group(e,x,550+1100*n,z,n*90000);
        qy_box(e,g,qy_wood,0,0,0,1270,996,1270);
        let s= -1;
        while s<=1 {
            qy_box(e,g,qy_wood,0,s*492,0,1334,116,1334);
            let t= -1;
            while t<=1 {
                qy_box(e,g,qy_iron,s*621,0,t*621,108,1104,108);
                t=t+2;
            }
            qy_beam(e,g,qy_wood,-555,-409,555,409,s*651,90);
            let brace=qy_beam(e,g,qy_wood,-555,-409,555,409,0,90);
            engine_position(e,brace,s*651,0,0);
            engine_rotation(e,brace,0,-53600,90000);
            qy_box(e,g,qy_ivory,-310,250,s*642,310,196,20);
            qy_box(e,g,qy_iron,-310,268,s*657,224,53,18);
            s=s+2;
        }
        n=n+1;
    }
    quay_wall(x,z,690,690,levels*1100);return 1;
}
fn qy_grate(e,x,z) {
    qy_box(e,0,qy_iron,x,2,z,660,5,442);
    let i= -4;
    while i<=4 {
        qy_box(e,0,qy_steel,x+66*i,6,z,30,4,410);i=i+1;
    }
    return 1;
}
fn qy_road(e) {
    let asphalt=engine_pbr(e,0x899093,40,866,0,0,qy_map(e,0,0xdedddb));
    let slab=engine_plane(e,5700,5500,5,5);
    let i=0;
    while i<48 {
        qy_node(e,0,slab,asphalt,(i%6)*5700-14250,0,(i/6)*5500-19250);i=i+1;
    }
    let s= -1;
    while s<=1 {
        qy_box(e,0,qy_mark,s*3260,1,0,122,3,42000);
        qy_box(e,0,qy_mark,s*14880,1,0,96,3,42000);
        i= -3;
        while i<=3 {
            qy_box(e,0,qy_mark,s*4640,1,i*5750,2480,3,94);
            qy_box(e,0,qy_mark,s*13500,1,i*5750,2480,3,94);
            i=i+1;
        }
        i=0;
        while i<9 {
            let slant=qy_box(e,0,qy_mark,s*9750,1,14400+i*430,4870,3,127);
            engine_rotation(e,slant,0,23500*s,0);i=i+1;
        }
        qy_grate(e,s*2760,10700);qy_grate(e,s*2760,-9200);
        s=s+2;
    }
    i= -6;
    while i<=6 {
        if i!=4 && i!= -4 {qy_box(e,0,qy_ivory,0,1,i*3100,106,3,1410);}
        i=i+1;
    }
    s= -1;
    while s<=1 {
        let arm=qy_box(e,0,qy_ivory,s*312,1,11900,954,3,190);
        engine_rotation(e,arm,0,-45000*s,0);
        qy_box(e,0,qy_ivory,s*570,1,15390,960,3,135);
        s=s+2;
    }
    qy_box(e,0,qy_ivory,0,1,12360,189,3,1430);
    return 1;
}
// Bolt-down curb, rails and wire screen around the safe play area.
fn qy_fence(e,x,z,angle,bays) {
    let g=qy_group(e,x,0,z,angle);let width=bays*2000;
    qy_box(e,g,qy_steel,0,170,0,width,340,350);
    qy_box(e,g,qy_iron,0,2140,0,width,72,65);
    let screen=engine_plane(e,2000,1780,1,1);
    let i=0;
    while i<=bays {
        let u=i*2000-width/2;
        qy_box(e,g,qy_iron,u,1310,0,88,2040,88);
        if i<bays {
            let mesh=qy_node(e,g,screen,qy_wire,u+1000,1230,0);
            engine_rotation(e,mesh,90000,0,0);
            if !(i%3) {qy_box(e,g,qy_amber,u+1000,190,0,1940,188,362);}
        }
        i=i+1;
    }
    return 1;
}
// Portal crane on an outlying wharf.
fn qy_crane(e,x,z,angle,scale) {
    let g=qy_group(e,x,0,z,angle);
    engine_scale(e,g,scale);
    qy_box(e,g,qy_iron,0,-1030,0,13200,2000,5250);
    qy_box(e,g,qy_steel,0,-44,0,13240,170,5310);
    let s= -1;
    while s<=1 {
        qy_beam(e,g,qy_amber,s*3820,0,s*860,8580,0,832);
        qy_box(e,g,qy_iron,s*3730,290,0,2030,870,2540);
        qy_beam(e,g,qy_amber,s*1920,10600,0,16320,0,324);
        qy_beam(e,g,qy_iron,0,16210,15600,10820,s*434,75);
        qy_beam(e,g,qy_iron,0,16210,-6280,10820,s*434,75);
        qy_box(e,g,qy_red,5440,10170+s*610,0,23700,235,1220);
        qy_box(e,g,qy_iron,12000+s*410,7510,0,66,4320,66);
        s=s+2;
    }
    qy_box(e,g,qy_amber,0,7060,0,4600,550,2550);
    qy_box(e,g,qy_amber,-1180,9100,0,4620,1640,2820);
    qy_box(e,g,qy_iron,-5830,9210,0,2040,1720,2680);
    qy_box(e,g,qy_ivory,1840,8530,0,2120,1700,1940);
    qy_box(e,g,qy_glass,1840,8810,0,2220,893,2000);
    qy_box(e,g,qy_amber,12000,5310,0,3740,272,1510);
    qy_box(e,g,qy_iron,12000,9430,0,1580,410,1420);
    let i=0;
    while i<24 {
        let y=9560+(i%2)*1220;
        qy_beam(e,g,qy_amber,-6400+i*985,y,-5415+i*985,20340-y,384,146);
        i=i+1;
    }
    return 1;
}
fn qy_silos(e) {
    qy_box(e,0,qy_iron,-1500,-890,-30300,42300,1770,15500);
    let i=0;
    while i<4 {
        let x= -19800+4020*i;let h=9900+800*(i%3);
        qy_node(e,0,engine_drum(e,1870,0,h,270,24),qy_ivory,x,h/2,-33800);
        qy_node(e,0,engine_drum(e,1890,0,870,12,24),qy_red,x,h-1720,-33800);
        qy_node(e,0,engine_drum(e,1890,0,170,12,24),qy_red,x,h-2430,-33800);
        qy_box(e,0,qy_iron,x+920,h/2,-32100,112,h,112);
        qy_box(e,0,qy_steel,x,h,-33800,1060,880,820);i=i+1;
    }
    qy_box(e,0,qy_iron,-13770,12200,-33800,15110,220,610);
    qy_box(e,0,qy_steel,-13770,12870,-33800,15110,100,610);
    i= -7;
    while i<=7 {qy_box(e,0,qy_steel,-13770+i*1000,12550,-33800,100,630,610);i=i+1;}
    return 1;
}
fn qy_shed(e,x,z,angle) {
    let g=qy_group(e,x,0,z,angle);
    qy_box(e,g,qy_enamel(e,0x4f707b),0,3630,0,21300,7370,6600);
    qy_box(e,g,qy_ivory,0,7070,0,21520,533,6740);
    qy_box(e,g,qy_iron,0,7430,0,21700,212,7000);
    qy_box(e,g,qy_glass,0,5650,3300,20700,1320,100);
    qy_box(e,g,qy_steel,0,5650,3380,20700,96,82);
    let i= -10;
    while i<=10 {
        qy_box(e,g,qy_steel,i*1020,5650,3380,88,1460,97);i=i+1;
    }
    i= -1;
    while i<=1 {
        let u=i*6440;
        qy_box(e,g,qy_iron,u,2060,3310,4830,4120,120);
        qy_box(e,g,qy_steel,u,2000,3390,4420,4000,72);
        qy_box(e,g,qy_ivory,u,4320,3750,5040,136,1350);
        let row=0;
        while row<8 {
            qy_box(e,g,qy_iron,u,220+row*472,3430,4420,32,28);row=row+1;
        }
        qy_box(e,g,qy_amber,u-2500,830,3760,216,1660,216);
        qy_box(e,g,qy_amber,u+2500,830,3760,216,1660,216);
        i=i+1;
    }
    let sign=qy_node(e,g,engine_plane(e,4600,2300,2,2),qy_number,0,5990,3540);
    engine_rotation(e,sign,90000,0,0);
    return 1;
}
fn qy_poles(e,x,z,angle) {
    let g=qy_group(e,x,0,z,angle);
    let i=0;
    while i<4 {
        let u=i*11500-17250;
        qy_box(e,g,qy_iron,u,4130,0,192,8260,192);
        qy_box(e,g,qy_iron,u,7580,0,230,202,1780);
        qy_box(e,g,qy_amber,u,8230,0,1100,230,1270);
        qy_box(e,g,qy_ivory,u,8050,0,978,148,1280);
        if i<3 {
            let k=0;
            while k<6 {
                let v=u+k*11500/6;
                let y=6710+93*(k-3)*(k-3);let yy=6710+93*(k-2)*(k-2);
                qy_beam(e,g,qy_iron,v,y,v+1917,yy,-701,29);
                qy_beam(e,g,qy_iron,v,y,v+1917,yy,701,29);
                k=k+1;
            }
        }
        i=i+1;
    }
    return 1;
}

// Coaster moored beyond the western fence. The windows are repeated
// instances, with a second tier on the navigation bridge.
fn qy_coaster(e) {
    let g=qy_group(e,-43200,0,-6400,90000);
    qy_box(e,g,qy_iron,0,370,0,29000,2210,5700);
    qy_box(e,g,qy_red,0,1170,0,29120,230,5730);
    qy_box(e,g,qy_steel,0,1540,0,29200,170,5820);
    qy_box(e,g,qy_ivory,-9250,3140,0,6160,3130,4740);
    qy_box(e,g,qy_ivory,-8900,5290,0,7190,1250,5400);
    qy_box(e,g,qy_iron,-8900,5980,0,7560,171,5650);
    qy_box(e,g,qy_amber,-11800,6980,0,1340,1980,1630);
    qy_box(e,g,qy_iron,-11800,8010,0,1410,430,1680);
    qy_box(e,g,qy_ivory,-8150,7880,0,152,4310,152);
    qy_box(e,g,qy_ivory,-8150,8740,0,2380,115,152);
    qy_box(e,g,qy_red,-8150,10030,0,290,300,290);
    let i=0;
    while i<8 {
        qy_box(e,g,qy_glass,-11900+i*865,5390,2700,753,608,88);
        qy_box(e,g,qy_glass,-11650+i*700,3930,2370,390,535,88);
        i=i+1;
    }
    i=0;
    while i<5 {
        let m=qy_red;if i%2 {m=qy_steel;}
        qy_box(e,g,m,-3040+i*3700,2410,0,3530,1610,4350);
        qy_box(e,g,qy_iron,-3040+i*3700,3250,0,3530,132,4410);
        i=i+1;
    }
    qy_box(e,g,qy_ivory,13000,3800,0,126,4800,126);
    qy_beam(e,g,qy_iron,-8150,9510,13000,6140,0,53);
    return 1;
}

fn qy_water(e) {
    let sea=engine_pbr(e,0xffffff,350,380,150,0,qy_map(e,3,0x35768b));
    let tile=engine_wrap(e,sea,ENGINE_REPEAT,ENGINE_REPEAT);
    let data=engine_buffer(192);if !data {qy_error=1;return 0;}
    let i=0;
    while i<6 {
        let x=i==1 || i==2 || i==5;let z=i==1 || i==4 || i==5;
        engine_vertex(data,i,135000*x-67500,0,135000*z-67500,0,1000,0,x*6000,z*14000);
        i=i+1;
    }
    let mesh=engine_mesh(e,data,6);engine_buffer_free(data,192);
    return qy_node(e,0,mesh,tile,0,-730,0);
}

fn quay_yard(e) {
    qy_error=0;qy_exterior=1;
    if !qy_sky(e) {return 0;}
    qy_paint=qy_map(e,1,0xf2f1e9);
    qy_steel=engine_pbr(e,0x909da1,520,510,0,0,qy_paint);
    qy_iron=qy_enamel(e,0x273c44);
    qy_ivory=qy_enamel(e,0xefe9d4);qy_red=qy_enamel(e,0xc35337);
    qy_amber=qy_enamel(e,0xf7a832);
    qy_glass=engine_pbr(e,0x254557,640,240,200,0,0);
    qy_wood=engine_pbr(e,0xd1a374,0,880,0,0,qy_map(e,2,0xf0e3c9));
    qy_mark=engine_pbr(e,0xf8b536,0,850,0,0,qy_paint);
    qy_wire=engine_cutout(e,engine_pbr(e,0xffffff,300,740,0,0,qy_map(e,4,0x485a60)),96);
    qy_number=engine_pbr(e,0xffffff,70,710,0,150,qy_map(e,6,0x11495e));
    qy_sheet=qy_fold(e);
    qy_badge=qy_skin(e,0x186371);
    let orange=qy_skin(e,0xbc462a);let yellow=qy_skin(e,0xe29b2f);
    qy_water(e);qy_coaster(e);
    qy_box(e,0,qy_iron,0,-845,25960,36000,1690,9000);
    qy_box(e,0,qy_iron,-17300,-845,0,1320,1690,44100);
    qy_road(e);
    qy_fence(e,0,-21400,0,17);qy_fence(e,0,21400,180000,17);
    qy_fence(e,-16400,0,90000,21);qy_fence(e,16400,0,-90000,21);
    qy_shed(e,4400,-27200,0);qy_shed(e,1460,26500,180000);
    qy_silos(e);
    qy_crane(e,-13400,-25300,0,1000);
    qy_crane(e,20700,3400,90000,850);
    qy_crane(e,-31400,10000,-90000,720);
    qy_poles(e,-17300,0,90000);qy_poles(e,2200,-22300,0);

    // Keep a sight line along the central dashed lane. Side runs join it
    // between staggered steel stacks and lower single-case cover.
    qy_exterior=0;
    qy_hold(e,-5200,9800,1,qy_badge,0x186371,0);
    qy_hold(e,6650,11200,0,orange,0xbc462a,0);
    qy_hold(e,-11300,4000,0,orange,0xbc462a,1);
    qy_hold(e,8900,2500,1,yellow,0xe29b2f,1);
    qy_hold(e,-4830,-2900,0,yellow,0xe29b2f,0);
    qy_hold(e,6400,-7800,0,qy_badge,0x186371,0);
    qy_hold(e,-11200,-11700,1,orange,0xbc462a,1);
    qy_hold(e,-5300,-15900,0,orange,0xbc462a,0);
    qy_hold(e,11900,-15000,1,yellow,0xe29b2f,0);
    qy_cases(e,-3280,6980,1);qy_cases(e,-4730,5940,2);
    qy_cases(e,4210,9200,1);qy_cases(e,5770,9200,2);
    qy_cases(e,12260,12740,1);qy_cases(e,-11300,12120,2);
    qy_cases(e,5830,1310,1);qy_cases(e,4400,1310,2);
    qy_cases(e,-4730,-5170,1);qy_cases(e,4330,-10080,2);
    qy_cases(e,-14130,-3830,2);qy_cases(e,14200,-2610,1);
    qy_cases(e,5780,-16100,1);qy_cases(e,-7350,-13000,1);
    return !qy_error;
}
