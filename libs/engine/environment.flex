import "scene.flex";

// Equirectangular studio radiance. Square-root coding gives RGBA8 textures
// a 32x linear range (white = 1, brightest value = 32). The first
// 512x256 image and successively blurrier levels share a 512x512 atlas.
// Filtering in linear light preserves narrow, bright highlights.
fn en_panel(x,y,cx,cy,rx,ry,edge) {
    let a=render__abs(x-cx);let b=render__abs(y-cy);
    if a>256 {a=512-a;}
    return render__limit(1000-en_max(a-rx,b-ry)*1000/edge,0,1000);
}
fn en_studio_pixel(dst,x,y) {
    let dome=render__limit(143-y,0,100);
    let floor=render__limit(y-128,0,100);
    let key=en_panel(x,y,345,76,23,26,6);
    let soft=en_panel(x,y,230,41,95,9,10);
    let strip=en_panel(x,y,150,99,5,39,2);
    let fill=en_panel(x,y,418,106,11,45,5);
    let rim=en_panel(x,y,38,86,17,14,8);
    let horizon=en_panel(x,y,200,134,256,1,7);
    let base=1400+dome*dome*2+floor*20+horizon*7;
    // Large warm softbox, cool narrow cards and a warm rear rim.
    let r=base+key*1060+soft*145+strip*260+fill*186+rim*1340;
    let g=base+dome*48+key*920+soft*166+strip*550+fill*272+rim*640;
    let b=base+dome*130+key*715+soft*208+strip*940+fill*540+rim*218;
    store8(dst,fixed3_root(r*65025/2097152));store8(dst+1,fixed3_root(g*65025/2097152));
    store8(dst+2,fixed3_root(b*65025/2097152));store8(dst+3,255);return 1;
}
// A 2x2 source pyramid supplies a footprint for each importance sample.
// Weight by the spherical area of each latitude band, in linear radiance.
fn en_probe_pyramid(data) {
    let width=512;let height=256;let src=data;
    while width>16 {
        let dst=src+height*2048;let y=0;
        while y<height/2 {
            let a=fixed3_sin((4*y+1)*90000/height);
            let b=fixed3_sin((4*y+3)*90000/height);
            let x=0;
            while x<width/2 {
                let p=src+y*4096+x*8;let out=dst+y*2048+x*4;
                let k=0;
                while k<3 {
                    let u=load8(p+k);let v=load8(p+k+4);
                    let s=load8(p+k+2048);let t=load8(p+k+2052);
                    let energy=((u*u+v*v)*a+(s*s+t*t)*b)/(2*(a+b));
                    store8(out+k,(fixed3_root(4*energy)+1)/2);k=k+1;
                }
                store8(out+3,255);x=x+1;
            }
            y=y+1;
        }
        src=dst;width=width/2;height=height/2;
    }
    return 1;
}
// Sample GGX half vectors with N=V, conditioned on positive N.L. The
// reflected light has cos(theta) = (1-u-a²u)/(1-u+a²u), with a = rough².
// Each record holds the local light direction and the footprint in base
// texels at the equator. Rotate the whole kernel once per output latitude.
fn en_probe_kernel(rays,level,count) {
    let a2=level*level*level*level*1000000/2401;
    let i=0;
    while i<count {
        let u=(2*i+1)*500000000000/(count*(1000000+a2));
        let k=1000000-u;let t=u*a2/1000000;
        let z=(k-t)*1000000/(k+t);let r=fixed3_root(1000000000000-z*z);
        let angle=i*137508;let dst=rays+i*32;
        en_vec(dst,z,r*fixed3_cos(angle)/1000000,r*fixed3_sin(angle)/1000000);
        // 1/(N * pdf(L)) divided by 2*pi²/(512*256), in thousandths.
        let d=(1000000+a2-z*(1000000-a2)/1000000)/2;
        store64(dst+24,(d*d/(a2*count))*83443000/(1000000+a2));i=i+1;
    }
    return 1;
}
fn en_probe_row(src,rays,taps,count,latitude) {
    let c=fixed3_cos(latitude);let s=fixed3_sin(latitude);let i=0;let total=0;
    while i<count {
        let ray=rays+32*i;let tap=taps+48*i;
        let a=load64(ray);let b=load64(ray+8);let z=load64(ray+16);
        let x=(c*a-s*b)/1000000;let y=(s*a+c*b)/1000000;
        let rho=fixed3_root(x*x+z*z);
        let area=load64(ray+24)*1000000/en_max(25000,rho);
        let w=512;
        while area>2000 && w>16 {area=area/4;w=w/2;}
        // Longitude is a relative rotation. The output column already
        // includes the panorama's half-turn from -pi to the +X direction.
        let u=fixed3_atan2_mdeg(z,x)*w*256/360000+w*256-128;
        let v=render__limit(fixed3_atan2_mdeg(rho,y)*w*128/180000-128,0,(w/2-1)*256);
        let row=src+(512-w+v/256)*2048;let next=row;
        if v/256+1<w/2 {next=row+2048;}
        en_vec(tap,row,next,w);en_vec(tap+24,u,v&255,a);
        total=total+a;i=i+1;
    }
    return total;
}
fn en_probe_filter(dst,taps,count,weight,longitude) {
    let red=0;let green=0;let blue=0;let tap=taps;
    while tap<taps+count*48 {
        let w=load64(tap+16);let u=load64(tap+24)+longitude*w/512;
        let x=(u>>8)&(w-1);let j=((x+1)&(w-1))*4;
        let p=load64(tap);let q=load64(tap+8);let sx=u&255;let sy=load64(tap+32);
        let nl=load64(tap+40);let k=0;
        while k<3 {
            let a=load8(p+x*4+k);let b=load8(p+j+k);
            let c=load8(q+x*4+k);let d=load8(q+j+k);
            let energy=((a*a*(256-sx)+b*b*sx)*(256-sy)+(c*c*(256-sx)+d*d*sx)*sy)*nl;
            if !k {red=red+energy;}else if k==1 {green=green+energy;}else {blue=blue+energy;}
            k=k+1;
        }
        tap=tap+48;
    }
    store8(dst,(fixed3_root(red/(weight*16384))+1)/2);
    store8(dst+1,(fixed3_root(green/(weight*16384))+1)/2);
    store8(dst+2,(fixed3_root(blue/(weight*16384))+1)/2);store8(dst+3,255);return 1;
}
// Sharp base, then seven lobe widths. The roughest five retain 64x32
// directional samples each. Duplicate the seam and use one value per pole.
fn en_prefilter(data) {
    let bytes=1048576+128*80;let src=en_alloc(bytes);if !src {return 0;}
    let rays=src+1048576;let taps=rays+128*32;
    en_copy(src,data,524288);en_probe_pyramid(src);
    let level=1;
    while level<=7 {
        let w=64;let count=128;let left=(level-3)*64;let top=448;
        if level<3 {w=512>>level;count=32*level;left=0;top=512-w;}
        en_probe_kernel(rays,level,count);
        let y=0;
        while y<w/2 {
            let latitude=90000-y*180000/(w/2-1);
            let weight=en_probe_row(src,rays,taps,count,latitude);
            let row=data+((top+y)*512+left)*4;let x=0;
            while x<w {
                if x && (!y || y==w/2-1 || x==w-1) {en_copy(row+4*x,row,4);}
                else {en_probe_filter(row+4*x,taps,count,weight,x*131072/(w-1));}
                x=x+1;
            }
            y=y+1;
        }
        level=level+1;
    }
    en_release(src,bytes);return 1;
}
// Diffuse irradiance needs a hemisphere convolution. Integrate the first
// three spherical harmonic bands in Cartesian form, weighting latitude rows
// by solid angle. The cosine-kernel factors for bands 0,1,2 are 1,2/3,1/4.
// Store the resulting smooth 64x32 map in unused space beside specular LOD 1.
fn en_moments(f,x,y,z) {
    en_vec(f,1024,x,y);en_vec(f+24,z,x*x/1024,y*y/1024);
    en_vec(f+48,z*z/1024,x*y/512,y*z/512);store64(f+72,x*z/512);return f;
}
fn en_irradiance(data) {
    let mem=en_alloc(8704);if !mem {return 0;}
    let basis=mem+8192;let sums=basis+80;let x=0;
    while x<512 {
        let a=(2*x+1)*180000/512-180000;
        store64(mem+16*x,fixed3_cos(a));store64(mem+16*x+8,fixed3_sin(a));x=x+1;
    }
    let y=0;let weight=0;
    while y<256 {
        let a=90000-(2*y+1)*90000/256;
        let r=fixed3_cos(a)*1024/1000000;let h=fixed3_sin(a)*1024/1000000;
        weight=weight+512*r;x=0;
        while x<512 {
            en_moments(basis,load64(mem+16*x)*r/1000000,h,load64(mem+16*x+8)*r/1000000);
            let pixel=data+(512*y+x)*4;let c=0;
            while c<3 {
                let energy=load8(pixel+c)*load8(pixel+c)*r;
                let coeff=sums+80*c;let k=0;
                while k<80 {
                    store64(coeff+k,load64(coeff+k)+load64(basis+k)*energy);k=k+8;
                }
                c=c+1;
            }
            x=x+1;
        }
        y=y+1;
    }
    let i=0;
    while i<240 {store64(sums+i,load64(sums+i)/weight);i=i+8;}
    y=0;
    while y<32 {
        let a=90000-y*180000/31;
        let r=fixed3_cos(a)*1024/1000000;let h=fixed3_sin(a)*1024/1000000;
        x=0;
        while x<64 {
            let lon=x*360000/63-180000;
            en_moments(basis,fixed3_cos(lon)*r/1000000,h,fixed3_sin(lon)*r/1000000);
            let pixel=data+((y+256)*512+256+x)*4;let c=0;
            while c<3 {
                let coeff=sums+80*c;let sum=0;let k=0;
                while k<80 {
                    let factor=15;if !k {factor=3;}else if k<32 {factor=16;}
                    let product=load64(basis+k)*load64(coeff+k);
                    if k>=56 {product=product/2;}
                    sum=sum+product*factor;k=k+8;
                }
                store8(pixel+c,en_min(255,fixed3_root(en_max(load64(coeff)/16384,sum/8388608))));
                c=c+1;
            }
            store8(pixel+3,255);x=x+1;
        }
        y=y+1;
    }
    en_release(mem,8704);return 1;
}
// Integrate each source texel's overlap before clipping to the atlas
// range. Point sampling a large HDR panorama can lose small light sources.
fn en_probe_source(dst,x,y,image,w,h) {
    let red=0;let green=0;let blue=0;
    let bottom=(y+1)*h;let right=(x+1)*w;
    let row=y*h;
    while row<bottom {
        let next=en_min(bottom,(row/256+1)*256);
        let base=image+row/256*w*24;let column=x*w;
        while column<right {
            let end=en_min(right,(column/512+1)*512);
            let pixel=base+column/512*24;let weight=(next-row)*(end-column);
            red=red+render__limit(load64(pixel),0,4294967295)*weight;
            green=green+render__limit(load64(pixel+8),0,4294967295)*weight;
            blue=blue+render__limit(load64(pixel+16),0,4294967295)*weight;
            column=end;
        }
        row=next;
    }
    let weight=w*h;
    store8(dst,fixed3_root(en_min(2097152,red/weight)*65025/2097152));
    store8(dst+1,fixed3_root(en_min(2097152,green/weight)*65025/2097152));
    store8(dst+2,fixed3_root(en_min(2097152,blue/weight)*65025/2097152));
    store8(dst+3,255);return 1;
}
// Input is a top-down linear RGB Q16 image, three words per pixel, as
// returned by asset_hdr_pixels. A null image builds the procedural studio.
// Keep the filtered atlas when several scenes use the same lighting.
// The caller owns it until engine_environment_free, and each scene takes
// its own immutable copy through the regular texture cache.
fn engine_environment_bake(image,w,h) {
    if image && (w<1 || h<1 || w>32767 || h>32767 || w*h>16777216) {return 0;}
    let data=en_alloc(1048576);if !data {return 0;}
    let y=0;
    while y<256 {
        let x=0;
        while x<512 {
            let dst=data+(y*512+x)*4;
            if image {en_probe_source(dst,x,y,image,w,h);}
            else {en_studio_pixel(dst,x,y);}
            x=x+1;
        }
        y=y+1;
    }
    if en_prefilter(data) && en_irradiance(data) {return data;}
    return engine_environment_free(data);
}
fn engine_environment_free(data) {if data {en_release(data,1048576);}return 0;}
fn en_environment_select(e,id) {
    if !id {return 0;}
    store64(e+6912,2);
    if load64(engine_packet(e)+168)==en_tex(e,id) {return 1;}
    en_reset_budget(e);store64(engine_packet(e)+168,en_tex(e,id));return en_change(e,4);
}
fn engine_environment_apply(e,data) {
    if !e || !data {return 0;}
    return en_environment_select(e,en_asset(e,data,1048576,0,512,512,0));
}
fn engine_environment(e,image,w,h) {
    if !e {return 0;}
    let id=load64(e+496);
    if image || !id {
        let data=engine_environment_bake(image,w,h);if !data {return 0;}
        id=en_asset(e,data,1048576,0,512,512,0);
        engine_environment_free(data);
        if !image {store64(e+496,id);}
    }
    return en_environment_select(e,id);
}
fn engine_studio(e) {return engine_environment(e,0,0,0);}
// Rotate the lighting and backdrop together. A zero background intensity
// keeps environment lighting with an independently chosen clear colour.
fn engine_sky(e,yaw,blur,intensity) {
    if !e || blur<0 || blur>1000 || intensity<0 || intensity>16000 {return 0;}
    yaw=(yaw%360000+360000)%360000;
    if yaw==load64(e+6864) && blur==load64(e+6872) && intensity==load64(e+6880) {return 1;}
    en_vec(e+6864,yaw,blur,intensity);return en_change(e,4);
}
fn en_sky(e) {return load64(engine_packet(e)+168) && load64(e+6880);}
fn engine_clear_environment(e) {
    if !e {return 0;}
    store64(e+6912,2);
    if !load64(engine_packet(e)+168) {return 1;}
    en_reset_budget(e);store64(engine_packet(e)+168,0);return en_change(e,4);
}
