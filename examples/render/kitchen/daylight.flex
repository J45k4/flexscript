import "surfaces.flex";

// A kitchen light probe, independent of the visible courtyard. Bright
// divided panes face -X. The ceiling, floorboards, and the light from
// the adjoining room make distinct bands in the turned brass fittings.
fn ki_probe(e) {
    let buf=engine_buffer(512*256*24);if !buf {return 0;}
    let y=0;
    while y<256 {
        let x=0;
        while x<512 {
            let u=en_min(x,511-x);let h=y-118;
            let ceiling=render__limit(116-y,0,45);
            let floor=render__limit(y-128,0,52);
            let r=13100+ceiling*235-floor*118;
            let g=10500+ceiling*180-floor*126;
            let b=8200+ceiling*132-floor*143;
            if u<41 && h> -27 && h<27 {
                let v=106000;
                if u<29 && (u+7)%14>1 && (h+27)%18>1 {v=474000-(h+27)*4400;}
                r=r+v;g=g+v*103/100;b=b+v*112/100;
            }
            if x>350 && x<408 && y>84 && y<161 {
                r=r+26000;g=g+23400;b=b+20500;
            }
            if x>187 && x<226 && y>107 && y<129 {
                r=r+41000;g=g+29400;b=b+14600;
            }
            let p=buf+(y*512+x)*24;
            store64(p,r);store64(p+8,g);store64(p+16,b);x=x+1;
        }
        y=y+1;
    }
    let ok=engine_environment(e,buf,512,256);engine_buffer_free(buf,512*256*24);return ok;
}
// Two different distances behind the window give the distant hills and
// nearby olive leaves parallax when moving from the table to the sink.
fn ki_landscape(e,x,y,z,w,h,m) {
    let data=engine_buffer(192);if !data {ki_failed=1;return 0;}
    let i=0;
    while i<6 {
        let u=i==1 || i==2 || i==4;let v=i==2 || i==4 || i==5;
        engine_vertex(data,i,0,h/2-h*v,w/2-w*u,1000,0,0,u*1000,v*1000);i=i+1;
    }
    let id=ki_add(e,0,engine_mesh(e,data,6),m,x,y,z);
    engine_buffer_free(data,192);engine_flags(e,id,ENGINE_NO_SHADOW);return id;
}
fn ki_garden(e) {
    let data=engine_buffer(1024*512*4);if !data {ki_failed=1;return 0;}
    let i=0;
    while i<1024*512 {
        let x=i%1024;let y=i/1024;let p=data+4*i;
        let ridge=ki_fbm(x*12,11450);let hill=ki_fbm(x*29,1704);
        let t=ki_fbm(x*33,y*61);
        ki_rgb(p,0x85bce2,0xfffcde,render__limit(y*5+t/5,0,1024));
        if y>240+ridge/18 {ki_rgb(p,0x82aca7,0xf2e5ad,265+t/6+(y-210)*2);}
        if y>275+hill/15 {ki_rgb(p,0x44634b,0xdfd377,435+t/2+(ki_hash(x,y)-512)/7);}
        i=i+1;
    }
    let sky=engine_pbr(e,0xffffff,0,1000,0,3680,engine_texture(e,data,1024,512));
    ki_landscape(e,-10600,1690,-3440,21400,10700,sky);
    i=0;
    while i<1024*512 {
        let x=i%1024;let y=i/1024;let p=data+4*i;
        let t=ki_fbm(x*13,y*14);let leaf=ki_fbm(x*200+8463,y*257);
        let clump=ki_fbm(x*45+4730,y*59);
        let fill=ki_hash(x,y)-512;
        let mask=render__abs(x-535)+render__abs(y-168)*3/2-360;
        let colour=550+t/4+clump/2+leaf/2+fill/6;
        ki_rgb(p,0x152514,0xb7c356,colour);
        if mask+t/3+clump/3+leaf/6+fill/5<0 {store8(p+3,0);}
        i=i+1;
    }
    let leaves=engine_pbr(e,0xffffef,0,900,0,1960,engine_texture(e,data,1024,512));
    ki_landscape(e,-5290,1750,-770,8096,4048,engine_cutout(e,leaves,128));
    engine_buffer_free(data,1024*512*4);return 1;
}
