import "textiles.flex";
import "ware.flex";

// A few shared leaves, each curved across the veins and along its midrib.
// Sunlight transmitted by the thin blade makes the face in shadow green.
fn ki_foliage(e) {
    let buf=engine_buffer(128*256*4);if !buf {ki_failed=1;return 0;}
    let i=0;
    while i<128*256 {
        let x=i%128;let y=i/128;let r=render__abs(x-64);
        let rib=render__abs((2840+y-r*3/4+ki_noise(x*65,y*38)/140)%26-13);
        let t=710+r*3+ki_fbm(x*60,y*42)/4+ki_hash(x,y)/9;
        if r<2 {t=1024;}else if rib<2 {t=t+110;}
        ki_rgb(buf+4*i,0x354518,0xffffae,t);i=i+1;
    }
    let tex=engine_texture(e,buf,128,256);engine_buffer_free(buf,128*256*4);
    return engine_translucency(e,engine_pbr(e,0x819d47,0,574,45,0,tex),259);
}
fn ki_leaf(e,width,length,droop,twist) {
    let w=6;let h=12;let grid=ki_grid(w,h);if !grid {return 0;}
    let i=0;
    while i<=w {
        let j=0;
        while j<=h {
            let a=180000*j/h;let u=(2*i-w)*1000/w;let v=j*1000/h;
            let bell=fixed3_root(fixed3_sin(a)*1000000);
            let broad=(bell*2+fixed3_sin(a))/3;
            let x=(width*u/20)*broad/1000000;
            let y=length*v/10-droop*v*v/22800;
            let z=droop*v*v/10000+render__abs(x)/4+x*twist*(v-500)/1000000;
            z=z+fixed3_sin(u*92+v*531)*render__abs(x)/10000000;
            ki_grid_pt(grid,w,i,j,x,y,z);j=j+1;
        }
        i=i+1;
    }
    return ki_fabric(e,grid,w,h);
}
fn ki_sprig(e,g,leaf,green,len,seed) {
    let tip=ki_hash(43,seed)/9-53;
    let branch=ki_tube(e,g,ki_walnut,0,0,0,len/3,tip,len*3/4,tip,len,3,1,13);
    let i=1;
    if seed<41 {i=4;}
    while i<=11 {
        let v=i*90;let x=ki_bezier(0,0,tip,tip,v)/1000;
        let y=ki_bezier(0,len/3,len*3/4,len,v)/1000;
        let r=ki_hash(seed,i);let t=ki_hash(seed+9,i);
        let a=ki_group(e,g,x,y,0,seed*32817+i*143660+t*52);
        let n=ki_add(e,a,leaf,green,0,0,0);
        ki_rotate(e,n,74200+t*30-i*4470,r*106,19000-t*52);
        engine_scale(e,n,1150-i*32+r/3);
        if r<350 {ki_tint(e,n,0x899758);}else if r>698 {ki_tint(e,n,0x4d7139);}
        if i%4==0 {
            let side=ki_group(e,a,0,0,0,143000);ki_rotate(e,side,42000,0,-41000);
            ki_rotate(e,ki_add(e,side,leaf,green,0,0,0),36000,r*53,-12000);
        }
        i=i+1;
    }
    return branch;
}
fn ki_olive(e,g,x,y,z,leaf,green) {
    let a=ki_group(e,g,x,y,z,0);
    let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,69,0);ki_pt(p,77,5);ki_pt(p,85,19);
    ki_pt(p,98,68);ki_pt(p,101,110);ki_pt(p,98,149);ki_pt(p,91,178);
    ki_pt(p,78,201);ki_pt(p,58,217);ki_pt(p,50,231);ki_pt(p,49,259);
    ki_pt(p,54,264);ki_pt(p,55,272);ki_pt(p,51,275);ki_pt(p,44,274);
    ki_pt(p,43,229);ki_pt(p,0,170);
    let salt=engine_pbr(e,0xebe0cb,0,550,127,0,0);
    ki_add(e,a,ki_turn(e,p,72),salt,0,0,0);
    ki_ring(e,a,ki_pottery,0,7,0,77,3);
    ki_ring(e,a,ki_glaze,0,179,0,91,1);
    ki_ring(e,a,ki_glaze,0,184,0,88,1);
    let i=0;
    while i<6 {
        let t=i*137508+9000;
        let arm=ki_group(e,a,0,246,0,t);
        let angle= -10000-ki_hash(271,i)*31;
        if !i {angle= -12500;}
        ki_rotate(e,arm,0,t,angle);
        let len=266+ki_hash(i,368)/6;
        if !i {len=451;}
        ki_sprig(e,arm,leaf,green,len,i+19);
        let tip=ki_hash(43,i+19)/9-53;
        let fork=ki_group(e,arm,tip/2,ki_bezier(0,len/3,len*3/4,len,500)/1000,0,0);
        ki_rotate(e,fork,20000,t/4,42000);
        ki_sprig(e,fork,leaf,green,len/2,i+41);
        i=i+1;
    }
    return a;
}
fn ki_herb_pot(e,g,x,y,z) {
    let a=ki_group(e,g,x,y,z,0);let p=ki_profile();
    ki_pt(p,0,0);ki_pt(p,65,0);ki_pt(p,89,116);ki_pt(p,97,118);ki_pt(p,97,143);
    ki_pt(p,95,147);ki_pt(p,85,147);ki_pt(p,82,111);ki_pt(p,0,100);
    ki_add(e,a,ki_turn(e,p,48),ki_pottery,0,0,0);
    ki_disc(e,a,ki_iron,0,132,0,83,4,0);
    ki_ring(e,a,ki_pottery,0,116,0,93,3);return a;
}
fn ki_herb(e,g,x,y,z,leaf,mat,seed) {
    let a=ki_herb_pot(e,g,x,y,z);let i=0;
    let stalk=engine_drum(e,2,0,170,0,8);
    while i<13 {
        let t=137508*i;let c=fixed3_cos(t);let s=fixed3_sin(t);let r=17+4*i;
        let plant=ki_group(e,a,c*r/1000000,122,-s*r/1000000,0);
        ki_rotate(e,plant,0,t,-2100*i-ki_hash(seed,i)*27);
        let len=145+ki_hash(i,seed)/8-i*6;
        engine_scale(e,ki_add(e,plant,stalk,mat,0,len/2,0),len*1000/170);
        let j=0;
        while j<6 {
            let u=ki_hash(i*11+j,seed);
            let n=ki_add(e,plant,leaf,mat,0,len*(j+5)/10,0);
            ki_rotate(e,n,93400-10400*j+u*31,j*151670,-26000+ki_hash(2*i+seed,j)*52);
            engine_scale(e,n,790+u/3);
            ki_tint(e,n,0x466e21+(u/16)*0x10100);j=j+1;
        }
        i=i+1;
    }
    return a;
}
fn ki_trailing(e,leaf,green) {
    let g=ki_herb_pot(e,0,-1670,1537,165);engine_scale(e,g,826);
    let i=0;
    while i<6 {
        let len=341+ki_hash(i,35)/3;let shift=ki_hash(i,29)/5-101;
        let arm=ki_group(e,g,shift/2,124,0,0);
        ki_rotate(e,arm,0, -90000+shift*570,0);
        ki_tube(e,arm,green,0,0,190,224,184,18,173,-len,3,2,32);
        let j=0;
        while j<17 {
            let t=110+j*55;
            let x=ki_bezier(0,190,184,173,t)/1000;let y=ki_bezier(0,224,18,-len,t)/1000;
            let a=ki_add(e,arm,leaf,green,x,y,0);let v=ki_hash(6+i,j);
            ki_rotate(e,a,ki_hash(i,12+j)*71,-75000+v*155,-25000-j*7500);
            engine_scale(e,a,1220+v/3-j*31);
            ki_tint(e,a,0x4b622e+(v/18)*0x10100);j=j+1;
        }
        i=i+1;
    }
    return 1;
}
fn ki_plants(e,table,lemon) {
    let green=ki_foliage(e);
    let olive=ki_leaf(e,24,94,19,880);
    let basil=ki_leaf(e,51,83,38,406);
    let ivy=ki_leaf(e,59,68,31,768);
    ki_olive(e,table,-729,850,-221,olive,green);
    ki_herb(e,0,-2048,905,2770,basil,green,87);
    ki_herb(e,0,-1245,905,186,basil,green,32);
    ki_trailing(e,ivy,green);
    let leaf=ki_leaf(e,43,86,13,-506);
    ki_rotate(e,ki_add(e,lemon,leaf,green,0,53,0),46200,-19000,5000);
    ki_rotate(e,ki_add(e,table,leaf,green,-364,1053,-5),63000,37000,-41000);
    ki_rotate(e,ki_add(e,table,leaf,green,-361,1055,0),91000,64000,-50000);
    return 1;
}
