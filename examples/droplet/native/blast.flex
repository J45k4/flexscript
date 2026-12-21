import "../../../lib/gpu.flex";

import "flight-axis.flex";

// Screen-space emissive pass. Distances are Q10 world units, light is Q12.
fn bl_abs(x) {if x<0 {return -x;}return x;}
fn bl_max(x,y) {if x>y {return x;}return y;}
fn bl_min(x,y) {if x<y {return x;}return y;}
fn bl_ratio(x,y) {
    return gpu_f32_to_i64(gpu_f32_mul(gpu_f32_from_i64(x),gpu_f32_rcp_approx(gpu_f32_from_i64(y))));
}
fn bl_hash(x) {
    let h=(x*1597334677+3812015801)&4294967295;
    h=((h^(h>>16))*2246822519)&4294967295;
    return h^(h>>13);
}
fn bl_mix(a,b,u) {return (a*(256-u)+b*u)>>8;}
fn bl_ease(u) {return (u*u*(768-2*u))>>16;}
fn bl_noise(x,y) {
    let k=(x>>8)+(y>>8)*1777;
    let u=bl_ease(x&255);
    let v=bl_ease(y&255);
    return bl_mix(bl_mix(bl_hash(k)&255,bl_hash(k+1)&255,u),
                  bl_mix(bl_hash(k+1777)&255,bl_hash(k+1778)&255,u),v);
}
// A periodic diamond coordinate keeps the debris directions stable as it flies.
fn bl_angle(x,y) {
    let a=bl_ratio(bl_abs(y)*16384,bl_max(1,bl_abs(x)+bl_abs(y)));
    if x<0 {a=32768-a;}
    if y<0 {a=65536-a;}
    return a&65535;
}
// Combine the spatial and temporal exponents before quantizing the flash.
// Otherwise each one-code step in the outer halo is magnified by the peak.
fn bl_flash(exponent,peak) {
    return gpu_f32_to_i64(gpu_f32_mul(gpu_f32_from_i64(peak),
        gpu_f32_exp2_approx(gpu_f32_mul(0xb5800000,gpu_f32_from_i64(exponent)))));
}
fn bl_fall(age,rate) {
    return bl_flash(age*rate,4096);
}
fn bl_sparks(a,r,age,px,seed) {
    let sum=0;
    let layer=0;
    while layer<3 {
        let az=(a+layer*21845)&65535;
        let h=bl_hash((az>>9)+seed+layer*733);
        let speed=520+(((h&4095)*(h&4095))>>12);
        let delta=120+((speed*age)>>10)-r;
        let len=35+((speed*((h>>12)&63))>>9);
        let width=bl_max(5,px);
        if layer==2 {
            len=22+((h>>16)&63);
            width=width+((h>>9)&15);
        }
        let along=bl_max(0,256-bl_ratio(bl_abs(delta)*256,len+px));
        let offset=bl_abs((az&511)-64-(((h>>20)&4095)*3>>5));
        let across=bl_max(0,256-bl_ratio(((offset*r)>>5),width));
        sum=sum+((along*across*across*(16+(h>>26)))>>15);
        layer=layer+1;
    }
    return (sum*bl_fall(age,2350))>>12;
}
fn bl_gas(x,y,r,age,seed) {
    let size=350+bl_ratio(2800*age,age+470);
    let u=bl_ratio(x*1024,size);
    let v=bl_ratio(y*1024,size);
    let d=bl_ratio(r*1024,size);
    let stretch=bl_max(100,d);
    let ox=u+bl_ratio(u*410,stretch);
    let oy=v+bl_ratio(v*410,stretch);
    let f=bl_noise(ox*2+seed*57,oy*2+age/4);
    let g=bl_noise(ox*5+f*3+age/2,oy*5+seed*43-f*2);
    let fine=bl_noise(ox*13+g*3,oy*13+f*5-age);
    let edge=d+300-f-g/2-fine/3;
    let mask=bl_min(256,bl_max(0,900-edge));
    let plume=bl_noise(ox+seed*3,oy-age/5);
    let knots=bl_max(0,((g*3+fine*2+f)>>2)+plume-156);
    let front=bl_max(0,125-bl_abs(edge-630));
    let gas=((mask*knots*knots*knots)>>17)+((front*f*plume)>>11);
    return (gas*bl_fall(age,4400))>>12;
}
// Perspective projection of the exit cone along the row of ships.
// Noise is advected with the jet so filaments stretch as the ejecta cool.
fn bl_jet(cam,event,dx,dy,age,seed,id) {
    let axis=cam;
    let sign=hull_x(id,1,1,1);
    if id>0 && id%20==0 {axis=cam+8;if id%200==0 {axis=cam+16;}}
    let focal=load64(cam+96)*gpu_launch_word(1)*256/1000;
    let cx=load64(event)-gpu_launch_word(0)*128;
    let cy=load64(event+8)-gpu_launch_word(1)*128;
    let ax=sign*(load64(axis+24)-bl_ratio(cx*load64(axis+72),focal))/64;
    let ay=sign*(-load64(axis+48)-bl_ratio(cy*load64(axis+72),focal))/64;
    let len=bl_max(80,gpu_f32_to_i64(gpu_f32_rcp_approx(gpu_f32_rsqrt_approx(gpu_f32_from_i64(ax*ax+ay*ay)))));
    let u=bl_ratio(dx*ax+dy*ay,len)-len;
    let v=bl_ratio(dy*ax-dx*ay,len);
    let extent=220+((age*len*9)>>10);
    if u<0 || u>extent || bl_abs(v)>140+u/3 {return 0;}
    let a=bl_ratio(u*2048,extent);
    let b=bl_ratio(v*768,80+u/4);
    let strands=bl_noise(a+seed,b*3);
    let wisps=bl_noise(a*3+strands,b*7+seed);
    let density=bl_max(0,800-bl_abs(b)+strands-120);
    let core=bl_max(0,190-bl_abs(b));
    let taper=bl_min(1024,bl_max(0,2048-a+strands*2-510));
    let flux=(((density*(strands+wisps)*(2048-a)>>14)+core*54)*taper)>>10;
    return (flux*bl_fall(age,3400))>>12;
}
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);
    let x=index%w;
    let y=index/w;
    let tile=gpu_launch_word(5)+520*((y>>5)*((w+31)>>5)+(x>>5));
    let n=load64(tile);
    let rgb=load64(input+index*8);
    let red=rgb&65535;
    let green=(rgb>>16)&65535;
    let blue=(rgb>>32)&65535;
    let j=0;
    while j<n {
        let event=gpu_launch_word(3)+48*load64(tile+8+j*8);
        let scale=bl_max(256,load64(event+16));
        let dx=bl_ratio((x*256+128-load64(event))*1024,scale);
        let dy=bl_ratio((y*256+128-load64(event+8))*1024,scale);
        let age=load64(event+24);
        let id=load64(event+32);
        let px=bl_max(1,bl_ratio(262144,scale));
        let rr=dx*dx+dy*dy;
        let r=gpu_f32_to_i64(gpu_f32_rcp_approx(gpu_f32_rsqrt_approx(gpu_f32_from_i64(rr))));
        let cover=load64(gpu_launch_word(4)+index*8);
        if cover+1250<load64(event+40) {
            // Foreground vessels occult the wake and distant flashes.
        }else if id<0 {
            let width=bl_max(28,px);
            let point=bl_max(0,256-bl_ratio(r*128,width));
            let light=(point*point*bl_fall(age,17000))>>14;
            // The head is age zero. Positive ages are projected trail samples.
            let glow=0;
            if age==0 {
                glow=bl_fall(r,13500)+((bl_fall(bl_abs(dy),bl_ratio(1500000,width))*bl_fall(bl_abs(dx),4400))>>11);
                light=light*6;
                glow=(glow*bl_min(256,bl_max(0,2048-r)))>>8;
            }
            if age>0 {light=light/5;}
            red=red+((light*5+glow*4)>>3);
            green=green+((light*4+glow*2)>>3);
            blue=blue+light+glow;
        }else if r<12288 && r<4000+age*5+px*2 {
            let seed=id*179+131;
            let spark=0;
            if r<820+age*5+px {
                spark=bl_sparks(bl_angle(dx,dy),r,age,px,seed);
                spark=(spark*bl_min(256,(12288-r)>>3))>>8;
            }
            let gas=0;
            if r<3200 {gas=bl_gas(dx,dy,r,age,seed);}
            let flash=bl_flash(age*15800+r*9600,90112)
                +bl_flash(age*15800+bl_abs(dy)*34000+bl_abs(dx)*3950,32768);
            let jet=0;
            if age<1900 && scale>2000 {
                jet=bl_jet(gpu_launch_word(6),event,dx,dy,age,seed,id);
                // Fade before the culling envelope, even on foreshortened rows.
                let margin=bl_min(12288,4000+age*5+px*2)-r;
                jet=(jet*bl_min(4096,margin))>>12;
                jet=(jet*bl_min(1024,(1900-age)*2))>>10;
                jet=(jet*bl_min(2048,scale-2000))>>11;
            }
            if cover==load64(event+40) {gas=gas/12;flash=flash/18;spark=0;}
            red=red+jet;green=green+jet*5/9;blue=blue+jet/5;
            let hot=bl_min(4096,gas>>1);
            red=red+flash+gas+spark;
            green=green+((flash*7)>>3)+((gas*(770+hot/2))>>12)+((spark*5)>>3);
            blue=blue+((flash*5)>>3)+((gas*(95+hot/4))>>12)+(spark>>2);
        }
        j=j+1;
    }
    store64(output+index*8,bl_min(red,65535)|(bl_min(green,65535)<<16)|(bl_min(blue,65535)<<32));
    return 0;
}
fn main(){return 78;}
