// Kasvihuone. Daylight propagation hall, winter garden and seed archive.
import "engine";
import "arena.flex";
import "yard.flex";

global qh_error=0;
global qh_exterior=0;
global qh_chalk=0;
global qh_frame=0;
global qh_metal=0;
global qh_gold=0;
global qh_clay=0;
global qh_water=0;
global qh_lamp=0;
global qh_wood=0;
global qh_window=0;
global qh_foliage=0;
global qh_flower=0;
global qh_fern=0;
global qh_jade=0;
global qh_lime=0;
global qh_shade=0;
global qh_pink=0;
global qh_flame=0;
global qh_label=0;
global qh_panel=0;
global qh_east=0;
global qh_west=0;

fn qh_place(e,g,mesh,mat,x,y,z) {
    let n=engine_add(e,g,mesh,mat);
    if !n || !mesh || !mat || !engine_position(e,n,x,y,z) {qh_error=1;}
    if qh_exterior {engine_flags(e,n,ENGINE_NO_SHADOW);}
    return n;
}
fn qh_group(e,x,y,z,a) {
    let g=engine_group(e,0);
    if !g || !engine_position(e,g,x,y,z) || !engine_rotation(e,g,0,a,0) {qh_error=1;}
    return g;
}
fn qh_box(e,g,m,x,y,z,w,h,d) {return qh_place(e,g,engine_box(e,w,h,d),m,x,y,z);}
fn qh_rail(e,g,m,x,y,u,v,z,w) {
    let dx=u-x;let dy=v-y;
    let n=qh_box(e,g,m,(x+u)/2,(y+v)/2,z,fixed3_root(dx*dx+dy*dy),w,w);
    engine_rotation(e,n,0,0,fixed3_atan2_mdeg(dy,dx));return n;
}
fn qh_round(e,g,m,x,y,z,r,h) {
    return qh_place(e,g,engine_drum(e,r,0,h,en_min(r/2,en_min(25,h/3)),20),m,x,y,z);
}
fn qh_sign(e,g,m,x,y,z,w,h,angle) {
    let n=qh_place(e,g,engine_plane(e,w,h,1,1),m,x,y,z);
    engine_rotation(e,n,90000,angle,0);engine_flags(e,n,ENGINE_NO_SHADOW);return n;
}
// A split leaf above a seed, paired with a compact KASVI wordmark.
fn qh_print(x,y) {
    if x<140 {
        let u=x-69;let v=y-89;let k=render__abs(u);
        if u*u+(y-107)*(y-107)<82 {return 1;}
        if k<4 || k>54 || y<13 || y>94 {return 0;}
        let r=(k-5)*(k-5)+v*v;
        return r<4356 && (k-53)*(k-53)+(v+67)*(v+67)<4356 &&
               render__abs(k+v*2/3)>3;
    }
    let i=(x-141)/14;let j=(y-21)/14;
    if y<21 {return 0;}
    return qy_letter(0x9aca99,i,j) || qy_letter(0x699f99,i-5,j) ||
           qy_letter(0x78611e,i-10,j) || qy_letter(0x999966,i-15,j) ||
           qy_letter(0xf6666f,i-20,j);
}
// The two irrigation districts have their own colour and code.
fn qh_display(x,y,east) {
    let accent=0x9de474;let digit=0x262227;
    if east {accent=0xffac55;digit=0x69124f;}
    if x<12 || y<12 || x>=244 || y>=244 {return 0x41665b;}
    if y<40 || y>217 {return 0x183734;}
    if y<44 || y>213 {return accent;}
    let col=(x-38)/20;let row=(y-58)/19;
    if x>=38 && y>=58 && (qy_letter(0x699996,col,row) ||
                           qy_letter(digit,col-5,row)) {return 0xf3ffde;}
    if x>=38 && x<218 && y>=189 && y<202 && (x-38)%18<14 {
        if x<152+east*34 {return accent;}return 0x284f43;
    }
    return 0x0b2827;
}
// Tile, leaf veins, enamel plate, slotted cedar cover and cabinet labels.
fn qh_map(e,kind) {
    let w=512;let h=512;
    if kind==1 {w=128;h=128;}
    if kind==2 {h=128;}
    if kind>=4 {w=256;h=256;}
    let data=engine_buffer(w*h*4);if !data {qh_error=1;return 0;}
    let i=0;
    while i<w*h {
        let x=i%w;let y=i/w;let hash=qy_hash(x,y);let noise=(hash-128)/11;
        let c=0x9ba6a2;
        if !kind {
            noise=noise+(qy_grain(x,y,48)-128)/7+(qy_grain(x,y,6)-128)/9;
            if (x/128+y/128)%2 {noise=noise-7;}
            if x%128<2 || y%128<2 {c=0x5c7069;}
            else if x%128==2 || y%128==2 {noise=noise+21;}
            if (x%128==9 || x%128==119) && (y%128==9 || y%128==119) {c=0x54645d;}
        }else if kind==1 {
            let k=render__abs(64-x);let vein=(y+96-k/2-k*k/120)%14;
            c=0xf2f9de;noise=noise/2-k/2+y/5-26;
            if vein<3 {noise=noise+18;}
            if k<3 {noise=noise+57;}
        }else if kind==2 {
            c=0x09483c;noise=noise/2;
            if qh_print(x,y) {c=0xf3ffcf;if x<140 {c=0xc9f45d;}}
            if y>113 && y<119 && x>140 && x<478 {c=0xd4e996;}
        }else if kind==3 {
            c=0xc9884d;
            noise=noise+(qy_grain(x,y/8,5)-128)/5+qy_hash(x/32,2)/9;
            if x%32<4 {c=0x4d4230;}else if x%32<6 {noise=noise+31;}
            if (y<20 || y>490) && x%32>12 && x%32<18 {c=0x585f51;}
        }else {c=qh_display(x,y,kind==5);noise=noise/3;}
        qy_pixel(data+i*4,c,noise);i=i+1;
    }
    let tex=engine_texture(e,data,w,h);engine_buffer_free(data,w*h*4);
    if !tex {qh_error=1;}return tex;
}
// Build entire rosettes as shared meshes. Each blade has two independently
// shaded halves, a raised midrib and a drooping tip. The serrated cut on
// alternate rows gives the long fern fronds their distinct silhouette.
fn qh_rosette(e,kind) {
    let leaves=19;let steps=7;
    if kind==1 {leaves=14;steps=17;}
    if kind==2 {leaves=10;steps=5;}
    let count=leaves*steps*12;
    let data=engine_buffer(count*32);if !data {return 0;}
    let i=0;
    while i<count {
        let blade=i/(steps*12);let ring=blade%4;
        let a=blade*137508+qy_hash(blade,3)*52;
        let ca=fixed3_cos(a);let sa=fixed3_sin(a);
        let reach=380+ring*117+qy_hash(blade,4)/2;
        let height=1540-ring*217+qy_hash(blade,7);
        let width=145+qy_hash(blade,2)/4;let bend=1160;
        if kind==1 {width=147;bend=1340;height=1100+qy_hash(blade,5)*2;reach=833+ring*123;}
        if kind==2 {width=126;reach=222+ring*94;height=1100-ring*122;bend=720;}
        let j=0;
        while j<steps*12 {
            let k=j%6;let side=1-2*(j/6%2);
            let edge=k==1 || k==2 || k==5;
            let row=j/12+(k==1 || k==4 || k==5);
            let t=row*1000/steps;
            let r=reach*t/1000;let y=t*(height-bend*t/1000)/1000;
            let spread=width*fixed3_sin(t*180)/1000000;
            if kind==1 && row%2 {spread=spread/3;}
            let delta=edge*side*spread;
            let x=(r*ca-delta*sa)/1000000;let z=(r*sa+delta*ca)/1000000;
            let slope=2*bend*t/1000-height;
            let len=fixed3_root(slope*slope+reach*reach);
            let nx=slope*ca/len/1000-side*sa/3900;
            let nz=slope*sa/len/1000+side*ca/3900;
            engine_vertex(data,i+j,x,y-edge*spread/4,z,nx,reach*1000/len,nz,500+edge*side*500,t);
            j=j+1;
        }
        i=i+steps*12;
    }
    let id=engine_mesh(e,data,count);engine_buffer_free(data,count*32);return id;
}
fn qh_grow(e,g,mesh,m,x,y,z,size,angle) {
    let n=qh_place(e,g,mesh,m,x,y,z);
    if !engine_scale(e,n,size) || !engine_rotation(e,n,0,angle,0) {qh_error=1;}
    return n;
}
fn qh_palm(e,g,x,y,z,h) {
    qh_round(e,g,qh_wood,x,y+h/2,z,154,h);
    let i=0;
    while i<5 && !qh_exterior {
        qh_round(e,g,qh_frame,x,y+h-330-i*h/6,z,172,54);i=i+1;
    }
    qh_grow(e,g,qh_fern,qh_shade,x,y+h-30,z,1620,x*2);
    qh_grow(e,g,qh_fern,qh_jade,x,y+h+110,z,1390,x*3+49000);
    qh_grow(e,g,qh_foliage,qh_lime,x,y+h+155,z,1130,z*4);return 1;
}
fn qh_basket(e,x,z,h) {
    qh_round(e,0,qh_frame,x,(h+10300)/2,z,19,10300-h);
    qh_rail(e,0,qh_frame,x,h,x-436,h-790,z,29);
    qh_rail(e,0,qh_frame,x,h,x+436,h-790,z,29);
    qh_round(e,0,qh_water,x,h-910,z,447,415);
    qh_round(e,0,qh_gold,x,h-752,z,498,110);
    qh_grow(e,0,qh_fern,qh_jade,x,h-731,z,1010,z*44);
    qh_grow(e,0,qh_foliage,qh_lime,x,h-700,z,760,z*31);
    qh_grow(e,0,qh_flower,qh_pink,x,h-475,z,725,z*21);return 1;
}


// Service cabinets below the growing trays are solid cover. Flowers and
// fronds are deliberately low on the central beds to preserve sight lines.
fn qh_bed(e,x,z,w,d,h,kind) {
    quay_wall(x,z,w/2,d/2,h);
    let angle=0;
    if d>w {let t=w;w=d;d=t;angle=90000;}
    let g=qh_group(e,x,0,z,angle);let high=h>1500;
    let enamel=qh_chalk;if kind%3==1 {enamel=qh_water;}
    qh_box(e,g,qh_frame,0,120,0,w-156,240,d-156);
    qh_place(e,g,engine_rounded_box(e,w-60,h-290,d-60,80,2),enamel,0,h/2+40,0);
    qh_box(e,g,qh_frame,0,h-160,0,w-50,90,d-50);
    qh_place(e,g,engine_rounded_box(e,w,130,d,42,2),qh_chalk,0,h-65,0);
    qh_box(e,g,qh_clay,0,h,0,w-200,18,d-200);
    let s= -1;
    while s<=1 {
        qh_box(e,g,qh_panel,0,h/2+13,s*(d/2-36),w-426,h-566,46);
        qh_box(e,g,qh_gold,s*(w/2-152),h/2+13,0,62,h-444,d-36);
        qh_box(e,g,qh_frame,s*(w/2-21),h/2,0,32,h-540,d-392);
        qh_box(e,g,qh_lamp,s*(w/2-3),h-449,0,20,45,d-646);
        if high {
            let m=qh_west;if x>0 {m=qh_east;}
            let size=en_min(h-957,d-560);
            qh_sign(e,g,m,s*(w/2+2),h/2-57,0,size,size,90000*s);
            qh_box(e,g,qh_frame,0,h-453,s*(d/2-22),w-322,74,62);
            let wide=en_min(w-830,2432);
            qh_box(e,g,qh_chalk,0,h/2,s*d/2,wide+64,wide/4+64,60);
            qh_sign(e,g,qh_label,0,h/2,s*(d/2+34),wide,wide/4,(1-s)*90000);
        }
        s=s+2;
    }
    let count=w/575;let i=0;
    while i<count {
        let hash=qy_hash(i+kind,kind*7);let px=(i*2+1-count)*(w-365)/count/2;
        let size=456+hash/2;let pos=d*(2*(i%2)-1)/5;
        if high {size=1040+hash*2;}
        let m=qh_jade;if i%3==1 {m=qh_lime;}
        let leaf=qh_foliage;if i%3==2 {leaf=qh_fern;m=qh_shade;}
        qh_grow(e,g,leaf,m,px,h,pos,size,hash*1331);
        qh_grow(e,g,qh_foliage,qh_jade,px,h,-pos,size*3/4,hash*2721);
        if i%2==kind%2 || !high {
            let bloom=qh_flame;if kind%2 {bloom=qh_pink;}
            qh_grow(e,g,qh_flower,bloom,px,h+size/3,-pos,size*3/4,hash*302);
        }
        i=i+1;
    }
    if high {qh_palm(e,g,(w/3)*(2*(kind%2)-1),h,0,1860+kind*240);}
    return 1;
}

// A barrel vault with an enamel bow at each bay and continuous purlins.
// The glazed roof and exterior plantings let the sun through.
fn qh_atrium(e) {
    let i=0;
    while i<=16 {
        let a=i*11250;
        let x=16400*fixed3_cos(a)/1000000;let y=3600+8100*fixed3_sin(a)/1000000;
        qh_box(e,0,qh_frame,x,y,0,92,114,43000);
        if i<16 {
            let u=16400*fixed3_cos(a+11250)/1000000;
            let v=3600+8100*fixed3_sin(a+11250)/1000000;
            qh_exterior=1;
            let p=qh_box(e,0,qh_window,(x+u)/2,(y+v)/2+48,0,
                         fixed3_root((u-x)*(u-x)+(v-y)*(v-y)),20,43000);
            engine_rotation(e,p,0,0,fixed3_atan2_mdeg(v-y,u-x));qh_exterior=0;
            let z= -21400;
            while z<=21400 {
                qh_rail(e,0,qh_chalk,x,y-90,u,v-90,z,222);
                qh_rail(e,0,qh_frame,x,y-545,u,v-545,z,86);
                qh_rail(e,0,qh_gold,x,y-545+(i%2)*455,u,v-90-(i%2)*455,z,48);
                z=z+5350;
            }
        }
        i=i+1;
    }
    let s= -1;
    while s<=1 {
        let x=s*16300;
        qh_box(e,0,qh_chalk,x,385,0,420,770,42800);
        qh_box(e,0,qh_water,x,782,0,520,136,42800);
        qh_box(e,0,qh_window,x,2200,0,75,2800,42800);
        qh_box(e,0,qh_frame,x,2440,0,130,96,42800);
        let z= -21400;
        while z<=21400 {
            qh_box(e,0,qh_chalk,x,1820,z,306,3640,302);
            qh_box(e,0,qh_water,x,750,z,464,1500,428);
            if z<21400 {
                qh_box(e,0,qh_frame,x,2100,z+2675,124,3000,95);
                qh_rail(e,0,qh_chalk,x-s*40,2340,x-s*1130,6370,z,130);
                qh_round(e,0,qh_gold,s*5320,9530,z,28,2760);
                qh_round(e,0,qh_frame,s*5320,8020,z,535,268);
                qh_round(e,0,qh_lamp,s*5320,7882,z,455,39);
                if z%10700 {qh_basket(e,s*9190,z,5420+qy_hash(z/100,s)*4);}
                qh_exterior=1;
                let b=0;
                while b<4 {
                    let k=qy_hash(b+20,z/100);let m=qh_jade;
                    if k>120 {m=qh_shade;}
                    qh_grow(e,0,qh_foliage,m,x+s*6000,175,z+630+b*1350,3760+k*10,k*1040);
                    b=b+1;
                }
                qh_palm(e,0,x+s*7700,200,z+2800,4190+qy_hash(4,z/100)*12);
                qh_exterior=0;
            }
            z=z+5350;
        }
        s=s+2;
    }
    return 1;
}

// At each end of the house a pair of automatic doors sits below the
// sample archive, set back from the play boundary.
fn qh_archive(e,z,angle) {
    let g=qh_group(e,0,0,z,angle);
    qh_box(e,g,qh_chalk,0,1510,-370,32900,3020,610);
    qh_box(e,g,qh_frame,0,3160,-100,32700,280,640);
    qh_box(e,g,qh_water,0,4480,-380,30700,2420,580);
    qh_box(e,g,qh_frame,0,5720,-100,30700,310,720);
    qh_box(e,g,qh_chalk,0,5910,-100,30600,72,671);
    qh_box(e,g,qh_frame,0,2450,120,5610,4900,510);
    qh_box(e,g,qh_chalk,0,4090,391,5280,1470,72);
    qh_sign(e,g,qh_label,0,4090,430,5150,1310,0);
    qh_box(e,g,qh_lamp,0,2930,410,4890,94,58);
    let s= -1;
    while s<=1 {
        qh_box(e,g,qh_water,s*1200,1380,370,2300,2760,72);
        qh_box(e,g,qh_frame,s*1200,1790,410,1880,1300,52);
        qh_box(e,g,qh_metal,s*1200,1790,440,1690,1110,40);
        qh_box(e,g,qh_gold,s*2590,1310,380,171,2620,90);
        qh_box(e,g,qh_lamp,s*260,1280,501,53,660,128);
        let x=4410;
        while x<=14500 {
            qh_box(e,g,qh_frame,s*x,1660,-15,2770,1860,158);
            qh_box(e,g,qh_metal,s*x,1660,76,2540,1620,40);
            qh_box(e,g,qh_metal,s*x,4470,-52,2720,1680,125);
            qh_box(e,g,qh_frame,s*x,3130,60,106,4760,120);
            qh_box(e,g,qh_chalk,s*(x-1480),2830,0,263,5660,355);
            qh_box(e,g,qh_gold,s*(x-1480),1440,101,103,2880,211);
            x=x+2960;
        }
        let i=0;
        while i<5 {
            x=1540+i*2920;
            let h=fixed3_root(16400*16400-x*x)*81/164-2270;
            qh_box(e,g,qh_frame,s*x,5900+h/2,-117,74,h,113);
            qh_box(e,g,qh_window,s*x,5900+h/2,-197,2990,h,48);
            i=i+1;
        }
        s=s+2;
    }
    return 1;
}
fn qh_floor(e) {
    let tile=engine_pbr(e,0xffffff,40,645,64,0,qh_map(e,0));
    let p=engine_plane(e,4100,4300,1,1);
    qh_exterior=1;
    qh_box(e,0,qh_shade,0,-230,0,66000,205,49000);
    let x= -14350;
    while x<16000 {
        let z= -19350;
        while z<21000 {qh_place(e,0,p,tile,x,0,z);z=z+4300;}
        x=x+4100;
    }
    let s= -1;
    while s<=1 {
        qh_box(e,0,qh_frame,s*1890,0,0,128,6,42600);
        qh_box(e,0,qh_gold,s*1740,0,0,62,6,42600);
        qh_box(e,0,qh_chalk,s*15600,0,0,154,6,42600);
        qh_box(e,0,qh_water,0,0,s*15100,31200,6,130);
        let z= -20250;
        while z<21000 {
            qh_box(e,0,qh_chalk,s*1590,0,z,85,6,760);z=z+1500;
        }
        s=s+2;
    }
    qh_exterior=0;return 1;
}
fn qh_leaf(e,colour,texture) {
    return engine_translucency(e,engine_pbr(e,colour,0,715,14,0,texture),290);
}
fn quay_greenhouse(e) {
    qh_exterior=0;qh_error=0;
    if !qy_sky(e) || !engine_sun(e,-660,1020,350,490,1310) ||
       !engine_sun_colour(e,0xffedcc) {return 0;}
    let paint=qy_map(e,1,0xf2f1e9);let vein=qh_map(e,1);
    qh_chalk=engine_pbr(e,0xfffaeb,90,480,112,0,paint);
    qh_frame=engine_pbr(e,0x183535,185,540,80,0,paint);
    qh_metal=engine_pbr(e,0x46656c,710,240,350,0,0);
    qh_water=engine_pbr(e,0x147974,130,450,114,0,paint);
    qh_gold=engine_pbr(e,0xf9b446,244,532,125,0,paint);
    qh_clay=engine_pbr(e,0x4a3628,0,914,0,0,paint);
    qh_lamp=engine_pbr(e,0xffe6ba,0,750,0,1700,0);
    qh_wood=engine_pbr(e,0x987045,0,790,0,0,qy_map(e,2,0xf0e3c9));
    qh_window=engine_surface(e,0x8acfdc,42,0,75,280);
    qh_label=engine_pbr(e,0xffffff,35,610,0,136,qh_map(e,2));
    qh_panel=engine_pbr(e,0xffffff,0,630,65,0,qh_map(e,3));
    qh_west=engine_pbr(e,0xffffff,0,535,140,188,qh_map(e,4));
    qh_east=engine_pbr(e,0xffffff,0,535,140,188,qh_map(e,5));
    qh_lime=qh_leaf(e,0x99cc45,vein);qh_jade=qh_leaf(e,0x4faa53,vein);
    qh_shade=qh_leaf(e,0x12714b,vein);qh_pink=qh_leaf(e,0xff3787,vein);
    qh_flame=qh_leaf(e,0xff742a,vein);
    qh_foliage=qh_rosette(e,0);qh_fern=qh_rosette(e,1);qh_flower=qh_rosette(e,2);
    qh_floor(e);qh_atrium(e);
    qh_archive(e,-21500,0);qh_archive(e,21500,180000);
    qh_bed(e,-5630,10950,6300,2150,2380,1);
    qh_bed(e,5450,10700,5300,2300,2280,2);
    qh_bed(e,-6800,4400,2600,5850,1030,3);
    qh_bed(e,-11800,6800,3100,2400,2900,4);
    qh_bed(e,10900,2100,4700,2400,2550,3);
    qh_bed(e,4350,3150,2350,5400,1080,2);
    qh_bed(e,-2180,6550,3400,1520,950,2);
    qh_bed(e,-4750,-3600,6950,2350,2470,2);
    qh_bed(e,5700,-4600,3400,2800,2430,1);
    qh_bed(e,-12400,-9400,2800,6900,1100,0);
    qh_bed(e,-6410,-10670,3640,4300,2500,3);
    qh_bed(e,-6530,-14600,4600,1660,1100,3);
    qh_bed(e,8500,-11100,6500,2200,2630,4);
    qh_bed(e,12500,-14500,2800,2500,900,0);
    qh_bed(e,12400,12100,2100,4600,1130,1);
    qh_bed(e,2350,-8600,3100,1400,1130,1);
    return !qh_error;
}
