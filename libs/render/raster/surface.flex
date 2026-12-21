import "barycentric.flex";
import "../materials/shade.flex";

fn rz_frame(o,x,y,z,u,v) {
    let p=gpu_thread_x()*8;
    let nx=pt_axis(o+64,x,y,z);let ny=pt_axis(o+72,x,y,z);let nz=pt_axis(o+80,x,y,z);
    if !(nx|ny|nz) {ny=65536;}
    let s=pt_norm(nx,ny,nz);
    gpu_shared_store64(p,pt_unit(nx,s));gpu_shared_store64(p+512,pt_unit(ny,s));
    gpu_shared_store64(p+1024,pt_unit(nz,s));
    gpu_shared_store64(p+1536,u);gpu_shared_store64(p+2048,v);return 0;
}
fn rz_vertex_value(src,stride,i) {
    if stride==64 {return pt_int(gpu_load_u32(src+i*4));}
    return load64(src+i*8);
}
fn rz_flat(o,src,stride,u,v) {
    let x=rz_vertex_value(src,stride,0);let y=rz_vertex_value(src,stride,1);let z=rz_vertex_value(src,stride,2);
    let a=rz_vertex_value(src,stride,3)-x;let b=rz_vertex_value(src,stride,4)-y;let c=rz_vertex_value(src,stride,5)-z;
    let d=rz_vertex_value(src,stride,6)-x;let e=rz_vertex_value(src,stride,7)-y;let f=rz_vertex_value(src,stride,8)-z;
    x=b*f-c*e;y=c*d-a*f;z=a*e-b*d;
    while film_abs(x)>536870912 || film_abs(y)>536870912 || film_abs(z)>536870912 {x=x>>1;y=y>>1;z=z>>1;}
    return rz_frame(o,x,y,z,u,v);
}
fn rz_interp(p,stride,u,v) {
    return (load64(p)*(65536-u-v)+load64(p+stride)*u+load64(p+stride*2)*v)>>16;
}
fn rz_mesh(o,q,k,x,y,depth) {
    let stride=load64(o+184);let src=load64(o+176)+k*stride;
    let weights=rz_bary(q,x,y,depth);gpu_shared_store64(gpu_thread_x()*8+2560,weights);let u=rz_x(weights);let v=rz_y(weights);
    let id=load64(o+8);
    if stride==64 {
        let attr=load64(o+232)+k*128;
        let a=rz_interp(attr,24,u,v);let b=rz_interp(attr+8,24,u,v);let c=rz_interp(attr+16,24,u,v);
        let s=rz_interp(attr+72,16,u,v);let t=rz_interp(attr+80,16,u,v);
        if a|b|c {rz_frame(o,a,b,c,s,t);}
        else {rz_flat(o,src,stride,s,t);}
        if !id {id=(load64(attr+120)&65535)+load64(o+248);}
    }else {
        rz_flat(o,src,stride,u,v);
        if !id {id=load64(src+72)+load64(o+248);}
    }
    return id;
}
fn rz_solid(o,k,x,y,z) {
    x=x-load64(o+40);y=y-load64(o+48);z=z-load64(o+56);
    let a=pt_dot(o+64,x,y,z);let b=pt_dot(o+88,x,y,z);let c=pt_dot(o+112,x,y,z);
    let u=a;let v=b;
    if load64(o)==2 {
        let axis=k>>2;
        let sign=((k&2)-1)*65536;
        if !axis {u=c;a=sign;b=0;c=0;}
        else if axis==1 {v=c;a=0;b=sign;c=0;}
        else {a=0;b=0;c=sign;}
    }else if load64(o)==4 {
        if k&2 {a=0;b=((k&1)*2-1)*65536;c=0;}else {b=0;}
    }
    rz_frame(o,a,b,c,u,v);return load64(o+8);
}
fn rz_paint(m,o) {
    let p=gpu_thread_x()*8;
    let u=pt_mul(gpu_shared_load64(p+1536),load64(m+56));
    let v=pt_mul(gpu_shared_load64(p+2048),load64(m+56));
    let base=load64(m);let tex=load64(m+64);
    if tex {
        let w=load64(m+72);let h=load64(m+80);
        let x=((u&65535)*w)>>16;let y=((v&65535)*h)>>16;
        base=pt_product(base,load64(tex+(y*w+x)*8));
    }
    let kind=load64(m+48);
    if kind==1 && (((u>>16)^(v>>16))&1) {return film_scale(base,500);}
    if kind==2 || kind==3 {
        let id=film_hash((u>>16)+(v>>16)*311+load64(o+16)*23);
        let a=u&65535;let b=v&65535;let s=2300+(id>>1);
        if a<2600 || b<2200 {s=s>>3;}
        if a<700 || b<650 {s=3800;}
        if id<350 {s=s>>2;}
        if kind==3 && id>2100 && a>7000 && a<57000 && b>11000 && b<17200 {
            return film_scale(base,700)|(1<<48);
        }
        if id<520 && (film_abs(a-32768)<180 || film_abs(b-32768)<180) {s=120;}
        return film_scale(base,s);
    }
    if kind==4 {
        let row=(v*2)>>16;let tx=u+film_hash(row)*37;
        let a=tx&65535;let b=(v*2)&65535;let key=film_hash((tx>>16)+row*101);
        let s=3500+key/6;if key<480 {s=2900;}
        if a<1400 || b<1720 {s=s/5;}else if b<2300 || a<2050 {s=4700;}
        if key>3400 && a>36000 && a<60200 && b>11000 && b<54000 {
            s=2300;if ((b*9)&65535)<24000 {s=460;}
        }
        let strip=film_abs(v);
        if (strip>481000 && strip<554000) || (strip>576000 && strip<594000) {base=0x008003400da0;}
        return film_scale(base,s);
    }
    return base;
}
