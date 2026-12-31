import "textiles.flex";

fn ki_knob(e,g,x,y,z) {
    ki_rotate(e,ki_disc(e,g,ki_brass,x,y,z,17,5,1),90000,0,0);
    ki_rotate(e,ki_disc(e,g,ki_brass,x,y,z+11,7,23,1),90000,0,0);
    ki_rotate(e,ki_disc(e,g,ki_brass,x,y,z+22,15,12,5),90000,0,0);return 1;
}
fn ki_door(e,g,x,y,z,w,h,m,side) {
    let n=ki_group(e,g,x,y,z,0);
    ki_box(e,n,m,0,0,-13,w-10,h-10,15,2);
    let frame=53;if h<330 {frame=36;}
    let i= -1;
    while i<2 {
        ki_box(e,n,m,(w-frame)*i/2,0,0,frame,h,22,2);
        ki_box(e,n,m,0,(h-frame)*i/2,0,w-frame*2,frame,22,2);
        ki_box(e,n,m,(w/2-frame-5)*i,0,-1,11,h-frame*2,10,3);
        ki_box(e,n,m,0,(h/2-frame-5)*i,-1,w-frame*2-18,11,10,3);
        i=i+2;
    }
    if side {ki_knob(e,n,side*(w/2-34),h/2-80,14);}
    else {ki_knob(e,n,0,0,14);}
    return n;
}
fn ki_unit(e,g,x,w,drawers) {
    let n=ki_group(e,g,x,0,0,0);
    ki_box(e,n,ki_iron,0,54,277,w,108,540,0);
    ki_box(e,n,ki_paint,0,484,300,w,756,590,2);
    ki_box(e,n,ki_paint,0,839,596,w,46,34,2);
    ki_door(e,n,0,722,611,w-8,181,ki_paint,0);
    if drawers {
        ki_door(e,n,0,503,611,w-8,242,ki_paint,0);
        ki_door(e,n,0,247,611,w-8,254,ki_paint,0);
    }else {
        let side=1;if x<0 {side= -1;}
        ki_door(e,n,0,371,611,w-8,508,ki_paint,side);
    }
    ki_box(e,n,ki_paint,0,106,586,w,28,54,2);
    return n;
}
// A deep apron-front fireclay sink with a separate inner basin and lip.
fn ki_sink(e,g) {
    ki_box(e,g,ki_paint,0,366,306,880,530,584,4);
    ki_box(e,g,ki_iron,0,54,277,880,108,540,2);
    ki_door(e,g,-220,366,611,430,480,ki_paint,1);
    ki_door(e,g,220,366,611,430,480,ki_paint,-1);
    ki_box(e,g,ki_stone,0,881,118,880,48,236,4);
    ki_box(e,g,ki_cream,0,658,451,867,64,438,21);
    ki_box(e,g,ki_cream,0,775,649,874,257,55,22);
    ki_box(e,g,ki_cream,0,774,250,874,257,39,14);
    ki_box(e,g,ki_cream,415,776,445,46,254,416,13);
    ki_box(e,g,ki_cream,-415,776,445,46,254,416,13);
    ki_disc(e,g,ki_iron,0,691,445,43,4,1);
    let faucet=ki_group(e,g,0,905,192,0);
    let i= -1;
    while i<=1 {
        let x=118*i;
        ki_disc(e,faucet,ki_brass,x,6,0,35,12,4);
        ki_disc(e,faucet,ki_brass,x,23,0,22,28,5);
        ki_disc(e,faucet,ki_brass,x,76,0,14,100,2);
        ki_disc(e,faucet,ki_brass,x,105,0,23,42,6);
        if i {
            ki_disc(e,faucet,ki_brass,x,140,0,9,38,3);
            ki_rotate(e,ki_disc(e,faucet,ki_brass,x,155,0,7,88,2),0,0,90000);
            ki_rotate(e,ki_disc(e,faucet,ki_brass,x,155,0,7,88,2),90000,0,0);
            ki_disc(e,faucet,ki_cream,x,160,0,15,8,2);
        }
        i=i+1;
    }
    ki_rotate(e,ki_disc(e,faucet,ki_brass,0,106,0,12,236,1),0,0,90000);
    ki_disc(e,faucet,ki_brass,0,177,0,14,138,2);
    ki_disc(e,faucet,ki_brass,0,164,0,19,40,4);
    // Upper semicircle only. The spout points down over the drain.
    let arch=engine_buffer(32*12*192);
    if !arch {ki_failed=1;return 0;}
    let t=0;
    while t<32*12*6 {
        let q=t%6;let a=(t/6%32+(q==1 || q==2 || q==5))*180000/32;
        let b=(t/192+(q==1 || q==4 || q==5))*30000;
        let v=arch+t*32;let r=127000+fixed3_cos(b)*14/1000;
        render_float(v,fixed3_sin(b)*14,1000000000);
        render_float(v+4,r*fixed3_sin(a)/1000000,1000000);
        render_float(v+8,r*fixed3_cos(a)/1000000,1000000);
        render_float(v+12,fixed3_sin(b),1000000);
        render_float(v+16,fixed3_cos(b)*fixed3_sin(a)/1000000,1000000);
        render_float(v+20,fixed3_cos(b)*fixed3_cos(a)/1000000,1000000);
        render_float(v+24,a,180000);render_float(v+28,b,360000);t=t+1;
    }
    ki_add(e,faucet,engine_mesh(e,arch,t),ki_brass,0,246,127);
    engine_buffer_free(arch,32*12*192);
    ki_disc(e,faucet,ki_brass,0,232,254,14,32,1);
    ki_disc(e,faucet,ki_brass,0,206,254,20,34,5);
    return 1;
}
fn ki_counters(e) {
    let i=0;
    while i<3 {
        ki_unit(e,0,-1500+i*520,520,i==2);
        ki_unit(e,0,1020+i*552,552,i==0);
        i=i+1;
    }
    ki_box(e,0,ki_stone,-1303,881,325,2194,48,654,5);
    ki_box(e,0,ki_stone,1574,881,325,1652,48,654,5);
    let g=ki_group(e,0,-2400,0,1860,90000);
    ki_sink(e,g);
    ki_unit(e,g,634,388,0);ki_unit(e,g,1022,388,1);
    ki_box(e,g,ki_stone,824,881,325,768,48,654,5);
    i=0;
    while i<3 {ki_unit(e,g,-690-i*500,500,i==1);i=i+1;}
    ki_box(e,g,ki_stone,-1190,881,325,1500,48,654,5);
    return 1;
}

fn ki_range(e) {
    let g=ki_group(e,0,270,0,0,0);
    ki_box(e,g,ki_iron,0,62,310,881,124,548,4);
    ki_box(e,g,ki_enamel,0,493,310,946,781,620,12);
    ki_box(e,g,ki_iron,0,861,326,955,64,652,9);
    ki_box(e,g,ki_enamel,0,769,632,948,124,38,7);
    ki_box(e,g,ki_enamel,0,206,625,931,154,60,8);
    ki_box(e,g,ki_iron,0,495,630,931,408,52,7);
    ki_box(e,g,ki_enamel,0,495,643,920,397,55,7);
    ki_box(e,g,ki_brass,0,449,673,799,247,9,4);
    ki_box(e,g,ki_iron,0,449,680,790,235,12,4);
    ki_box(e,g,engine_pbr(e,0x141d20,410,146,555,0,0),0,449,686,748,203,7,3);
    let i=0;
    while i<7 {
        let x=(i-3)*128;
        ki_rotate(e,ki_disc(e,g,ki_brass,x,766,653,34,13,3),90000,0,0);
        ki_rotate(e,ki_disc(e,g,ki_iron,x,766,674,28,32,5),90000,0,0);
        ki_box(e,g,ki_brass,x,777,691,4,21,3,1);i=i+1;
    }
    i= -1;
    while i<=1 {
        ki_rotate(e,ki_disc(e,g,ki_brass,357*i,624,701,22,73,4),90000,0,0);
        ki_rotate(e,ki_disc(e,g,ki_brass,357*i,624,732,21,43,4),0,0,90000);
        i=i+2;
    }
    ki_rotate(e,ki_disc(e,g,ki_brass,0,624,732,14,800,4),0,0,90000);
    i=0;
    while i<6 {
        let x=(i%3-1)*300;let z=164+i/3*302;
        ki_disc(e,g,ki_iron,x,900,z,83,17,4);ki_disc(e,g,ki_enamel,x,910,z,62,12,2);
        let j=0;
        while j<4 {
            let grate=ki_group(e,g,x,900,z,j*90000);
            ki_box(e,grate,ki_iron,144,6,0,11,24,289,3);
            ki_box(e,grate,ki_iron,95,23,0,117,15,13,4);j=j+1;
        }
        i=i+1;
    }
    return g;
}
// The limewashed hood flares out along a curved section on three sides.
fn ki_hood(e) {
    let g=ki_group(e,0,270,0,0,0);
    ki_box(e,g,ki_plaster,0,1810,263,1270,238,551,16);
    ki_box(e,g,ki_walnut,0,1721,271,1306,111,563,8);
    ki_box(e,g,ki_oak,0,1783,278,1326,22,582,3);
    ki_box(e,g,ki_walnut,0,1661,273,1316,25,575,5);
    ki_box(e,g,ki_iron,0,1650,262,1036,20,390,5);
    let data=engine_buffer(3*32*192);if !data {ki_failed=1;return 0;}
    let n=0;
    while n<3*32*6 {
        let q=n%6;let edge=q==1 || q==2 || q==4;
        let v=n/6%32+(q==2 || q==4 || q==5);
        let side=n/192-1;let a=(32-v)*(32-v);
        let x=(2*edge-1)*(635-236+236*a/1024);
        let z=536-225+225*a/1024;
        let nx=0;let nz=1000;
        if side {x=side*(635-236+236*a/1024);z=z*edge;nx=side*1000;nz=0;}
        let y=1885+v*24;
        engine_vertex(data,n,x,y,z,nx,600*(32-v)/32,nz,edge*1000,v*1000/32);n=n+1;
    }
    ki_add(e,g,engine_mesh(e,data,n),ki_plaster,0,0,0);engine_buffer_free(data,n*32);
    ki_box(e,g,ki_plaster,0,2835,154,798,374,314,6);
    return g;
}
fn ki_room(e) {
    ki_window(e);
    ki_box(e,0,ki_plaster,0,1500,-54,4800,3010,108,0);
    // Overlap the subfloor and the rear wall, visible when turning in Walk.
    ki_box(e,0,ki_plaster,2460,1500,2700,120,3020,5420,0);
    // Keep the sun out of the room behind the camera as its angle changes.
    ki_box(e,0,ki_plaster,0,1500,5440,4810,3010,120,0);
    ki_box(e,0,ki_plaster,0,3050,2700,4810,100,5410,0);
    // Continue the cove around all four sides of the room.
    let corner=0;
    while corner<4 {
        let opposite=corner/2;let side=corner%2;
        let c=ki_group(e,0,-2400+4800*opposite,3000,5380*opposite,-90000*corner);
        let direction=1-2*side;
        let length=4800+580*side;
        ki_box(e,c,ki_trim,length/2,-20,35*direction,length,40,70,6);
        ki_box(e,c,ki_trim,length/2,-47,21*direction,length,26,42,10);
        ki_box(e,c,ki_trim,length/2,-64,10*direction,length,15,20,4);
        corner=corner+1;
    }
    ki_box(e,0,ki_walnut,0,-46,2700,4800,88,5400,0);
    let board=engine_rounded_box(e,197,35,5420,2,1);
    let i=0;
    while i<24 {
        let plank=ki_add(e,0,board,ki_oak,-2300+200*i,-18,2700);
        let t=143+ki_hash(70,i)/24;
        ki_tint(e,plank,(t<<16)+((t-20)<<8)+t-36);
        if i%2 {ki_rotate(e,plank,0,180000,0);}
        i=i+1;
    }
    let tile=engine_rounded_box(e,147,147,14,4,2);
    ki_box(e,0,engine_material(e,0xb7afa0),0,1350,4,4800,900,11,0);
    i=0;
    while i<192 {
        let x=i%32;let y=i/32;
        let n=ki_add(e,0,tile,ki_tile,x*150-2325,975+y*150,13+ki_hash(i,9)/480);
        let l=225+ki_hash(i,6)/34;
        ki_tint(e,n,(l<<16)+((l-3)<<8)+l-11);
        ki_rotate(e,n,ki_hash(i,7)-512,ki_hash(i,8)-512,90000*(i%4)+ki_hash(i,3)/4-128);
        i=i+1;
    }
    ki_counters(e);ki_range(e);ki_hood(e);
    i=0;
    while i<2 {
        let y=1510+i*510;
        ki_box(e,0,ki_oak,-1154,y,137,1390,54,270,5);
        ki_box(e,0,ki_oak,1686,y,137,1160,54,270,5);
        let j=0;
        while j<4 {
            let x= -1620+j*932;if j>1 {x=1320+(j-2)*740;}
            ki_box(e,0,ki_brass,x,y-94,42,23,182,14,4);
            ki_box(e,0,ki_brass,x,y-38,134,25,18,212,4);
            ki_rotate(e,ki_box(e,0,ki_brass,x,y-112,120,14,191,12,3),46000,0,0);
            j=j+1;
        }
        i=i+1;
    }
    return !ki_failed;
}
