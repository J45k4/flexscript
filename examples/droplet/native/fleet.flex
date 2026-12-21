import "../../../libs/render/rdna_film/common.flex";
import "flight-axis.flex";
fn panel_cell(a,d) {
    let v=(a+d)*6/d;
    if v>=12 {return 11;}return v;
}
fn hull_panel(x,y,z) {
    let face=0;let axis=x;let u=y;let v=z;
    if film_abs(y)>film_abs(axis) {face=2;axis=y;u=z;v=x;}
    if film_abs(z)>film_abs(axis) {face=4;axis=z;u=x;v=y;}
    if axis<0 {face=face+1;axis= -axis;}
    if !axis {return 0;}
    return face*144+panel_cell(u,axis)+12*panel_cell(v,axis);
}
// Octant-reduced atan approximation, 65536 units per turn.
fn polar(y,x) {
    let a=film_abs(x);let b=film_abs(y);let u=a;let v=b;
    if b>a {u=b;v=a;}
    let k=v*4096/(u+1);
    let r=k*(8192+((2848*(4096-k))>>12))>>12;
    if b>a {r=16384-r;}if x<0 {r=32768-r;}if y<0 {r= -r;}
    return r;
}
fn world(p,x,y,z) {return (load64(p+24)*x+load64(p+48)*y-load64(p+72)*z)/65536;}
fn shade(e,cam,atlas,u,v,f,t) {
    let x=world(cam,u,v,f);let y=world(cam+8,u,v,f);let z=world(cam+16,u,v,f);
    let az=(polar(y,x)+32768)&65535;
    let lat=(polar(z,film_sqrt(x*x+y*y))*2+32768)&65535;
    let id=load64(e+32);let age=load64(e+24);
    let tile=(id>>6)*262144+(id&63)*64;
    let light=gpu_load_u32(atlas+4*(tile+(lat>>10)*4096+(az>>10)));
    let band=film_abs(z);let sx=az*144;let sy=lat*72;
    let panel=film_hash((sx>>16)+(sy>>16)*359);
    let block=film_hash((sx>>18)+(sy>>18)*171);
    let base=2360+(panel>>2)+(block>>2);
    if block<245 || (sx&1048575)<10486 {base=base/4;}
    if band>3400 {base=base/4;}
    if (sx&65535)<2400 || (sy&65535)<2450 {base=base/3;}
    if band<350 {base=210;}
    let gold=(band>2240 && band<2390) || (band>350 && band<430);
    let sun=(x*2976+y*2201-z*1753)/4096;
    let bounce=(-x*1706-y*3412-z*1493)/4096;
    if bounce<0 {bounce=0;}
    let diffuse=(bounce*((light>>24)&255))/2800+(((light>>16)&255)*((light>>16)&255)>>6);
    let spec=0;
    if sun>0 {
        let half=2*sun*f/4096+(load64(cam+72)*2976+load64(cam+80)*2201-load64(cam+88)*1753)/65536;
        if half>0 {
            let k=half;if k>4096 {k=4096;}
            let n=0;while n<6 {k=k*k/4096;n=n+1;}
            spec=k*(light&255)/104;
        }
        diffuse=diffuse+sun*(light&255)/168;
    }
    let lit=base*diffuse/4096;
    let r=lit+spec+7;let g=lit*77/100+spec*83/100+13;let b=lit*48/100+spec*62/100+21;
    if gold {g=g/2;b=b/4;}
    if band<320 || panel<305 {
        let deck=az*732;
        if band<320 {deck=deck+t*956;}
        let cabin=film_hash((deck>>16)+(lat*256>>16)*739);
        if (deck&65535)<29700 && (lat*256&65535)<12400 && cabin>1660 {
            r=r+cabin;g=g+cabin*3/4;b=b+cabin*2/5;
        }
    }
    if z>3340 {
        let j=0;let d=x*x+y*y;
        while j<6 {
            let ex=x-load64(cam+112+16*j);let ey=y-load64(cam+120+16*j);
            if ex*ex+ey*ey<d {d=ex*ex+ey*ey;}
            j=j+1;
        }
        if d<280000 {r=15;g=17;b=19;}
        if d<180000 {
            let ring=film_abs(film_sqrt(d)-345);
            let nozzle=85000/(12+ring);
            if d<85000 {nozzle=150+((film_sqrt(d)&31)*8);}
            r=nozzle/2;g=nozzle*4/5;b=nozzle;
        }
    }
    if id>0 {
        let q=cam+256+id*32;
        let dot=(x*load64(q)+y*load64(q+8)+z*load64(q+16))>>12;
        if dot>0 {
            let flux=(((dot*load64(q+24))>>12)*base)>>12;
            r=r+flux;g=g+flux*47/100;b=b+flux*16/100;
        }
    }
    if age>0 {
        let cell=hull_panel(hull_x(id,x,y,z),hull_y(id,x,y),hull_z(id,x,z));
        let split=load64(cam+64256+cell*8);
        if age>=split {return -1;}
        let heat=220000/(14+split-age);
        r=r+heat;g=g+heat/3;b=b+heat/15;
    }
    return film_pack(r,g,b);
}
fn kernel(index,input,output,count) {
    let width=gpu_launch_word(0);let x=index%width;let y=index/width;
    let p=gpu_launch_word(5)+((y>>5)*((width+31)>>5)+(x>>5))*520;
    let i=0;let n=load64(p);let best=999999;let color=load64(input+index*8);
    while i<n {
        let e=gpu_launch_word(3)+48*load64(p+8+i*8);
        let dx=x*256+128-load64(e);let dy=load64(e+8)-y*256-128;
        let r=load64(e+16)*124/100;
        let d=dx*dx+dy*dy;
        if d<r*r && load64(e+40)<best {
            let u=dx*4096/r;let v=dy*4096/r;let f=film_sqrt(16777216-u*u-v*v);
            let c=shade(e,gpu_launch_word(6),gpu_launch_word(7),u,v,f,gpu_launch_word(2));
            if c>=0 {color=c;best=load64(e+40);}
        }
        i=i+1;
    }
    store64(gpu_launch_word(4)+index*8,best);
    store64(output+index*8,color);return 0;
}
fn main(){return 78;}
