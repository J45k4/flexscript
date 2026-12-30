import "textiles.flex";
import "ware.flex";

// A woven towel follows the top, rolls over the front arris and hangs
// away from the table. The weave lives in cloth space across the bend.
fn ki_towel(e,g) {
    let w=64;let h=88;let grid=ki_grid(w,h);if !grid {return 0;}
    let j=0;
    while j<=h {
        let v=920*j/h;
        let i=0;
        while i<=w {
            let u=1000*i/w;
            let x=(u-500)*41+fixed3_sin(v*584)/700;
            let a=ki_fade(render__limit((v-420)*5,0,1024));
            let wrinkle=fixed3_sin(u*1250+v*124+fixed3_sin(300*u)/23)/2000+
                fixed3_sin(u*2540-v*123)/4400+fixed3_sin(u*4715+v*220)/9100;
            let lift=render__abs(u-500);
            let edge=270+en_max(0,wrinkle+300)*(a+300)/1024+en_max(0,lift-220)*2;
            let height=edge;
            let z=100*(v-112);
            if v>=565 {
                let r=2800+edge;
                let b=en_min(v-565,44)*90000/44;
                z=45300+r*fixed3_sin(b)/1000000;
                height= -2800+r*fixed3_cos(b)/1000000;
                if v>609 {
                    let drop=v-609;
                    z=z+drop*wrinkle/138+fixed3_sin(drop*480)/208;
                    height=height-100*drop+drop*fixed3_sin(u*580)/213000+wrinkle*2;
                    x=x-drop*8;
                }
            }
            ki_grid_pt(grid,w,i,j,x,height,z);i=i+1;
        }
        j=j+1;
    }
    return ki_add(e,g,ki_fabric(e,grid,w,h),ki_cloth,-329,851,0);
}

fn ki_peel(e) {
    let n=256*128;let data=engine_buffer(n*8);if !data {ki_failed=1;return 0;}
    let i=0;
    while i<n {
        let u=i%256;let v=i/256;
        let a=ki_fbm(u*48,v*48);let b=ki_hash(u,v);
        ki_rgb(data+4*i,0xeb8304,0xffed40,629+a/2+b/8-en_max(0,b-900)*2);
        let p=data+4*(n+i);
        store8(p,128+(ki_hash(u+1,v)-ki_hash(u-1,v))/42);
        store8(p+1,128+(ki_hash(u,v+1)-ki_hash(u,v-1))/42);
        store8(p+2,255);store8(p+3,255);i=i+1;
    }
    let tex=engine_texture(e,data,256,128);let bump=engine_texture(e,data+4*n,256,128);
    engine_buffer_free(data,n*8);
    return engine_maps(e,engine_pbr(e,0xffffff,0,485,65,0,tex),bump,0);
}
fn ki_lemon_mesh(e) {
    let p=ki_profile();
    ki_pt(p,0,-55);ki_pt(p,5,-54);ki_pt(p,10,-49);
    ki_pt(p,21,-44);ki_pt(p,31,-34);ki_pt(p,37,-21);ki_pt(p,40,-7);
    ki_pt(p,40,9);ki_pt(p,35,25);ki_pt(p,29,34);ki_pt(p,17,42);
    ki_pt(p,8,47);ki_pt(p,5,51);ki_pt(p,0,52);
    return ki_turn(e,p,40);
}
fn ki_lemon(e,g,mesh,skin,x,y,z,yaw,roll,scale) {
    let a=ki_group(e,g,x,y,z,yaw);
    let fruit=ki_add(e,a,mesh,skin,0,0,0);ki_rotate(e,fruit,0,0,roll);
    engine_scale(e,fruit,scale);
    if scale<1000 {ki_tint(e,fruit,0xf6ffce);}
    ki_disc(e,fruit,ki_walnut,0,53,0,4,8,1);
    return fruit;
}
fn ki_fruit(e,g) {
    let mesh=ki_lemon_mesh(e);let skin=ki_peel(e);
    let a=ki_group(e,g,-392,857,12,-12500);
    let p=ki_profile();
    ki_pt(p,0,6);ki_pt(p,68,6);ki_pt(p,68,0);ki_pt(p,80,0);ki_pt(p,80,11);
    ki_pt(p,97,16);ki_pt(p,121,26);ki_pt(p,143,41);ki_pt(p,161,59);
    ki_pt(p,177,82);ki_pt(p,181,96);ki_pt(p,180,99);ki_pt(p,173,100);
    ki_pt(p,168,88);ki_pt(p,151,64);ki_pt(p,138,52);ki_pt(p,116,38);
    ki_pt(p,93,29);ki_pt(p,62,20);ki_pt(p,0,18);
    ki_add(e,a,ki_turn(e,p,96),ki_cream,0,0,0);
    ki_ring(e,a,ki_glaze,0,95,0,179,3);ki_ring(e,a,ki_glaze,0,85,0,177,2);
    ki_ring(e,a,ki_pottery,0,4,0,79,2);
    ki_lemon(e,a,mesh,skin,0,61,0,0,92000,1010);
    let i=0;
    while i<6 {
        let arc=i*60000+8000;let x=fixed3_cos(arc)/10400;let z= -fixed3_sin(arc)/10400;
        ki_lemon(e,a,mesh,skin,x,82,z,arc+90000,61000+ki_hash(261,i)*55,875+ki_hash(i,70)/5);
        i=i+1;
    }
    ki_lemon(e,a,mesh,skin,51,150,20,115000,76000,1020);
    ki_lemon(e,a,mesh,skin,-53,156,48, -19000,109000,960);
    ki_lemon(e,a,mesh,skin,-30,151,-47,23000, -111000,1060);
    let loose=ki_lemon(e,g,mesh,skin,-70,891,165,18000,92000,1010);
    ki_lemon(e,g,mesh,skin,-19,887,75,-38000, -84000,910);
    return loose;
}

// Deform a dome with tapered cross-cuts. Baked flour and crumb follow
// the same slashes in UV, independent of the loaf's rotation on the board.
fn ki_score(u,v) {
    let local=(u+v/2+3218)%205-102;
    return en_max(0,39-render__abs(local))*render__limit(430-render__abs(v-500),0,285)/285;
}
fn ki_crust(e) {
    let n=512*256;let buf=engine_buffer(n*8);if !buf {ki_failed=1;return 0;}
    let i=0;
    while i<n {
        let x=i%512;let y=i/512;
        let u=x*1000/511;let v=y*1000/255;
        let a=ki_fbm(x*55,y*57);let b=ki_noise(x*366,y*343);
        let flour=ki_fbm(x*24+1000,y*29)+a/2+ki_hash(x,y)/4;
        let slash=ki_score(u+a/57,v);
        let edge=render__abs(u-500)+render__abs(v-500);
        let p=buf+4*i;
        if slash>7 {
            ki_rgb(p,0x873409,0xfcd28c,410+slash*11+a/4+b/2);
        }else {
            ki_rgb(p,0x5f2006,0xe68c31,689+a/3+b/5-edge/3-slash*42);
            if flour>220 && edge<575 {
                ki_rgb(p,0xb85a13,0xffedbd,flour-222+ki_hash(x,y)/3);
            }
        }
        p=p+n*4;
        store8(p,128+(ki_hash(x+1,y)-ki_hash(x-1,y))/31);
        store8(p+1,128+(ki_hash(x,y+1)-ki_hash(x,y-1))/31);
        store8(p+2,255);store8(p+3,255);i=i+1;
    }
    let tex=engine_texture(e,buf,512,256);let normal=engine_texture(e,buf+n*4,512,256);
    engine_buffer_free(buf,n*8);return engine_maps(e,engine_pbr(e,0xffffff,0,796,0,0,tex),normal,0);
}
fn ki_crumbs(e,board) {
    let mesh=engine_sphere(e,3,10);
    let gold=engine_material(e,0xca7737);
    let i=0;
    while i<47 {
        let x=ki_hash(414,i)*321/1024-130;let z=ki_hash(787,i)*39/1024+98;
        if i>28 {x=142+ki_hash(861,i)/13;z=ki_hash(646,i)/5-102;}
        let s=320+ki_hash(376,i);
        let id=ki_add(e,board,mesh,gold,x,28+s/1000,z);
        engine_scale(e,id,s);
        if i%3 {ki_tint(e,id,0xf2bc73);}
        i=i+1;
    }
    return 1;
}
fn ki_bread(e,g) {
    let w=152;let h=88;let grid=ki_grid(w,h);if !grid {return 0;}
    let i=0;
    while i<=w {
        let u=i*1000/w;let tx=u-500;let j=0;
        while j<=h {
            let v=j*1000/h;let ty=v-500;
            // Map the square to a disc, then by arc length around the
            // shoulder and under the crust. Keep texel density at the foot.
            let a=tx*2*fixed3_root(1000000-ty*ty*2)/1000;
            let b=ty*2*fixed3_root(1000000-tx*tx*2)/1000;
            let d=en_min(1000,fixed3_root(a*a+b*b));
            let noise=ki_fbm(u*27+60012,v*22+6214);
            let score=ki_score(u+noise/112,v);
            let warp=(noise/4+ki_noise(u*11,v*5)/3)*d/1000;
            let r=fixed3_sin(d*110)/100+warp;
            let x=a*165*r/en_max(1,d)/100;
            let z=b*95*r/en_max(1,d)/100;
            let y=(fixed3_cos(d*110)+342020)/115+noise/2-score*34;
            if !i || !j || i==w || j==h {y=0;}
            y=en_max(0,y);
            ki_grid_pt(grid,w,i,j,x,y,z);j=j+1;
        }
        i=i+1;
    }
    let a=ki_group(e,g,323,850,-113,-14600);
    ki_box(e,a,ki_oak,0,14,0,510,28,315,12);
    ki_box(e,a,ki_oak,291,14,0,133,28,71,12);
    ki_disc(e,a,ki_walnut,345,14,0,36,28,6);
    ki_disc(e,a,ki_iron,350,28,0,11,2,0);
    ki_add(e,a,ki_fabric(e,grid,w,h),ki_crust(e),-16,28,-15);
    ki_crumbs(e,a);
    return a;
}
// A shallow concave teaspoon, swept in the same local coordinates as its
// handle. The polished back catches a small reflection of the window.
fn ki_spoon(e,g) {
    let steel=engine_brush(e,engine_pbr(e,0xf0eade,943,236,63,0,0),440);
    let a=ki_group(e,g,419,850,293,-15500);
    let w=16;let h=24;let grid=ki_grid(w,h);if !grid {return 0;}
    let i=0;
    while i<=w {
        let j=0;
        while j<=h {
            let t=1000*j/h;let u=i*2000/w-1000;
            let x=(t-500)*5;let z=u*fixed3_root(fixed3_sin(j*180000/h))*17/10000;
            let y=120+560*(x*x/625+z*z/289)/10000-x/24;
            ki_grid_pt(grid,w,i,j,x,y,z);j=j+1;
        }
        i=i+1;
    }
    ki_add(e,a,ki_fabric(e,grid,w,h),steel,-47,0,0);
    ki_tube(e,a,steel,-24,6,11,7,55,2,100,5,3,5,16);
    ki_ball(e,a,steel,100,5,0,5);
    return 1;
}
fn ki_breakfast(e,table) {
    ki_towel(e,table);
    let fruit=ki_fruit(e,table);
    ki_bread(e,table);
    ki_mug(e,table,ki_glaze,326,850,191,-20500,1);
    ki_spoon(e,table);
    ki_mug(e,table,ki_cream,677,850,40, -11000,1);
    return fruit;
}
