// Standalone fixture only. This small CPU renderer exercises the public camera,
// object and ID-buffer contract without HSA, a GPU or a display server.
import "../../libs/studio/editor.flex";

global demo_calls=0;
global demo_fail=0;
global demo_events=0;
global demo_basis=0;
global demo_depth=0;
global demo_pixels=0;
global demo_ids=0;
global demo_w=0;
global demo_h=0;
global demo_f=0;
global demo_x=0;
global demo_y=0;
global demo_z=0;
global demo_nx=0;
global demo_ny=0;
global demo_nz=0;
global demo_lx=0;
global demo_ly=0;
global demo_lz=0;
global demo_power=0;
global demo_seed=0;

fn demo_vec(p,x,y,z){store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn demo_dot(p,x,y,z){return (load64(p)*x+load64(p+8)*y+load64(p+16)*z)/1000000;}
fn demo_view(p,x,y,z){
    return demo_vec(p,demo_dot(demo_basis,x,y,z),demo_dot(demo_basis+24,x,y,z),-demo_dot(demo_basis+48,x,y,z));
}
fn demo_center(p,cam,out){
    return demo_view(out,load64(p+8)-load64(cam),load64(p+16)-load64(cam+8),load64(p+24)-load64(cam+16));
}
fn demo_camera(s){
    let cam=studio_camera(s);let b=demo_basis;
    demo_f=label_max(1,demo_h*load64(cam+48)/24000);
    fixed3_normalize(demo_vec(b+48,load64(cam)-load64(cam+24),load64(cam+8)-load64(cam+32),load64(cam+16)-load64(cam+40)));
    fixed3_normalize(demo_vec(b,load64(b+64),0,-load64(b+48)));fixed3_cross(b+24,b+48,b);
    let lamp=b+200;demo_vec(lamp,-4*STU_Q,4*STU_Q,6*STU_Q);demo_power=STU_COLOR;
    let i=0;while i<studio_count(s){
        let o=studio_object(s,i);if load64(o)==3{
            demo_center(o,cam,lamp);demo_power=label_clamp(load64(o+120)/2,0,8192);return cam;
        }i=i+1;
    }return cam;
}
fn demo_hash(x,y){
    let k=(x*747796405+y*2891336453+731)&0xffffffff;
    k=((k^(k>>16))*277803737)&0xffffffff;return (k^(k>>17))&65535;
}
fn demo_noise(x,y,n){
    let a=x>>n;let b=y>>n;let dx=x-(a<<n);let dy=y-(b<<n);
    let m=1<<n;
    let u=demo_hash(a,b)*(m-dx)+demo_hash(a+1,b)*dx;
    let v=demo_hash(a,b+1)*(m-dx)+demo_hash(a+1,b+1)*dx;
    return (u*(m-dy)+v*dy)>>(2*n+8);
}
fn demo_rgb(r,g,b){
    return 0xff000000|label_clamp(r,0,255)|(label_clamp(g,0,255)<<8)|(label_clamp(b,0,255)<<16);
}
fn demo_tone(n){if n<165{return n;}return 165+90*(n-165)/(n-75);}
fn demo_sky(show){
    let y=0;while y<demo_h{
        let x=0;while x<demo_w{
            let i=y*demo_w+x;let hash=demo_hash(x,y);let color=0xff211811;
            if show{
                let band=label_max(0,320-label_abs((x*5+y*9-demo_w*6)*180/demo_h));
                let noise=demo_noise(x+demo_seed,y,7)*2+demo_noise(x,y,5)+demo_noise(x,y,3)/2;
                let mist=band*noise/3300;let spark=hash&3;
                if hash>65390{spark=spark+(hash-65390)*(hash-65390)/114;}
                color=demo_rgb(6+mist/3+spark,11+mist/2+spark,25+mist+spark);
            }
            bytes_store32(demo_pixels+4*i,color);store64(demo_ids+8*i,0);store64(demo_depth+8*i,2000000000);
            x=x+1;
        }y=y+1;
    }return 1;
}
fn demo_sphere(u,v,radius){
    let a=65536+((u*u+v*v)>>16);let b=demo_z+((demo_x*u+demo_y*v)>>16);
    let c=(demo_x*demo_x+demo_y*demo_y+demo_z*demo_z-radius*radius)>>16;
    let disc=b*b-a*c;if disc<0{return 0;}
    let t=((b-fixed3_root(disc))*65536)/a;if t<=0{return 0;}
    demo_nx=(((u*t)>>16)-demo_x)*4096/radius;
    demo_ny=(((v*t)>>16)-demo_y)*4096/radius;
    demo_nz=(t-demo_z)*4096/radius;return t;
}
// Transform the local box axes to the same right/up/forward coordinate system
// as the rays. The three slab intervals handle arbitrary XYZ rotations.
fn demo_box_axes(o){
    let p=demo_basis+80;
    let x=load64(o+32)*180000/3141593;let y=load64(o+40)*180000/3141593;let z=load64(o+48)*180000/3141593;
    let a=fixed3_cos(x);let b=fixed3_sin(x);let c=fixed3_cos(y);let d=fixed3_sin(y);
    let e=fixed3_cos(z);let f=fixed3_sin(z);
    demo_view(p,e*c/1000000,f*c/1000000,-d);
    demo_view(p+24,(e*d/1000000*b-f*a)/1000000,(f*d/1000000*b+e*a)/1000000,c*b/1000000);
    demo_view(p+48,(e*d/1000000*a+f*b)/1000000,(f*d/1000000*a-e*b)/1000000,c*a/1000000);
    return 1;
}
fn demo_box(o,u,v){
    let near=0;let far=2000000000;let side=0;let sign=1;
    let j=0;while j<3{
        let axis=demo_basis+80+j*24;let extent=load64(o+56+j*8);
        let b=demo_dot(axis,demo_x,demo_y,demo_z);let d=demo_dot(axis,u,v,65536);
        if d{
            let lo=(b-extent)*65536/d;let hi=(b+extent)*65536/d;
            if lo>hi{let temp=hi;hi=lo;lo=temp;}
            if lo>near{near=lo;side=axis;sign=-1;if d<0{sign=1;}}
            if hi<far{far=hi;}if near>far{return 0;}
        }else if label_abs(b)>extent{return 0;}
        j=j+1;
    }
    if !side{return 0;}
    demo_nx=load64(side)*sign*4096/1000000;demo_ny=load64(side+8)*sign*4096/1000000;
    demo_nz=load64(side+16)*sign*4096/1000000;return near;
}
fn demo_shade(o,planet){
    let nx=demo_nx;let ny=demo_ny;let nz=demo_nz;
    let facing=label_clamp(-nz,0,4096);let rim=4096-facing;rim=rim*rim/4096;
    let n=label_clamp((nx*demo_lx+ny*demo_ly+nz*demo_lz)/4096,0,4096);
    let gain=420+n*demo_power/4096+load64(o+120);
    let red=load64(o+80);let green=load64(o+88);let blue=load64(o+96);
    let rough=load64(o+112);let metal=load64(o+104);
    let shiny=label_clamp((n*2*facing/4096)+demo_lz,0,4096);
    let q=0;while q<4{shiny=shiny*shiny/4096;q=q+1;}
    let spec=shiny*(4096-rough)/4096*(metal+1024)/98304;
    if planet{
        let lat=(ny*39-nx*11)/40;
        let eddy=demo_noise(nx+demo_seed,lat,9)-128;
        let stripes=demo_noise(nx/8,lat+eddy/2,7)*2+demo_noise(nx/16,lat+eddy/2,5);
        let stripe=label_max(0,stripes-310);
        red=red*3/4+stripe*5;green=green*3/4+stripe*3;blue=blue*7/8+stripe*2;
        gain=gain*(680+stripes)/1024;rim=rim*4/3;
    }else if load64(o)==1{
        let texture=demo_noise(nx+ny/3,ny,9)+demo_noise(nx,ny,6)/2+demo_noise(nx,ny,4)/3;
        gain=gain*(844+texture)/1024;
    }
    let warm=rim*n/4096;
    return demo_rgb(demo_tone((red*gain>>16)+spec+rim/150+warm/40),
                    demo_tone((green*gain>>16)+spec+rim/73+warm/48),
                    demo_tone((blue*gain>>16)+spec+rim/38+warm/60));
}
fn demo_light(o,id,cx,cy){
    let radius=68;let y=label_max(cy-radius,0);
    while y<label_min(cy+radius+1,demo_h){
        let x=label_max(cx-radius,0);while x<label_min(cx+radius+1,demo_w){
            let i=y*demo_w+x;let a=x-cx;let b=y-cy;let d=a*a+b*b;
            if d<radius*radius && demo_z<load64(demo_depth+8*i){
                let glow=label_clamp(load64(o+120)/(40+d)-6,0,255);
                let rays=190-5*label_abs(a+b)-92*label_min(label_abs(a),label_abs(b));
                glow=label_max(glow,rays);
                hud_blend(demo_pixels+i*4,stu_as_rgb(o),glow);
                if d<14{hud_blend(demo_pixels+i*4,0xffffff,255);}
                if d<=49{store64(demo_ids+i*8,id);store64(demo_depth+i*8,demo_z);}
            }x=x+1;
        }y=y+1;
    }return 1;
}
fn demo_object(o,id,cam,planet){
    let pos=demo_center(o,cam,demo_basis+160);
    demo_x=load64(pos);demo_y=load64(pos+8);demo_z=load64(pos+16);
    let kind=load64(o);if demo_z<1{return 0;}
    let cx=demo_w/2+demo_x*demo_f/demo_z;let cy=demo_h/2-demo_y*demo_f/demo_z;
    if kind==3{return demo_light(o,id,cx,cy);}
    let r=load64(o+56);if kind==2{demo_box_axes(o);r=r+load64(o+64)+load64(o+72);}
    let span=2+r*(demo_f+label_max(label_abs(cx-demo_w/2),label_abs(cy-demo_h/2)))/label_max(1,demo_z-r);
    let lamp=demo_basis+200;
    let v=demo_vec(demo_basis+232,load64(lamp)-demo_x,load64(lamp+8)-demo_y,load64(lamp+16)-demo_z);
    fixed3_normalize(v);demo_lx=load64(v)*4096/1000000;demo_ly=load64(v+8)*4096/1000000;demo_lz=load64(v+16)*4096/1000000;
    let y=label_max(cy-span,0);let right=label_min(cx+span,demo_w);let bottom=label_min(cy+span,demo_h);
    while y<bottom{
        let x=label_max(cx-span,0);let dy=(demo_h-2*y-1)*32768/demo_f;
        while x<right{
            let dx=(2*x+1-demo_w)*32768/demo_f;let t=0;
            if kind==1{t=demo_sphere(dx,dy,r);}else{t=demo_box(o,dx,dy);}
            let i=y*demo_w+x;
            if t && t<load64(demo_depth+8*i){
                store64(demo_depth+8*i,t);store64(demo_ids+8*i,id);
                bytes_store32(demo_pixels+4*i,demo_shade(o,planet));
            }x=x+1;
        }y=y+1;
    }return 1;
}
// Procedural ice rings. Intersect the actual tilted plane and depth-test the
// translucent bands so they pass both in front of and behind the planet.
fn demo_rings(o,cam){
    let pos=demo_center(o,cam,demo_basis+160);let r=load64(o+56);let y=0;
    let normal=demo_view(demo_basis+232,-1080,3790,1140);
    let a=load64(normal);let b=load64(normal+8);let c=load64(normal+16);
    let plane=a*load64(pos)+b*load64(pos+8)+c*load64(pos+16);
    while y<demo_h{
        let x=0;let v=(demo_h-2*y-1)*32768/demo_f;
        while x<demo_w{
            let i=y*demo_w+x;let u=(2*x+1-demo_w)*32768/demo_f;
            let d=a*u+b*v+c*65536;
            if d{
                let t=plane*65536/d;
                if t>0 && t<load64(demo_depth+8*i) && label_abs(t-load64(pos+16))<2*r{
                    let dx=(u*t>>16)-load64(pos);let dy=(v*t>>16)-load64(pos+8);let dz=t-load64(pos+16);
                    let rr=dx*dx+dy*dy+dz*dz;
                    if rr>r*r*14/10 && rr<r*r*4{
                        let dist=fixed3_root(rr)*1000/r;let alpha=0;
                        if dist>1190 && dist<1470{alpha=(dist-1190)/3;}
                        if dist>=1470 && dist<1680{alpha=152;}
                        if dist>1720 && dist<1840{alpha=97;}
                        if dist>1870 && dist<1884{alpha=113;}
                        if dist>1930 && dist<1938{alpha=66;}
                        if alpha{
                            alpha=alpha*(178+demo_hash(dist/6,13)%78)/255;
                            if dx>0 && dz>0{alpha=alpha/3;}
                            hud_blend(demo_pixels+i*4,0xe1e6e9,alpha);
                        }
                    }
                }
            }x=x+1;
        }y=y+1;
    }return 1;
}

fn orbit_preview(context,s,rgba,ids,w,h){
    demo_calls=demo_calls+1;
    if demo_fail || w<=0 || h<=0 || w>960 || h>600{return 0;}
    demo_basis=alloc(256);demo_depth=alloc(w*h*8);
    if demo_basis<=0 || demo_depth<=0{hud_release(demo_basis,256);hud_release(demo_depth,w*h*8);return 0;}
    demo_w=w;demo_h=h;demo_pixels=rgba;demo_ids=ids;demo_seed=studio_time(s)/10;
    let cam=demo_camera(s);let show=studio_showcase(s);demo_sky(show);
    let j=0;while j<studio_count(s){
        let o=studio_object(s,j);demo_object(o,j+1,cam,show && !j && load64(o)==1);j=j+1;
    }
    if show && studio_count(s) && load64(studio_object(s,0))==1{demo_rings(studio_object(s,0),cam);}
    hud_release(demo_basis,256);hud_release(demo_depth,w*h*8);
    if context && demo_events{demo_events=0;demo_queue_close(context);}
    return 1;
}
