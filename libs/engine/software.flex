// Device-free rasterizer and exact triangle picking for every backend.
// Camera coordinates and depths are micrometres. Clipping is performed
// before perspective division. Fragments use pixel centres and top-left
// coverage, including on shared edges of translucent triangles.
import "schedule.flex";

global en_sw_stride=192;

fn en_pixels(e) {
    let count=engine_width(e)*engine_height(e);
    if count>load64(e+400) {en_free_image(e);}
    if !load64(e+368) {
        let p=en_alloc(count*4);if !p {return 0;}
        store64(e+368,p);store64(e+400,count);
    }
    return load64(e+368);
}
fn en_sw_buffers(e) {
    if !en_pixels(e) {return 0;}
    let count=load64(e+400);let packet=engine_packet(e);
    if !load64(e+376) {store64(e+376,en_alloc(count*8));}
    if !load64(e+376) {return 0;}
    if (load64(packet+112) || load64(packet+176)) && !load64(e+392) {
        store64(e+392,en_alloc(count*4));if !load64(e+392) {return 0;}
    }
    if load64(packet+112) && !load64(e+6920) {
        let bytes=((engine_width(e)+3)/4)*((engine_height(e)+3)/4)*8;
        store64(e+6920,en_alloc(bytes));if !load64(e+6920) {return 0;}
        store64(e+6928,bytes);
    }
    let size=load64(packet+24);let pixels=size*size;
    if pixels>load64(e+408) {
        let mem=en_alloc(pixels*8);if !mem {return 0;}
        en_release(load64(e+384),load64(e+408)*8);store64(e+384,mem);store64(e+408,pixels);
    }
    return 1;
}
fn en_byte(v) {if v<0 {return 0;}if v>255 {return 255;}return v;}
fn en_norm(v) {
    // Keep squared distances in range before normalizing light vectors.
    let f=1;
    while render__abs(load64(v))>1000000000 || render__abs(load64(v+8))>1000000000 ||
          render__abs(load64(v+16))>1000000000 {
        en_vec(v,load64(v)/2,load64(v+8)/2,load64(v+16)/2);f=f*2;
    }
    let d=fixed3_root(load64(v)*load64(v)+load64(v+8)*load64(v+8)+load64(v+16)*load64(v+16));
    fixed3_normalize(v);return d*f;
}
// Fixed-point approximations of the scene shader for CPU-only hosts. Keep
// the expensive environment lookup and GGX evaluation at the vertices.
fn en_sw_angle(y,x) {
    let a=render__abs(x);let b=render__abs(y);
    let z=en_min(a,b)*1000/en_max(1,en_max(a,b));
    let t=z*(45000+(1000-z)*16)/1000;
    if b>a {t=90000-t;}
    if x<0 {t=180000-t;}
    if y<0 {return -t;}return t;
}
fn en_sw_radiance(e,env,rough,x,y,z) {
    let level=(rough*7+500)/1000;let width=512>>en_min(level,3);
    let azimuth=(180000+en_sw_angle(z,x)+load64(e+6864))%360000;
    let u=azimuth*(width-1)/360000+en_max(level-3,0)*64;
    let a=en_sw_angle(fixed3_root(x*x+z*z),y);
    let row=512-width+a*(width/2-1)/180000;
    return load64(env)+(row*512+u)*4;
}
fn en_sw_env(e,dst,n,v,nv,rough) {
    let x=load64(n)*nv/500-load64(v);
    let y=load64(n+8)*nv/500-load64(v+8);
    let z=load64(n+16)*nv/500-load64(v+16);
    let env=load64(engine_packet(e)+168);
    if !env {
        let t=render__limit(1000000+y,0,2000000);
        return en_vec(dst,45+385*t/2000000,33+527*t/2000000,22+738*t/2000000);
    }
    let p=en_sw_radiance(e,env,rough,x,y,z);let k=0;
    while k<3 {store64(dst+k*8,load8(p+k)*load8(p+k)*32000/65025);k=k+1;}
    return dst;
}
fn en_sw_sky(e,dst,n) {
    let env=load64(engine_packet(e)+168);
    if !env {return en_vec(dst,555,555,555);}
    let x=load64(n);let y=load64(n+8);let z=load64(n+16);
    let u=(180000+en_sw_angle(z,x)+load64(e+6864))%360000*63/360000;
    let row=en_sw_angle(fixed3_root(x*x+z*z),y)*31/180000;
    let p=load64(env)+((row+256)*512+256+u)*4;let k=0;
    while k<3 {store64(dst+k*8,load8(p+k)*load8(p+k)*32000/65025);k=k+1;}
    return dst;
}
fn en_sw_spec(n,v,l,tmp,rough,nv,nl) {
    if !nl {return 0;}
    en_vec(tmp,load64(v)+load64(l),load64(v+8)+load64(l+8),load64(v+16)+load64(l+16));
    if !fixed3_normalize(tmp) {return 0;}
    let nh=render__limit(en_dot(n,load64(tmp),load64(tmp+8),load64(tmp+16))/1000,0,1000);
    let a2=en_max(1,rough*rough*rough*rough/1000000000);
    let d=1000-nh*nh*(1000-a2)/1000000;
    let dist=a2*1000000/(d*d);
    let g=nl*fixed3_root(nv*nv*(1000-a2)/1000+a2*1000)+nv*fixed3_root(nl*nl*(1000-a2)/1000+a2*1000);
    return en_min(64000,dist*nl*500/en_max(1,g));
}
fn en_sw_slice(p,side,x,y) {
    let a=load8(p)*(256-x)+load8(p+1)*x;
    let b=load8(p+side)*(256-x)+load8(p+side+1)*x;
    return (a*(256-y)+b*y)>>8;
}
// Trilinear coverage at a mip level, in 1/256 cells. The outer half
// texel of each level is open sky on the software path.
fn en_sw_density(d,x,y,z) {
    let w=load64(d+8);let limit=(w-1)*256;
    x=x-128;y=y-128;z=z-128;
    if x<0 || y<0 || z<0 || x>=limit || y>=limit || z>=limit {return 0;}
    let p=load64(d)+(x>>8)+w*((y>>8)+w*(z>>8));
    let a=en_sw_slice(p,w,x&255,y&255);let b=en_sw_slice(p+w*w,w,x&255,y&255);
    return (a*(256-(z&255))+b*(z&255))>>16;
}
fn en_sw_grid(g,point,k) {
    return (load64(point+k)-load64(g+k)*1000)*256/(load64(g+24)*1000);
}
fn en_sw_ambient(g,point,n) {
    if !load64(g+56) {return 1000;}
    let x=en_sw_grid(g,point,0);let y=en_sw_grid(g,point,8);let z=en_sw_grid(g,point,16);
    let nx=load64(n);let ny=load64(n+8);let nz=load64(n+16);
    let u=point+128;let v=u+24;
    if render__abs(nz)>950000 {en_vec(u,0,nz,-ny);}else {en_vec(u,ny,-nx,0);}
    fixed3_normalize(u);fixed3_cross(v,n,u);
    let ux=load64(u)*371/1000000;let uy=load64(u+8)*371/1000000;let uz=load64(u+16)*371/1000000;
    let vx=load64(v)*371/1000000;let vy=load64(v+8)*371/1000000;let vz=load64(v+16)*371/1000000;
    let vis=1000;let i=0;
    while i<en_vol_levels {
        let d=g+256+i*64;let t=(load64(g+24)<<i)*1680/load64(g+48);
        if t>5000 {return 180+820*vis/1000;}
        let a=(x>>i)+nx*430/1000000;let b=(y>>i)+ny*430/1000000;let c=(z>>i)+nz*430/1000000;
        let ring=en_sw_density(d,a+ux,b+uy,c+uz)+en_sw_density(d,a-ux,b-uy,c-uz)+
                 en_sw_density(d,a+vx,b+vy,c+vz)+en_sw_density(d,a-vx,b-vy,c-vz);
        let amount=24*en_sw_density(d,a,b,c)+19*ring;
        let blocked=amount*load64(g+56)*1000000/25500/(1000000+t*t);
        vis=vis*(1000-en_min(800,blocked))/1000;i=i+1;
    }
    return 180+820*vis/1000;
}
fn en_sw_lamp(g,point,n,ray,distance,radius,nl) {
    let x=en_sw_grid(g,point,0);let y=en_sw_grid(g,point,8);let z=en_sw_grid(g,point,16);
    let end=distance*256/(load64(g+24)*1000);
    let spread=render__limit(radius*95/100,170,550);
    let t=294;let i=0;let vis=1000;let lod=0;
    while i<20 {
        let width=en_max(256,spread*t/1000);
        if t>=end || vis<40 {return 100+900*vis/1000;}
        if lod<en_vol_levels-1 && width>=(362<<lod) {lod=lod+1;}
        let lift=en_max(0,((256<<lod)*1630-t*nl)/1000);
        let a=x+(load64(n)*lift+load64(ray)*t)/1000000;
        let b=y+(load64(n+8)*lift+load64(ray+8)*t)/1000000;
        let c=z+(load64(n+16)*lift+load64(ray+16)*t)/1000000;
        let blocked=en_sw_density(g+256+64*lod,a>>lod,b>>lod,c>>lod);
        let fade=render__limit(((end-t)*1000/width-100)*10/13,0,1000);
        vis=vis*(1000-blocked*880*fade/255000)/1000;
        t=t+width*97/100;i=i+1;
    }
    return 100+900*vis/1000;
}
fn en_sw_lights(e,tmp,n,v,rough,nv,grid) {
    let result=tmp+304;render__view_zero(result,48);
    let mask=load64(e+296);let slot=e+7680;let lamp=tmp+72;
    let panels=load64(e+6936);let normal=e+6944;
    while mask {
        if mask&1 {
            en_vec(lamp,load64(slot)*1000-load64(tmp),load64(slot+8)*1000-load64(tmp+8),
                   load64(slot+16)*1000-load64(tmp+16));
            // A conservative squared-distance test in mm skips the
            // normalization and square roots for lamps outside their range.
            let x=load64(lamp)/1000;let y=load64(lamp+8)/1000;let z=load64(lamp+16)/1000;
            let range=load64(slot+24);
            if x*x+y*y+z*z<range*range {
                let distance=en_norm(lamp);let d=en_min(1000,distance/range);
                let window=1000-d*d/1000;let attenuation=window*window/(60+d*d/1000);
                if panels&1 {
                    // The portable preview uses a cosine-weighted sphere
                    // with the panel's average half extent.
                    let facing= -en_dot(normal,load64(lamp),load64(lamp+8),load64(lamp+16));
                    attenuation=attenuation*render__limit(facing,0,1000000)/1000000;
                }
                let radius=en_min(1000,load64(slot+40)*1000000/en_max(1,distance));
                let spread=en_min(1000,fixed3_root(rough*rough+440*radius));
                let nl=render__limit(en_dot(n,load64(lamp),load64(lamp+8),load64(lamp+16))/1000,0,1000);
                if grid && nl && attenuation {
                    attenuation=attenuation*en_sw_lamp(grid,tmp,n,lamp,distance,radius,nl)/1000;
                }
                let shine=en_sw_spec(n,v,lamp,tmp+96,spread,nv,nl);let i=0;
                while i<3 {
                    let channel=(load64(slot+32)>>(16-i*8))&255;
                    let gain=attenuation*channel*load64(slot+48)/255000;
                    let p=result+i*8;store64(p,load64(p)+nl*gain/1000);
                    store64(p+24,load64(p+24)+shine*gain/1000);i=i+1;
                }
            }
        }
        mask=mask>>1;slot=slot+56;panels=panels>>1;normal=normal+24;
    }
    return result;
}
// Dense toe and a coarser highlight shoulder for the same display curve.
fn en_sw_curve(e) {
    if load64(e+16128) {return 1;}
    let i=0;
    while i<1024 {
        let x=i;if x>512 {x=512+(i-512)*8;}
        let v=fixed3_root(65025*x*(251*x+3000)/(x*(243*x+59000)+14000000));
        store8(e+16144+i,en_byte(v+v*(255-v)/1700));i=i+1;
    }
    store64(e+16128,1);return 1;
}
fn en_sw_display(e,linear) {
    let x=en_max(0,linear*load64(e+232)/1000);
    if x>512 {x=en_min(1023,512+(x-512)/8);}
    return load8(e+16144+x);
}
// The CPU path computes a face tangent and bitangent once, then samples
// the normal and roughness maps at each vertex alongside the lighting.
fn en_sw_tangent(e,p) {
    let t=e+11200;let b=t+24;
    let u=render_load_f32(p+24,16384);let v=render_load_f32(p+28,16384);
    let du=render_load_f32(p+56,16384)-u;let dv=render_load_f32(p+60,16384)-v;
    let su=render_load_f32(p+88,16384)-u;let sv=render_load_f32(p+92,16384)-v;
    let det=du*sv-dv*su;let sign=1;
    if !det {store64(t+48,0);return 0;}
    if det<0 {sign= -1;}
    let i=0;
    while i<3 {
        let x=render_load_f32(p+i*4,10000);
        let a=render_load_f32(p+32+i*4,10000)-x;let c=render_load_f32(p+64+i*4,10000)-x;
        store64(t+i*8,sign*(a*sv-c*dv));store64(b+i*8,sign*(c*du-a*su));i=i+1;
    }
    store64(t+48,fixed3_normalize(t) && fixed3_normalize(b));return 1;
}
fn en_sw_perturb(e,m,uv,n) {
    let t=e+11200;let b=t+24;let side=t+56;let right=t+80;
    if !load64(t+48) {return 0;}
    let map=en_texel(load64(m+64),m,load64(uv),load64(uv+8));
    fixed3_normalize(n);fixed3_cross(side,n,t);
    if !fixed3_normalize(side) {return 0;}
    fixed3_cross(right,side,n);
    let x=2*load8(map)-255;let y=2*load8(map+1)-255;let z=en_max(1,2*load8(map+2)-255);
    if en_dot(side,load64(b),load64(b+8),load64(b+16))<0 {y= -y;}
    let k=0;
    while k<24 {
        store64(n+k,(load64(right+k)*x+load64(side+k)*y+load64(n+k)*z)/255);k=k+8;
    }
    return 1;
}
// Vertex records: view position, lit RGB, UV, light position, pixel x/y,
// reciprocal depth, direct RGB and shadow bias. Full indirect shading
// also interpolates a world normal, roughness, metalness and Fresnel term.
fn en_sw_position(e,v,n,m,src,out,pass,pick) {
    // Keep world coordinates in the direct-light lanes until shading.
    let tmp=out+112;
    let x=render_load_f32(src,1000000);let y=render_load_f32(src+4,1000000);
    let z=render_load_f32(src+8,1000000);let k=0;
    while k<24 {
        store64(tmp+k,load64(n+128+k)*1000+en_axis(n+152+k,x,y,z)*load64(n+224)/1000);
        k=k+8;
    }
    x=load64(tmp);y=load64(tmp+8);z=load64(tmp+16);
    let dx=x-en_eye(v,0)*1000;let dy=y-en_eye(v,8)*1000;let dz=z-en_eye(v,16)*1000;
    en_vec(out,en_dot(v+136,dx,dy,dz),en_dot(v+160,dx,dy,dz),en_dot(v+184,dx,dy,dz));
    if (pick || pass<2) && !load64(m+80) {return 1;}
    store64(out+48,render_load_f32(src+24,1000000));store64(out+56,render_load_f32(src+28,1000000));
    return 1;
}
fn en_sw_shade(e,v,n,m,src,out,pass) {
    let tmp=e+11008;let normal=tmp+24;let eye=tmp+48;
    let x=load64(out+112);let y=load64(out+120);let z=load64(out+128);let k=0;
    en_vec(tmp,x,y,z);
    if load64(engine_packet(e)+24) && pass!=5 {
        let light=e+2048;let dx=x-load64(light+64)*1000;let dy=y-load64(light+72)*1000;let dz=z-load64(light+80)*1000;
        en_vec(out+64,en_dot(light+136,dx,dy,dz),en_dot(light+160,dx,dy,dz),en_dot(light+184,dx,dy,dz));
    }
    let rgb=en_colour(n,m);let emit=load64(m+24);
    if pass==5 {en_vec(out+24,rgb>>16,(rgb>>8)&255,rgb&255);return 1;}
    if emit>=1000 && pass!=4 {
        let c=0;
        while c<3 {
            let channel=(rgb>>(16-c*8))&255;
            store64(out+24+c*8,channel*channel*emit/65025);c=c+1;
        }
        return 1;
    }
    let nx=render_load_f32(src+12,1000000);let ny=render_load_f32(src+16,1000000);
    let nz=render_load_f32(src+20,1000000);
    if load64(m+64) {
        let norm=en_vec(tmp+144,nx,ny,nz);
        en_sw_perturb(e,m,out+48,norm);nx=load64(norm);ny=load64(norm+8);nz=load64(norm+16);
    }
    en_vec(normal,en_axis(n+152,nx,ny,nz),en_axis(n+160,nx,ny,nz),en_axis(n+168,nx,ny,nz));
    fixed3_normalize(normal);
    if !render_view_proj(v) {
        en_vec(eye,en_eye(v,0)*1000-x,en_eye(v,8)*1000-y,en_eye(v,16)*1000-z);en_norm(eye);
    }else {en_vec(eye,-load64(v+184),-load64(v+192),-load64(v+200));}
    let facing=en_dot(normal,load64(eye),load64(eye+8),load64(eye+16));
    if facing<0 {en_vec(normal,-load64(normal),-load64(normal+8),-load64(normal+16));}
    let nv=render__limit(render__abs(facing)/1000,1,1000);let rim=1000-nv;
    if pass==4 {
        en_vec(out+24,255,176,36);store64(out+136,69+rim*rim/5600);return 1;
    }
    let key=load64(e+288);let ambient=load64(e+280);
    let solar_cos=render__limit(en_dot(normal,load64(e+256),load64(e+264),load64(e+272))/1000,-1000,1000);
    let ndl=en_max(0,solar_cos);let thin=en_max(0,-emit);emit=en_max(emit,0);
    let rough=en_max(90,1000-load64(m+32));let finish=load64(m+40);
    let metal=finish&65535;let coat=(finish>>16)&65535;
    if load64(m+72) {
        let factors=en_texel(load64(m+72),m,load64(out+48),load64(out+56));
        ambient=ambient*load8(factors)/255;
        rough=en_max(90,rough*load8(factors+1)/255);metal=metal*load8(factors+2)/255;
    }
    let key_rough=rough;
    if en_sun_radius(e) && en_scene_quality(e)==ENGINE_FULL {
        key_rough=en_min(1000,fixed3_root(rough*rough+440*en_sun_radius(e)));
    }
    let sun_spec=en_sw_spec(normal,eye,e+256,tmp+96,key_rough,nv,ndl)*key/1000;
    let env=en_sw_env(e,tmp+120,normal,eye,nv,rough);
    let lights=0;
    if !load64(e+7136) || pass!=2 {lights=en_sw_lights(e,tmp,normal,eye,rough,nv,0);}
    let fr=rim*rim*rim*rim*rim/1000000000000;
    if !lights {
        en_copy(out+144,normal,24);en_vec(out+168,rough,metal,fr);
    }
    if finish<0 {
        let ior=(-finish)>>16;let thick=(-finish)&65535;
        let f=(ior-1000)*1000/(ior+1000);f=f*f/1000;
        let bend=thick*(ior-1000)/ior;
        let depth=en_max(1,load64(out+16)/1000);
        let px=en_project_coord(v,0,bend,depth);
        let py=en_project_coord(v,8,bend,depth);
        nx=load64(normal);ny=load64(normal+8);nz=load64(normal+16);
        store64(out+48,-px*en_dot(v+136,nx,ny,nz)/1000);
        store64(out+56,py*en_dot(v+160,nx,ny,nz)/1000);
        store64(out+136,facing);
        k=0;
        while k<3 {
            let power=(load64(e+304)>>(16-k*8))&255;
            store64(out+24+k*8,load64(env+k*8)+sun_spec*power/255+load64(lights+24+k*8));
            store64(out+112+k*8,(rgb>>(16-k*8))&255);k=k+1;
        }
        store64(out+64,f+(1000-f)*fr/1000);return 1;
    }
    let back=0;
    if thin {
        let reverse=en_vec(tmp+400,-load64(normal),-load64(normal+8),-load64(normal+16));
        back=en_sw_sky(e,tmp+376,reverse);
        ndl=render__abs(solar_cos);
    }
    let slope=fixed3_root(en_max(0,1000000-ndl*ndl))*1000/en_max(ndl,80);
    store64(out+136,900+slope*29/10);
    let sky=en_sw_sky(e,tmp+352,normal);
    k=0;
    while k<3 {
        let shift=16-k*8;let c=(rgb>>shift)&255;let power=(load64(e+304)>>shift)&255;
        let albedo=c*c*1000/65025;let diffuse=albedo*(1000-metal)/1000;
        let f0=40+(albedo-40)*metal/1000;
        let f=f0+(1000-f0)*fr/1000;let coated=f+coat*40/1000;
        let solar=(diffuse*en_max(0,solar_cos)*key/1000000+sun_spec*f/1000)*power/255;
        let light=diffuse*load64(sky+k*8)*ambient/1000000+load64(env+k*8)*coated*ambient/520000;
        if lights {light=light+(diffuse*load64(lights+k*8)+f*load64(lights+24+k*8))/1000;}
        if thin {
            let beam=diffuse*en_max(0,-solar_cos)*key/1000000*power/255;
            solar=solar+(beam-solar)*thin/1000;
            light=light+(diffuse*load64(back+k*8)*ambient/1000000-light)*thin/1000;
        }
        store64(out+112+k*8,solar*(1000-emit)/1000);
        store64(out+24+k*8,((light+solar)*(1000-emit)+albedo*emit)/1000);k=k+1;
    }
    return 1;
}
fn en_sw_distance(v,a,plane) {
    let z=load64(a+16);
    if !plane {return z-en_near(v)*1000;}
    if plane==1 {return en_far(v)*1000-z;}
    let k=0;if plane>=4 {k=8;}
    let x=load64(a+k);if plane&1 {x= -x;}
    if render_view_proj(v)==2 {return load64(v+264+k)*1000+x;}
    if render_view_proj(v)==1 {z=render_view_distance(v)*1000;}
    if !k {z=z*render_view_width(v)/render_view_height(v);}
    return z+x*render_view_focal(v)/1000000;
}
fn en_sw_cut(a,b,da,db,dst,bytes) {
    // Use identical interpolation on either winding of a shared edge.
    if da<0 {let p=a;a=b;b=p;let d=da;da=db;db=d;}
    let den=da-db;
    while render__abs(den)>9000000000000 {den=den/2;da=da/2;}
    let f=da*1000000/den;let k=0;
    while k<bytes {
        let x=load64(a+k);let y=load64(b+k);
        store64(dst+k,x+(y-x)*f/1000000);k=k+8;
    }
    return 1;
}
fn en_sw_clip(v,source,count,target,plane,bytes) {
    let a=source+(count-1)*en_sw_stride;let da=en_sw_distance(v,a,plane);
    let used=0;let i=0;
    while i<count {
        let b=source+i*en_sw_stride;let db=en_sw_distance(v,b,plane);
        if (da<0)!=(db<0) {
            en_sw_cut(a,b,da,db,target+used*en_sw_stride,bytes);used=used+1;
        }
        if db>=0 {en_copy(target+used*en_sw_stride,b,bytes);used=used+1;}
        a=b;da=db;i=i+1;
    }
    return used;
}
fn en_sw_screen(v,a) {
    let x=load64(a);let y=load64(a+8);let z=load64(a+16);
    let w=render_view_width(v);let h=render_view_height(v);
    let q=1;let u=0;let t=0;
    if render_view_proj(v)==2 {
        u=x*w*8/(load64(v+264)*1000);t=y*h*8/(load64(v+272)*1000);
    }else {
        if render_view_proj(v)==1 {z=render_view_distance(v)*1000;}
        if z<1 {return 0;}
        // The clipped coordinates can be large in long-range views.
        let f=render_view_focal(v);
        while render__abs(x)>10000000 || render__abs(y)>10000000 {x=x/2;y=y/2;z=en_max(1,z/2);}
        u=x*f*h*8/(z*1000000);t=y*f*h*8/(z*1000000);
        if !render_view_proj(v) {q=4000000000000000/en_max(1000,load64(a+16));}
    }
    en_vec(a+88,w*8+u+load64(v+488),h*8-t-load64(v+496),q);return 1;
}
fn en_sw_edge(a,b,x,y) {
    return (load64(b+88)-load64(a+88))*(y-load64(a+96))-(load64(b+96)-load64(a+96))*(x-load64(a+88));
}
fn en_sw_inside(a,b) {
    return load64(a+96)>load64(b+96) || (load64(a+96)==load64(b+96) && load64(a+88)<load64(b+88));
}
fn en_sw_sample(a,b,c,wa,wb,wc,k) {
    return (load64(a+k)*wa+load64(b+k)*wb+load64(c+k)*wc)/1000000;
}
// Build smaller colour levels only when a software draw needs them.
// Each descriptor has the same pixel pointer and dimension offsets as
// the base texture. Include the last row/column for odd-sized sources.
fn en_sw_pyramid(t) {
    let levels=load64(t+40)-1;
    let bytes=levels*40+load64(t+48)-load64(t+8);
    let data=en_alloc(bytes);if !data {return 0;}
    let src=load64(t);let dst=data+levels*40;
    let w=load64(t+24);let h=load64(t+32);let i=0;
    while i<levels {
        let next_w=en_max(1,w/2);let next_h=en_max(1,h/2);
        let desc=data+i*40;
        store64(desc,dst);store64(desc+24,next_w);store64(desc+32,next_h);
        let y=0;
        while y<next_h {
            let top=y*h/next_h;let bottom=(y+1)*h/next_h;
            let x=0;
            while x<next_w {
                let left=x*w/next_w;let right=(x+1)*w/next_w;
                let weight=(right-left)*(bottom-top);
                let out=dst+(y*next_w+x)*4;
                let k=0;
                while k<4 {
                    let sum=0;let row=top;
                    while row<bottom {
                        let p=src+(row*w+left)*4+k;let end=p+(right-left)*4;
                        while p<end {sum=sum+load8(p);p=p+4;}
                        row=row+1;
                    }
                    store8(out+k,(sum+weight/2)/weight);k=k+1;
                }
                x=x+1;
            }
            y=y+1;
        }
        src=dst;w=next_w;h=next_h;dst=dst+w*h*4;i=i+1;
    }
    store64(t+56,data);store64(t+64,bytes);return data;
}
// Estimate the UV footprint on the clipped triangle before wrapping.
// Screen positions are in sixteenths of a pixel, UVs in millionths.
// Pick the nearest level from the larger derivative in texels per pixel.
fn en_sw_level(t,a,b,c,area) {
    if load64(t+40)<2 {return t;}
    let dx=load64(b+88)-load64(a+88);let dy=load64(b+96)-load64(a+96);
    let ex=load64(c+88)-load64(a+88);let ey=load64(c+96)-load64(a+96);
    let span=0;let k=0;
    while k<16 {
        let n=load64(t+24+k);
        let p=(load64(b+48+k)-load64(a+48+k))*n/1000;
        let q=(load64(c+48+k)-load64(a+48+k))*n/1000;
        span=en_max(span,render__abs(p*ey-q*dy));
        span=en_max(span,render__abs(q*dx-p*ex));k=k+8;
    }
    let rho=span*16/area;if rho<1414 {return t;}
    let level=1;
    while rho>=2828 && level+1<load64(t+40) {level=level+1;rho=rho/2;}
    let chain=load64(t+56);if !chain {chain=en_sw_pyramid(t);}
    if !chain {return t;}
    return chain+(level-1)*40;
}
// The shared bilinear lookup can return alpha alone before a depth,
// shadow or pick write. Keep cutout silhouettes at the original level.
fn en_sw_filter(t,m,u,v,target) {
    let w=load64(t+24);let h=load64(t+32);let wrap=load64(m+88);
    u=en_wrap_uv(u,wrap&3);v=en_wrap_uv(v,wrap>>2);
    let x=render__limit(u*w*1024/1000000-512,0,(w-1)*1024);
    let y=render__limit(v*h*1024/1000000-512,0,(h-1)*1024);
    let p=load64(t)+((y>>10)*w+(x>>10))*4;
    let dx=4*((x>>10)<w-1);let dy=w*4*((y>>10)<h-1);
    let fx=x&1023;let fy=y&1023;let k=0;if !target {k=3;}
    while k<4 {
        let top=load8(p+k)*(1024-fx)+load8(p+k+dx)*fx;
        let bottom=load8(p+k+dy)*(1024-fx)+load8(p+k+dy+dx)*fx;
        let value=(top*(1024-fy)+bottom*fy)/1048576;
        if !target {return value;}
        store8(target+k,value);k=k+1;
    }
    return target;
}
fn en_sw_alpha(m,a,b,c,wa,wb,wc) {
    return en_sw_filter(load64(m+56),m,en_sw_sample(a,b,c,wa,wb,wc,48),en_sw_sample(a,b,c,wa,wb,wc,56),0);
}
// dz/dx, dz/dy in micrometres per shadow texel. Solve once for the
// receiving triangle. The raster image has a downward Y axis.
fn en_sw_gradient(e,a,b,c,size) {
    let step=load64(e+472)*2000/size;
    // A non-casting receiver can be much larger than the light volume.
    // Bound the products below independently of the shadow size.
    let span=0;let k=64;
    while k<88 {
        span=en_max(span,render__abs(load64(b+k)-load64(a+k)));
        span=en_max(span,render__abs(load64(c+k)-load64(a+k)));k=k+8;
    }
    let scale=1+span/30000000;
    let x=(load64(b+64)-load64(a+64))/scale;let y=(load64(a+72)-load64(b+72))/scale;
    let z=(load64(b+80)-load64(a+80))/scale;
    let u=(load64(c+64)-load64(a+64))/scale;let v=(load64(a+72)-load64(c+72))/scale;
    let w=(load64(c+80)-load64(a+80))/scale;
    let det=x*v-u*y;let dx=0;let dy=0;
    if det {
        dx=render__limit((z*v-w*y)*1000/det,-10000,10000)*step/1000;
        dy=render__limit((w*x-z*u)*1000/det,-10000,10000)*step/1000;
    }
    en_vec(e+10912,dx,dy,en_max(1,step));return 1;
}
// A smaller disk filter on CPU. Search a spiral for occluders, then
// compare a second disk at the resulting penumbra radius.
fn en_sw_penumbra(e,size,x,y,z,radius) {
    let map=load64(e+384);let gx=load64(e+10912);let gy=load64(e+10920);
    let step=load64(e+10928);let direct=12*(z>load64(map+(y*size+x)*8));
    let spread=en_min(36,size*radius/2000);if !spread {return direct;}
    let dx=1000;let dy=0;let phase=0;
    while phase<2 {
        let hits=0;let sum=0;let j=0;
        while j<12 {
            let r=spread*j*j/121;
            if phase {r=spread*(2*j+13)/35;}
            let i=dx*r/1000;let k=dy*r/1000;
            if x+i>=0 && x+i<size && y+k>=0 && y+k<size {
                let gap=z+i*gx+k*gy-load64(map+((y+k)*size+x+i)*8);
                if gap>0 {hits=hits+1;sum=sum+gap;}
            }
            let turn=(-737*dx-675*dy)/1000;
            dy=(675*dx-737*dy)/1000;dx=turn;j=j+1;
        }
        if phase {return hits;}
        if !hits {return 0;}
        spread=en_min(36,sum*radius/(hits*step*1000));
        if spread<2 {return direct;}
        phase=phase+1;
    }
    return direct;
}
// CPU version of the solar volume. The segment is already interpolated
// in the orthographic light basis. Distances below are mm. Return the
// surviving throughput in millionths and the added sunlight in thousandths.
fn en_sw_haze(e,size,at,u,v,z) {
    let x=load64(e+7056);let y=load64(e+7064);let start=load64(e+7072);
    let dx=u/1000-x;let dy=v/1000-y;let dz=z/1000-start;
    let len=fixed3_root(dx*dx+dy*dy+dz*dz);
    if !len {return 1000000;}
    let g=load64(e+7048);let d=1000000+g*g+2000*g*dz/len;
    let phase=(1000000-g*g)*250000/(d*fixed3_root(d));
    // Reciprocal second-order approximation to exp(-optical_depth/24).
    let tau=en_min(8000000,len*load64(e+7040)/24);
    let step=1000000000000/(1000000+tau+tau*tau/2000000);
    let r=load64(e+472);let map=load64(e+384);
    let shift=((at*7919)^(at/engine_width(e)*671))&1023;
    let lit=0;let weight=1000000;let i=0;
    while i<24 {
        let t=i*1024+shift;
        let px=x+dx*t/24576;let py=y+dy*t/24576;let pz=start+dz*t/24576;
        if px> -r && px<r && py> -r && py<r && pz> -r && pz<r {
            let j=(r+px)*size/(2*r);let k=(r-py)*size/(2*r);
            if pz*1000<load64(map+(k*size+j)*8) {lit=lit+weight;}
        }
        weight=weight*step/1000000;i=i+1;
    }
    let sun=lit*(1000000-step)/1000000*phase/1000000*load64(e+288)/1000;
    return weight+(sun<<24);
}
// A large floor can be just two triangles. Interpolate the receiving
// point and evaluate visibility here, never just at the floor corners.
fn en_sw_receiver(e,g,a,b,c,wa,wb,wc) {
    let tmp=e+11008;let n=tmp+24;let eye=tmp+48;let v=e+1024;
    let x=en_sw_sample(a,b,c,wa,wb,wc,0);let y=en_sw_sample(a,b,c,wa,wb,wc,8);
    let z=en_sw_sample(a,b,c,wa,wb,wc,16);let k=0;
    while k<24 {
        let diff=en_axis(v+136+k,x,y,z);
        store64(tmp+k,en_eye(v,k)*1000+diff);
        store64(n+k,en_sw_sample(a,b,c,wa,wb,wc,144+k));
        if render_view_proj(v) {diff=load64(v+184+k);}
        store64(eye+k,-diff);k=k+8;
    }
    if !fixed3_normalize(n) {render__view_zero(tmp+304,48);return 1000;}
    let vis=1000;
    if load64(e+280) {vis=en_sw_ambient(g,tmp,n);}
    if load64(e+296) {
        en_norm(eye);
        let nv=render__limit(en_dot(n,load64(eye),load64(eye+8),load64(eye+16))/1000,1,1000);
        en_sw_lights(e,tmp,n,eye,en_sw_sample(a,b,c,wa,wb,wc,168),nv,g);
    }
    return vis;
}
fn en_sw_pixel(e,pass,m,tex,a,b,c,wa,wb,wc,at) {
    let dst=load64(e+368)+at*4;let source=0;
    let alpha=load64(m+8);let shadowed=0;
    if pass==3 && load64(m+40)<0 {
        if en_sw_sample(a,b,c,wa,wb,wc,136)<0 {return 1;}
        let width=engine_width(e);let height=engine_height(e);
        let x=render__limit(at%width+en_sw_sample(a,b,c,wa,wb,wc,48)/1000,0,width-1);
        let y=render__limit(at/width+en_sw_sample(a,b,c,wa,wb,wc,56)/1000,0,height-1);
        let behind=load64(e+392)+(x+y*width)*4;
        let f=en_sw_sample(a,b,c,wa,wb,wc,64);let channel=0;
        while channel<3 {
            let tint=en_sw_sample(a,b,c,wa,wb,wc,112+8*channel);
            let shine=en_sw_display(e,en_sw_sample(a,b,c,wa,wb,wc,24+8*channel));
            let transmitted=load8(behind+channel)*(255+tint)/510;
            store8(dst+channel,(transmitted*(1000-f)+shine*f)/1000);channel=channel+1;
        }
        return 1;
    }
    if pass==4 {alpha=en_sw_sample(a,b,c,wa,wb,wc,136);tex=0;}
    if tex {
        source=en_sw_filter(tex,m,en_sw_sample(a,b,c,wa,wb,wc,48),en_sw_sample(a,b,c,wa,wb,wc,56),e+10936);
        if load64(m+80)<0 {alpha=alpha*load8(source+3)/255;}
    }
    let size=load64(engine_packet(e)+24);
    let scatter=pass==2 && en_haze(e);
    let air=0;
    if size && pass<=3 && (load64(m+24)<1000 || scatter) {
        let r=load64(e+472)*1000;
        let u=en_sw_sample(a,b,c,wa,wb,wc,64);let v=en_sw_sample(a,b,c,wa,wb,wc,72);
        let x=(r+u)*size/(2*r);let y=(r-v)*size/(2*r);
        let z=en_sw_sample(a,b,c,wa,wb,wc,80);
        if scatter {air=en_sw_haze(e,size,at,u,v,z);}
        if load64(m+24)<1000 && x>=0 && y>=0 && x<size && y<size {
            let bias=r*en_sw_sample(a,b,c,wa,wb,wc,136)/1000/size;
            if en_sun_radius(e) && en_scene_quality(e)==ENGINE_FULL {
                shadowed=en_sw_penumbra(e,size,x,y,z-bias,en_sun_radius(e));
            }else {shadowed=12*(z>load64(load64(e+384)+(y*size+x)*8)+bias);}
        }
    }
    let grid=load64(e+7136);let vis=1000;let metal=0;let fr=0;
    if pass!=2 || load64(m+24)>=1000 {grid=0;}
    if grid {
        vis=en_sw_receiver(e,grid,a,b,c,wa,wb,wc);
        metal=en_sw_sample(a,b,c,wa,wb,wc,176);fr=en_sw_sample(a,b,c,wa,wb,wc,184);
    }
    let k=0;
    while k<3 {
        let value=en_sw_sample(a,b,c,wa,wb,wc,24+8*k);
        if grid {
            let channel=(load64(e+10952)>>(16-k*8))&255;let albedo=channel*channel*1000/65025;
            let emit=load64(m+24);
            let unlit=albedo*en_max(0,emit)/1000+en_sw_sample(a,b,c,wa,wb,wc,112+8*k);
            value=unlit+(value-unlit)*vis/1000;
            if load64(e+296) {
                let diffuse=albedo*(1000-metal)/1000;let f0=40+(albedo-40)*metal/1000;
                let f=f0+(1000-f0)*fr/1000;let lights=e+11008+304+k*8;
                value=value+(diffuse*load64(lights)+f*load64(lights+24))*(1000-render__abs(emit))/1000000;
            }
        }
        if shadowed {value=value-en_sw_sample(a,b,c,wa,wb,wc,112+8*k)*shadowed/12;}
        if source {
            let c0=load8(source+k);value=value*c0/255;
            if pass<4 {value=value*c0/255;}
        }
        if scatter {
            let power=(load64(e+304)>>(16-k*8))&255;
            value=value*(air&0xffffff)/1000000+(air>>24)*power/255;
        }
        if pass<4 {value=en_sw_display(e,value);}
        let result=en_byte(value);
        if alpha!=255 {result=(result*alpha+load8(dst+k)*(255-alpha)+127)/255;}
        store8(dst+k,result);k=k+1;
    }
    return 1;
}
// Pick scratch is [x,y,closest depth,ID]. It uses the same clipped triangles
// as rendering without allocating a second ID framebuffer.
fn en_sw_triangle(e,v,n,m,a,b,c,pass,pick,source) {
    let area=en_sw_edge(a,b,load64(c+88),load64(c+96));
    if !area {return 0;}
    if area<0 {let tmp=c;c=b;b=tmp;area= -area;}
    let width=render_view_width(v);let height=render_view_height(v);
    let x0=en_max(0,en_min(load64(a+88),en_min(load64(b+88),load64(c+88)))/16);
    let x1=en_min(width-1,en_max(load64(a+88),en_max(load64(b+88),load64(c+88)))/16);
    let y0=en_max(0,en_min(load64(a+96),en_min(load64(b+96),load64(c+96)))/16);
    let y1=en_min(height-1,en_max(load64(a+96),en_max(load64(b+96),load64(c+96)))/16);
    if pick {
        if load64(pick)<x0 || load64(pick)>x1 || load64(pick+8)<y0 || load64(pick+8)>y1 {return 0;}
        x0=load64(pick);x1=x0;y0=load64(pick+8);y1=y0;
    }
    let za=load64(a+104);let zb=load64(b+104);let zc=load64(c+104);
    let da=(load64(b+96)-load64(c+96))*16;let db=(load64(c+96)-load64(a+96))*16;
    let fa=1-en_sw_inside(b,c);let fb=1-en_sw_inside(c,a);let fc=1-en_sw_inside(a,b);
    let depth=load64(e+376);if !pass {depth=load64(e+384);}
    if !pick && (pass==2 || pass==3) && en_sun_radius(e) && en_scene_quality(e)==ENGINE_FULL &&
       load64(engine_packet(e)+24) && load64(m+40)>=0 && load64(m+24)<1000 {
        en_sw_gradient(e,a,b,c,load64(engine_packet(e)+24));
    }
    let tex=load64(m+56);
    if tex && !pick && (pass==2 || pass==3) && !load64(m+80) && en_scene_quality(e)==ENGINE_FULL {
        tex=en_sw_level(tex,a,b,c,area);
    }
    let y=y0;
    while y<=y1 {
        let pa=en_sw_edge(b,c,x0*16+8,y*16+8);let pb=en_sw_edge(c,a,x0*16+8,y*16+8);
        let x=x0;let at=y*width+x;
        while x<=x1 {
            let pc=area-pa-pb;
            if pa>=fa && pb>=fb && pc>=fc {
                let wa=pa*1000000/area;let wb=pb*1000000/area;let wc=1000000-wa-wb;
                if !render_view_proj(v) {
                    let ta=wa*za;let tb=wb*zb;let sum=ta+tb+wc*zc;
                    // Downscale all numerators together before multiplication.
                    let den=en_max(1,sum/1000000);
                    wa=ta/den;wb=tb/den;wc=1000000-wa-wb;
                }
                let z=en_sw_sample(a,b,c,wa,wb,wc,16);
                let test=load64(m+80);
                if (test>0 || (pick && test<0)) && en_sw_alpha(m,a,b,c,wa,wb,wc)<en_max(1,test) {
                    // This sample is a hole in the surface.
                }else if pick {
                    if pass==5 || z<=load64(pick+16) {store64(pick+16,z);store64(pick+24,load64(n));}
                }else if pass==5 || z<=load64(depth+at*8) {
                    // Unclipped opaque triangles need lighting only once a sample passes depth.
                    // Use the original vertex order even if winding swapped b and c.
                    if source {
                        let j=0;
                        while j<3 {
                            en_sw_shade(e,v,n,m,source+j*32,a+j*en_sw_stride,pass);j=j+1;
                        }
                        source=0;
                    }
                    if pass<=2 {store64(depth+at*8,z);}
                    if pass>=2 {en_sw_pixel(e,pass,m,tex,a,b,c,wa,wb,wc,at);}
                }
            }
            pa=pa+da;pb=pb+db;x=x+1;at=at+1;
        }
        y=y+1;
    }
    return 1;
}
// Most small machined details project to very few sample centres. For a
// triangle entirely inside the view, test those centres before evaluating
// normals and the lighting model. Include edge ties conservatively.
fn en_sw_covered(a,b,c) {
    let x0=(en_min(load64(a+88),en_min(load64(b+88),load64(c+88)))+7)/16;
    let x1=(en_max(load64(a+88),en_max(load64(b+88),load64(c+88)))+8)/16;
    if x0>=x1 {return 0;}
    let y=(en_min(load64(a+96),en_min(load64(b+96),load64(c+96)))+7)/16;
    let y1=(en_max(load64(a+96),en_max(load64(b+96),load64(c+96)))+8)/16;
    if y>=y1 {return 0;}
    if (x1-x0)*(y1-y)>12 {return 1;}
    while y<y1 {
        let x=x0;
        while x<x1 {
            let i=x*16+8;let j=y*16+8;
            let u=en_sw_edge(a,b,i,j);let t=en_sw_edge(b,c,i,j);let w=en_sw_edge(c,a,i,j);
            if (u>=0 && t>=0 && w>=0) || (u<=0 && t<=0 && w<=0) {return 1;}
            x=x+1;
        }
        y=y+1;
    }
    return 0;
}
fn en_sw_inside_view(v,n) {
    let r=load64(n+264);let d=load64(n+336);
    if !load64(n+504) || d-r<=en_near(v) || d+r>=en_far(v) {return 0;}
    let w=render_view_width(v)/2;let h=render_view_height(v)/2;
    return load64(n+400)>= -w && load64(n+408)>= -h && load64(n+416)<=w && load64(n+424)<=h;
}
fn en_sw_object(e,n,mesh,pass,pick) {
    let v=e+1024;if !pass {v=e+2048;}
    let mat=en_mat(e,load64(n+48));
    if !pick && pass==2 {store64(e+10952,en_colour(n,mat));}
    let bytes=144;if load64(e+7136) && pass==2 {bytes=en_sw_stride;}
    if pick || pass<2 {bytes=24;if load64(mat+80) {bytes=64;}}
    let inside=pass && en_sw_inside_view(v,n);let i=0;
    while i<load64(mesh+16) {
        let a=e+11520;let b=e+11520+12*en_sw_stride;let count=3;let j=0;
        while j<3 {
            en_sw_position(e,v,n,mat,load64(mesh)+(i+j)*32,a+j*en_sw_stride,pass,pick);j=j+1;
        }
        // Large meshes may intersect the frustum even when individual triangles do not.
        let local=inside;
        if !inside && pass==2 && !pick {
            local=1;let side=0;
            while local && side<6 {
                let hits=(en_sw_distance(v,a,side)>=0)+(en_sw_distance(v,a+en_sw_stride,side)>=0)+
                         (en_sw_distance(v,a+2*en_sw_stride,side)>=0);
                if !hits {count=0;}
                if hits<3 {local=0;}
                side=side+1;
            }
        }
        let source=0;
        if local && count {
            if !en_sw_screen(v,a) || !en_sw_screen(v,a+en_sw_stride) || !en_sw_screen(v,a+2*en_sw_stride) ||
               !en_sw_covered(a,a+en_sw_stride,a+2*en_sw_stride) {count=0;}
        }
        if count && local && !pick && pass==2 && en_scene_quality(e)==ENGINE_FAST &&
           !load64(mat+64) && load64(mat+40)>=0 {
            source=load64(mesh)+i*32;
        }else if count && !pick && pass>=2 {
            if load64(mat+64) {en_sw_tangent(e,load64(mesh)+i*32);}
            j=0;
            while j<3 {
                en_sw_shade(e,v,n,mat,load64(mesh)+(i+j)*32,a+j*en_sw_stride,pass);j=j+1;
            }
        }
        let plane=0;if local {plane=6;}
        while count>=3 && plane<6 {
            let all=1;let any=0;j=0;
            while j<count {
                let keep=en_sw_distance(v,a+j*en_sw_stride,plane)>=0;
                all=all && keep;any=any || keep;j=j+1;
            }
            if !any {count=0;}
            else if !all {count=en_sw_clip(v,a,count,b,plane,bytes);let tmp=a;a=b;b=tmp;}
            plane=plane+1;
        }
        j=0;
        while !local && j<count {
            if !en_sw_screen(v,a+j*en_sw_stride) {count=0;}j=j+1;
        }
        j=2;
        while j<count {
            en_sw_triangle(e,v,n,mat,a,a+(j-1)*en_sw_stride,a+j*en_sw_stride,pass,pick,source);j=j+1;
        }
        i=i+3;
    }
    return 1;
}
// Extract highlights at quarter resolution, then run a separable
// binomial filter. The alpha byte is scratch for full-resolution luma
// until the result is written to the other (opaque) colour buffer.
fn en_sw_bright(src,w,h,out) {
    let y=0;
    while y<h {
        let x=0;
        while x<w {
            let r=0;let g=0;let b=0;let j=y;
            let right=en_min(w,x+4);let bottom=en_min(h,y+4);
            while j<bottom {
                let i=x;let p=src+(j*w+x)*4;
                while i<right {
                    let a=load8(p);let c=load8(p+1);let d=load8(p+2);
                    store8(p+3,(3*a+6*c+d)/10);
                    r=r+en_max(0,a-155);g=g+en_max(0,c-155);b=b+en_max(0,d-155);
                    i=i+1;p=p+4;
                }
                j=j+1;
            }
            let n=(bottom-y)*(right-x);
            store8(out,r/n);store8(out+1,g/n);store8(out+2,b/n);
            out=out+4;x=x+4;
        }
        y=y+4;
    }
    return 1;
}
fn en_sw_blur(src,dst,rows,length,stride,row_step) {
    let y=0;
    while y<rows {
        let i=0;
        while i<length {
            let a=en_min(2,i)*stride;let b=en_min(1,i)*stride;
            let d=en_min(1,length-1-i)*stride;let f=en_min(2,length-1-i)*stride;
            let k=0;let q=y*row_step+i*stride;
            while k<3 {
                let p=src+q+k;
                store8(dst+q+k,(load8(p-a)+load8(p+f)+4*(load8(p-b)+load8(p+d))+6*load8(p)+8)/16);
                k=k+1;
            }
            i=i+1;
        }
        y=y+1;
    }
    return 1;
}
fn en_sw_post(e) {
    let dst=load64(e+392);let src=load64(e+368);
    let w=engine_width(e);let h=engine_height(e);let y=0;
    let bw=(w+3)/4;let bh=(h+3)/4;let bloom=load64(e+6920);let tmp=bloom+bw*bh*4;
    en_sw_bright(src,w,h,bloom);
    en_sw_blur(bloom,tmp,bh,bw,4,4*bw);en_sw_blur(tmp,bloom,bw,bh,4*bw,4);
    while y<h {
        let x=0;let dy=(2*y+1-h)*500/h;
        let v=render__limit(2*y-3,0,(bh-1)*8);let down=((v>>3)+1<bh)*4*bw;
        while x<w {
            let at=(y*w+x)*4;let dx=(2*x+1-w)*500/w;
            let gain=1000-52*(dx*dx+dy*dy)/100000;
            let u=render__limit(2*x-3,0,(bw-1)*8);let right=((u>>3)+1<bw)*4;
            let light=bloom+((v>>3)*bw+(u>>3))*4;
            // Reconstruct high-contrast edges along the direction of
            // least variation. Straight lines and flat areas stay sharp.
            let p=src+at;let mx=0;let my=0;
            if x && y && x<w-1 && y<h-1 {
                let l=load8(p+3);
                let ax=render__abs(load8(p-1)-l)+render__abs(load8(p+7)-l);
                let ay=render__abs(load8(p+3-w*4)-l)+render__abs(load8(p+3+w*4)-l);
                if ax+ay>48 {mx=(ay*6+(ax+ay)/2)/(ax+ay);my=6-mx;}
            }
            let k=0;
            while k<3 {
                let channel=load8(p+k);
                if mx || my {
                    let a=(load8(p+k-4)+load8(p+k+4))*mx;
                    let b=(load8(p+k-4*w)+load8(p+k+4*w))*my;
                    channel=(20*channel+a+b+16)/32;
                }
                let above=load8(light+k)*(8-(u&7))+load8(light+right+k)*(u&7);
                let below=load8(light+down+k)*(8-(u&7))+load8(light+down+right+k)*(u&7);
                let glow=(above*(8-(v&7))+below*(v&7)+64)/128;
                store8(dst+at+k,en_byte((channel+glow)*gain/1000));
                k=k+1;
            }
            store8(dst+at+3,255);x=x+1;
        }
        y=y+1;
    }
    store64(e+368,dst);store64(e+392,src);return 1;
}
fn en_sw_backdrop(e,pixels) {
    let v=e+1024;let ray=e+7168;let env=load64(engine_packet(e)+168);
    let w=engine_width(e);let h=engine_height(e);let y=0;
    let den=render_view_focal(v)*h;
    while y<h {
        let x=0;
        while x<w {
            let u=0;let t=0;
            if !render_view_proj(v) {
                u=((2*x+1-w)*8-load64(v+488))*125000000000/den;
                t=((h-2*y-1)*8-load64(v+496))*125000000000/den;
            }
            let k=0;
            while k<24 {
                let r=(load64(v+136+k)*u+load64(v+160+k)*t)/1000000+load64(v+184+k);
                store64(ray+k,r/128);k=k+8;
            }
            let p=en_sw_radiance(e,env,load64(e+6872),load64(ray),load64(ray+8),load64(ray+16));
            let dst=pixels+4*(y*w+x);k=0;
            while k<3 {
                let c=load8(p+k);store8(dst+k,en_sw_display(e,c*c*32*load64(e+6880)/65025));k=k+1;
            }
            x=x+1;
        }
        y=y+1;
    }
    return 1;
}
fn en_sw_draw(e) {
    if !en_sw_buffers(e) {return 0;}
    if load64(e+6888)==load64(e+144) {return en_reuse_image(e);}
    en_sw_curve(e);
    let p=engine_packet(e);let count=load64(p)*load64(p+8);
    let bg=load64(p+16);let pixels=load64(e+368);let depth=load64(e+376);
    let i=0;
    while i<count {
        let dst=pixels+i*4;store8(dst,bg>>16);store8(dst+1,bg>>8);store8(dst+2,bg);store8(dst+3,255);
        store64(depth+i*8,2000000000000);i=i+1;
    }
    if en_sky(e) {en_sw_backdrop(e,pixels);}
    if en_haze(e) {
        let view=e+1024;
        en_camera_point(e+2048,en_eye(view,0),en_eye(view,8),en_eye(view,16),e+7056);
    }
    if load64(p+120) {
        i=0;
        while i<load64(p+24)*load64(p+24) {
            store64(load64(e+384)+i*8,2000000000000);i=i+1;
        }
    }
    i=0;let copied=0;
    while i<load64(p+80) {
        let cmd=load64(p+72)+i*40;let j=0;
        if !copied && load64(cmd)==3 && load64(p+176) {
            en_copy(load64(e+392),pixels,count*4);copied=1;
        }
        while j<load64(cmd+32) {
            let n=load64(load64(e+416)+(load64(cmd+24)+j)*8);
            en_sw_object(e,n,load64(cmd+8),load64(cmd),0);j=j+1;
        }
        i=i+1;
    }
    if load64(p+112) {en_sw_post(e);}
    store64(e+6888,load64(e+144));
    en_stat(e,ENGINE_DRAW_CALLS,engine_stat(e,ENGINE_BATCHES));return 1;
}
fn engine_pick(e,x,y) {
    if engine_pass_packet(e) {return 0;}
    if !e || x<0 || y<0 || x>=engine_width(e) || y>=engine_height(e) || (load64(e+152)&3) {return 0;}
    let p=engine_packet(e);let pick=en_vec(e+10880,x,y,2000000000000);store64(pick+24,0);
    let i=0;let u=x-engine_width(e)/2;let v=engine_height(e)/2-y;
    while i<load64(p+144) {
        let n=load64(load64(e+416)+i*8);let rect=n+400;
        if load64(n+504) && u>=load64(rect) && u<=load64(rect+16) && v>=load64(rect+8) && v<=load64(rect+24) {
            en_sw_object(e,n,en_mesh(e,load64(n+328)),load64(n+352),pick);
        }
        i=i+1;
    }
    return load64(pick+24);
}
// Focus is measured along the optical axis, so an off-centre hit on
// a flat front face gives the same focal plane as a hit in the middle.
fn engine_focus_at(e,x,y) {
    if !e || render_view_proj(e+1024) || !engine_pick(e,x,y) {return 0;}
    let z=(load64(e+10880+16)+500)/1000;
    if z<1 || z>100000000 {return 0;}
    return z;
}
