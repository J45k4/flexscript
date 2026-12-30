import "surfaces.flex";

// Handles, spouts and bent wood. Sweep round stock along a planar cubic.
// The parent orients the plane. Keep fractions until the vertex write.
fn ki_bezier(a,b,c,d,t) {
    let v=1000-t;
    return (a*v*v*v+3*b*t*v*v+3*c*t*t*v+d*t*t*t)/1000000;
}
fn ki_tube(e,g,m,x0,y0,x1,y1,x2,y2,x3,y3,r0,r1,steps) {
    let count=steps*12*6;let data=engine_buffer(count*32);if !data {ki_failed=1;return 0;}
    let i=0;
    while i<count {
        let q=i%6;let edge=q==1 || q==2 || q==4;let top=q==2 || q==4 || q==5;
        let t=(i/72+top)*1000/steps;let a=(i/6%12+edge)*30000;
        let x=ki_bezier(x0,x1,x2,x3,t);let y=ki_bezier(y0,y1,y2,y3,t);
        let dx=ki_bezier(x0,x1,x2,x3,t+1)-ki_bezier(x0,x1,x2,x3,t-1);
        let dy=ki_bezier(y0,y1,y2,y3,t+1)-ki_bezier(y0,y1,y2,y3,t-1);
        let length=en_max(1,fixed3_root(dx*dx+dy*dy));
        let nx= -dy*fixed3_cos(a)/length;let ny=dx*fixed3_cos(a)/length;let nz=fixed3_sin(a);
        let r=r0*1000+(r1-r0)*t;let v=data+i*32;
        render_float(v,x+nx*r/1000000,1000000);render_float(v+4,y+ny*r/1000000,1000000);
        render_float(v+8,nz*r/1000000,1000000);render_float(v+12,nx,1000000);
        render_float(v+16,ny,1000000);render_float(v+20,nz,1000000);
        render_float(v+24,a,360000);render_float(v+28,t,1000);i=i+1;
    }
    let id=ki_add(e,g,engine_mesh(e,data,count),m,0,0,0);
    engine_buffer_free(data,count*32);return id;
}
fn ki_crock(e,g,m,x,y,z,r,h) {
    let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,r-8,0);ki_pt(p,r,9);ki_pt(p,r,h-42);
    ki_pt(p,r-4,h-29);ki_pt(p,r-12,h-21);ki_pt(p,r-12,h-15);ki_pt(p,0,h-15);
    ki_add(e,g,ki_turn(e,p,40),m,x,y,z);
    ki_disc(e,g,ki_oak,x,y+h-9,z,r-8,18,4);
    ki_ring(e,g,m,x,y+h-20,z,r-10,4);
    return 1;
}
fn ki_mug(e,g,m,x,y,z,yaw,drink) {
    let a=ki_group(e,g,x,y,z,yaw);let p=ki_profile();
    ki_pt(p,0,3);ki_pt(p,27,3);ki_pt(p,28,0);ki_pt(p,32,0);ki_pt(p,32,5);
    ki_pt(p,36,8);ki_pt(p,40,20);ki_pt(p,42,45);ki_pt(p,44,86);
    ki_pt(p,43,89);ki_pt(p,40,89);ki_pt(p,39,86);
    ki_pt(p,35,22);ki_pt(p,31,14);ki_pt(p,22,10);ki_pt(p,0,10);
    ki_add(e,a,ki_turn(e,p,48),m,0,0,0);
    ki_tube(e,a,m,41,71,91,89,80,24,37,21,6,6,24);
    ki_ring(e,a,ki_pottery,0,4,0,32,1);
    if drink {
        ki_disc(e,a,engine_pbr(e,0x331809,0,102,590,0,0),0,75,0,39,2,0);
        ki_ring(e,a,engine_pbr(e,0xbb7534,0,460,0,0,0),0,76,0,37,1);
    }
    return a;
}
fn ki_jug(e,g,m,x,y,z,yaw) {
    let a=ki_group(e,g,x,y,z,yaw);let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,59,0);ki_pt(p,66,8);ki_pt(p,79,22);
    ki_pt(p,89,50);ki_pt(p,92,76);ki_pt(p,91,95);ki_pt(p,85,120);
    ki_pt(p,71,149);ki_pt(p,55,176);ki_pt(p,51,190);ki_pt(p,54,208);
    ki_pt(p,59,216);ki_pt(p,60,220);ki_pt(p,56,223);ki_pt(p,52,221);
    ki_pt(p,45,190);ki_pt(p,49,164);ki_pt(p,67,110);ki_pt(p,0,47);
    ki_add(e,a,ki_turn(e,p,56),m,0,0,0);
    ki_tube(e,a,m,51,193,166,224,141,100,86,96,10,9,30);
    ki_ring(e,a,ki_pottery,0,6,0,62,3);return a;
}
fn ki_bottle(e,g,m,x,y,z,h) {
    let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,34,0);ki_pt(p,39,5);ki_pt(p,39,h-108);
    ki_pt(p,37,h-98);ki_pt(p,28,h-86);ki_pt(p,16,h-72);ki_pt(p,14,h-62);
    ki_pt(p,14,h-18);ki_pt(p,17,h-17);ki_pt(p,17,h-4);ki_pt(p,14,h);ki_pt(p,0,h);
    ki_add(e,g,ki_turn(e,p,36),m,x,y,z);
    ki_disc(e,g,ki_oak,x,y+h+6,z,13,16,2);
    return 1;
}
fn ki_stack(e,g,x,y,z,count,m,bowl) {
    let p=ki_profile();let step=13;let rim=108;let top=21;
    if bowl {
        ki_pt(p,0,3);ki_pt(p,35,3);ki_pt(p,35,0);ki_pt(p,41,0);ki_pt(p,42,7);
        ki_pt(p,60,16);ki_pt(p,75,31);ki_pt(p,82,45);ki_pt(p,87,68);
        ki_pt(p,86,72);ki_pt(p,82,72);ki_pt(p,79,58);ki_pt(p,74,40);
        ki_pt(p,64,27);ki_pt(p,36,13);ki_pt(p,0,10);
        step=26;rim=85;top=70;
    }else {
        ki_pt(p,0,3);ki_pt(p,65,3);ki_pt(p,66,0);ki_pt(p,71,0);ki_pt(p,72,5);
        ki_pt(p,82,7);ki_pt(p,109,17);ki_pt(p,112,21);ki_pt(p,111,23);
        ki_pt(p,105,23);ki_pt(p,76,10);ki_pt(p,0,9);
    }
    let piece=ki_turn(e,p,48);let stripe=engine_torus(e,rim,2,48,6);let i=0;
    while i<count {
        let k=x+ki_hash(x,i)/147-3;
        ki_add(e,g,piece,m,k,y+i*step,z);
        ki_add(e,g,stripe,ki_glaze,k,y+top+i*step,z);i=i+1;
    }
    return 1;
}
fn ki_shelves(e) {
    let green=engine_pbr(e,0x3f4a1b,180,185,550,0,0);
    let amber=engine_pbr(e,0x64371a,220,210,540,0,0);
    ki_bottle(e,0,green,-1670,2047,104,309);ki_bottle(e,0,amber,-1550,2047,110,254);
    ki_bottle(e,0,ki_glaze,-1612,2047,178,205);
    ki_crock(e,0,ki_cream,-1338,2047,136,90,248);
    ki_crock(e,0,ki_cream,-1144,2047,152,79,191);
    ki_crock(e,0,ki_cream,-981,2047,126,69,166);
    ki_stack(e,0,-684,2047,135,3,ki_pottery,1);
    ki_stack(e,0,-1360,1537,150,7,ki_cream,0);
    ki_stack(e,0,-1084,1537,140,4,ki_cream,1);
    ki_jug(e,0,ki_glaze,-713,1537,143,-27000);
    ki_mug(e,0,ki_cream,-891,1537,195,-15000,0);
    ki_stack(e,0,1260,1537,134,5,ki_cream,0);
    ki_stack(e,0,1510,1537,134,3,ki_glaze,1);
    ki_crock(e,0,ki_cream,1780,1537,134,105,234);
    ki_jug(e,0,ki_cream,1260,2047,139,145000);
    ki_crock(e,0,ki_pottery,1500,2047,136,87,150);
    ki_crock(e,0,ki_pottery,1694,2047,130,79,178);
    // Small groups on the stone worktop leave room to cook.
    ki_bottle(e,0,green,-586,905,164,338);
    ki_bottle(e,0,amber,-494,905,207,253);
    ki_crock(e,0,ki_cream,-650,905,287,59,98);
    ki_jug(e,0,ki_cream,1488,905,170,154000);
    return 1;
}
fn ki_kettle(e) {
    let a=ki_group(e,0,530,931,448, -22000);
    let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,95,0);ki_pt(p,111,8);ki_pt(p,119,24);ki_pt(p,120,41);
    ki_pt(p,111,69);ki_pt(p,93,95);ki_pt(p,74,113);ki_pt(p,68,124);
    ki_pt(p,65,131);ki_pt(p,0,131);
    ki_add(e,a,ki_turn(e,p,80),ki_copper,0,0,0);
    ki_ring(e,a,ki_iron,0,5,0,102,4);
    ki_ring(e,a,ki_brass,0,129,0,67,5);
    ki_disc(e,a,ki_copper,0,136,0,61,13,5);
    ki_disc(e,a,ki_brass,0,145,0,24,15,4);
    ki_ball(e,a,ki_iron,0,157,0,17);
    ki_tube(e,a,ki_copper,-90,51,-151,70,-133,117,-181,144,36,16,32);
    ki_rotate(e,ki_disc(e,a,ki_brass,-183,146,0,21,8,2),0,0,62000);
    ki_rotate(e,ki_disc(e,a,ki_iron,-187,149,0,15,3,1),0,0,62000);
    ki_tube(e,a,ki_iron,-85,91,-105,287,104,287,85,91,8,8,45);
    ki_tube(e,a,ki_walnut,-47,224,-26,242,26,242,47,224,13,13,21);
    ki_ball(e,a,ki_brass,85,95,0,12);ki_ball(e,a,ki_brass,-85,95,0,12);
    return 1;
}
fn ki_pendant(e,x,z) {
    let g=ki_group(e,0,x,2170,z,0);
    ki_disc(e,g,ki_iron,0,816,0,77,34,6);
    ki_disc(e,g,ki_iron,0,490,0,6,640,2);
    ki_disc(e,g,ki_brass,0,212,0,32,81,5);
    ki_ring(e,g,ki_iron,0,235,0,32,3);
    ki_disc(e,g,ki_brass,0,174,0,57,22,5);
    let p=ki_profile();
    ki_pt(p,248,0);ki_pt(p,238,17);ki_pt(p,194,44);ki_pt(p,147,73);
    ki_pt(p,99,111);ki_pt(p,71,143);ki_pt(p,60,163);ki_pt(p,39,174);ki_pt(p,0,174);
    ki_add(e,g,ki_turn(e,p,96),ki_enamel,0,0,0);
    p=ki_profile();
    ki_pt(p,245,0);ki_pt(p,222,22);ki_pt(p,141,69);ki_pt(p,93,107);ki_pt(p,55,152);ki_pt(p,0,153);
    ki_add(e,g,ki_turn(e,p,96),ki_cream,0,0,0);
    ki_ring(e,g,ki_brass,0,0,0,246,6);
    ki_disc(e,g,ki_brass,0,103,0,37,82,3);
    ki_ball(e,g,engine_pbr(e,0xffefd7,0,351,150,223,0),0,43,0,53);return g;
}
