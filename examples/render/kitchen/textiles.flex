import "surfaces.flex";
import "ware.flex";

// Sample the drape at shared points. Central differences on this lattice
// give continuous normals across pleats and across the edge of the table.
// Coordinates here are in hundredths of a millimetre.
fn ki_grid(w,h) {
    let v=engine_buffer((w+1)*(h+1)*32);
    if !v {ki_failed=1;}return v;
}
fn ki_grid_pt(grid,w,i,j,x,y,z) {
    let p=grid+(j*(w+1)+i)*32;
    store64(p,x);store64(p+8,y);store64(p+16,z);return 1;
}
fn ki_fabric(e,grid,w,h) {
    let bytes=w*h*192;let data=engine_buffer(bytes);
    if !data {engine_buffer_free(grid,(w+1)*(h+1)*32);ki_failed=1;return 0;}
    let n=0;
    while n<w*h*6 {
        let q=n%6;let i=n/6%w+(q==1 || q==2 || q==4);let j=n/6/w+(q==2 || q==4 || q==5);
        let p=grid+(j*(w+1)+i)*32;
        let a=p-(i>0)*32;let b=p+(i<w)*32;
        let c=p-(j>0)*(w+1)*32;let d=p+(j<h)*(w+1)*32;
        let x=load64(b)-load64(a);let y=load64(b+8)-load64(a+8);let z=load64(b+16)-load64(a+16);
        let X=load64(d)-load64(c);let Y=load64(d+8)-load64(c+8);let Z=load64(d+16)-load64(c+16);
        let nx=y*Z-z*Y;let ny=z*X-x*Z;let nz=x*Y-y*X;
        let v=data+32*n;let k=0;
        while k<3 {render_float(v+k*4,load64(p+k*8),100000);k=k+1;}
        let length=en_max(1,fixed3_root(nx*nx+ny*ny+nz*nz));
        render_float(v+12,nx,length);render_float(v+16,ny,length);render_float(v+20,nz,length);
        render_float(v+24,i,w);render_float(v+28,j,h);n=n+1;
    }
    let mesh=engine_mesh(e,data,n);engine_buffer_free(grid,(w+1)*(h+1)*32);
    engine_buffer_free(data,bytes);return mesh;
}
// The top follows the rings. Draw the inner edge towards the tieback,
// then release the cloth into fuller, uneven folds below it.
fn ki_drape(e,side,drawn) {
    let w=160;let h=56;let grid=ki_grid(w,h);if !grid {return 0;}
    let j=0;
    while j<=h {
        let v=1000*j/h;
        let waist=625+side*9;
        let a=ki_fade(en_min(1024,v*1024/waist));
        let b=ki_fade(render__limit((v-waist)*1024/(1000-waist),0,1024));
        let gathered=a-b*4/7;
        let width=1390-(500+gathered*375/1024)*drawn/1000;
        // Overlap the two leading hems when closed, one just behind the other.
        if !drawn {width=1460;}
        let i=0;
        while i<=w {
            let u=1000*i/w;
            let phase=3600000*i/w;
            let drift=fixed3_sin(640*u+side*37000+v*201)/25+fixed3_sin(1310*u-v*296)/29;
            let t=phase+drift*v/1000+fixed3_sin(phase/4+side*16000)/33;
            let wave=fixed3_sin(t+fixed3_sin(t)/50);
            let folds=(3450+v*4-gathered*4)*wave/1000000+fixed3_sin(t*2+v*417)/1400;
            let puff=fixed3_sin(v*240)/260+fixed3_sin(980*u+v*511)/260;
            if drawn {puff=ki_blend(puff,1200,gathered);}
            let x=folds+puff+fixed3_sin(v*178)*drawn/200000;
            if !drawn {
                let edge=ki_fade(render__limit(8*(u-872),0,1024));
                x=x*(1024-edge)/1024+edge*side;
            }
            let sag=(1000000-fixed3_cos(phase))/1240;
            let y= -v*162+v*(fixed3_sin(t/2)/280+fixed3_sin(u*830)/460)/1000-sag;
            let z=side*(width*u/10+v*fixed3_sin(t-81000)/800000+
                drawn*(a*9/2-b*2)/1000+v*fixed3_sin(v*240+u*790)/350000);
            ki_grid_pt(grid,w,i,j,x,y,z);i=i+1;
        }
        j=j+1;
    }
    return ki_fabric(e,grid,w,h);
}

// A curved linen tie with a pair of knotted tails. The band goes around
// the gathered envelope of the pleats and dips slightly at the front.
fn ki_tieback(e,g,side,drawn) {
    let w=84;let h=8;let grid=ki_grid(w,h);if !grid {return 0;}
    let span=1390-875*drawn/1000;let start=drawn*46/1000;
    let centre=1200+drawn*466/100;let y0= -162*(625+side*9);
    let i=0;
    while i<=w {
        let a=360000*i/w;let c=fixed3_cos(a);let s=fixed3_sin(a);
        // Straight sides and rounded ends from a superellipse.
        let u=fixed3_root(render__abs(s)*1000000);if s<0 {u= -u;}
        let v=fixed3_root(render__abs(c)*1000000);if c<0 {v= -v;}
        let j=0;
        while j<=h {
            let r=3820+fixed3_cos(810000*j/h)/8130;
            let x=centre+r*v/1000000;
            let z=side*((span/2+start)*100+u*(span*50+3280)/1000000);
            let y=y0+(j-4)*515-4170*u/1000000-1640*c/1000000;
            ki_grid_pt(grid,w,i,j,x,y,z);j=j+1;
        }
        i=i+1;
    }
    let body=ki_add(e,g,ki_fabric(e,grid,w,h),ki_linen,0,0,0);
    ki_tint(e,body,0xc6a677);
    let loop=ki_group(e,g,centre/100+37,y0/100-2,side*(start+span/3),side*94000);
    let twine=engine_pbr(e,0xb3935e,0,870,0,0,0);
    ki_ball(e,loop,twine,0,0,0,15);
    ki_tube(e,loop,twine,0,0,-13,-52,-42,-51,-25,-115,6,5,16);
    ki_tube(e,loop,twine,0,0,28,-27,-3,-79,19,-142,6,5,16);
    ki_ball(e,loop,ki_brass,-25,-115,0,7);ki_ball(e,loop,ki_brass,19,-142,0,7);
    return 1;
}
fn ki_curtain(e,side,drawn) {
    let g=ki_group(e,0,-2260,2688,1860-side*1390,0);
    ki_add(e,g,ki_drape(e,side,drawn),ki_linen,0,0,0);
    if drawn>=1000 {ki_tieback(e,g,side,drawn);}
    let loop=engine_torus(e,26,4,24,7);
    let i=0;
    while i<=10 {
        let z=side*(1390-drawn*500/1000)*i/10;
        if !drawn {z=side*1460*i/10;}
        ki_rotate(e,ki_add(e,g,loop,ki_brass,0,24,z),90000,0,0);
        i=i+1;
    }
    return g;
}
fn ki_window(e) {
    // Opening from 680 to 3040, with a deep plaster reveal and divided lights.
    ki_box(e,0,ki_plaster,-2500,1490,300,200,3020,760,0);
    ki_box(e,0,ki_plaster,-2500,1490,4270,200,3020,2460,0);
    ki_box(e,0,ki_plaster,-2500,490,1860,200,1000,2360,0);
    ki_box(e,0,ki_plaster,-2500,2780,1860,200,440,2360,0);
    ki_box(e,0,ki_trim,-2450,995,1860,260,61,2590,7);
    ki_box(e,0,ki_trim,-2385,2560,1860,56,94,2520,4);
    ki_box(e,0,ki_trim,-2385,1775,670,52,1530,94,4);
    ki_box(e,0,ki_trim,-2385,1775,3050,52,1530,94,4);
    let i=0;
    while i<4 {
        let z=726+i*756;let w=57;
        if !i || i==3 {w=94;}
        ki_box(e,0,ki_trim,-2490,1780,z,76,1570,w,3);
        if i<3 {ki_box(e,0,ki_trim,-2495,1780,z+378,34,1560,24,2);}
        i=i+1;
    }
    ki_box(e,0,ki_trim,-2490,1036,1860,80,85,2360,3);
    ki_box(e,0,ki_trim,-2490,2520,1860,80,85,2360,3);
    // Two small unlacquered brass casement handles on the meeting stiles.
    i= -1;
    while i<2 {
        let z=1860+i*378;
        ki_box(e,0,ki_brass,-2447,1518,z,15,115,31,5);
        ki_rotate(e,ki_disc(e,0,ki_brass,-2422,1537,z,11,45,2),0,0,90000);
        ki_disc(e,0,ki_brass,-2401,1498,z,10,99,4);
        ki_ball(e,0,ki_brass,-2401,1448,z,12);i=i+2;
    }
    ki_box(e,0,ki_trim,-2495,1545,1860,39,28,2360,2);
    ki_box(e,0,ki_trim,-2495,2016,1860,39,28,2360,2);
    ki_rotate(e,ki_disc(e,0,ki_brass,-2260,2712,1860,14,3160,3),90000,0,0);
    i= -1;
    while i<=1 {
        let z=1860+i*1510;
        ki_rotate(e,ki_disc(e,0,ki_brass,-2330,2712,z,12,150,2),0,0,90000);
        ki_rotate(e,ki_disc(e,0,ki_brass,-2398,2712,z,43,20,4),0,0,90000);
        if i {ki_ball(e,0,ki_brass,-2260,2712,1860+i*1592,32);}
        i=i+1;
    }
    return 1;
}
