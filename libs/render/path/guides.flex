import "math.flex";
fn pt_project(cam,x,y,z,axis) {
    x=x-load64(cam);y=y-load64(cam+8);z=z-load64(cam+16);
    let depth=pt_dot(cam+72,x,y,z);
    if depth<16 {return 0;}
    let r=pt_div16(pt_dot(cam+axis,x,y,z),depth);
    let lens=load64(gpu_launch_word(2)+248);
    let k1=load64(lens+8);let k2=load64(lens+16);
    if k1 || k2 {
        // Invert the lens mapping used by the primary ray generator.
        let s=pt_div16(pt_dot(cam+72-axis,x,y,z),depth);
        let radius=pt_min(1048576,pt_mul(r,r)+pt_mul(s,s));
        let scale=65536;let i=0;
        while i<4 {
            let square=pt_min(262144,pt_mul(radius,pt_mul(scale,scale)));
            let warp=65536+pt_mul(square,k1+pt_mul(square,k2));
            scale=pt_div16(65536,pt_max(8192,warp));i=i+1;
        }
        r=pt_mul(r,scale);
    }
    return pt_mul(r,load64(cam+96));
}
// Keep exact coverage of the first four distinct non-background
// objects over pixel, aperture and shutter samples. The EXR writer
// resolves the two largest ranks. Accumulators hold ID + count.
fn pt_coverage(q,stride,id,sample) {
    let k=0;
    while k<4 {
        let p=q+(8+k)*stride;let v=0;
        if sample {v=load64(p);}
        if id && (!v || (v&4294967295)==id) {
            v=id+(((v>>32)+1)<<32);id=0;
        }
        store64(p,v);
        if !id && sample {return 0;}
        k=k+1;
    }
    return 0;
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;let o=load64(p+64);
    let q=output+8*index;let stride=count*8;
    let depth=0;let normal=0;let id=0;let motion=0;let color=0;
    let j=gpu_launch_word(3);
    if o && load64(p+104) {id=load64(o+16);}
    pt_coverage(q,stride,id,j);
    if gpu_launch_word(7)&128 {
        // Stills have neither a motion pass nor an exported material
        // matte. Use those planes to integrate the camera footprint of
        // the albedo. A single jittered guide would reintroduce aliasing.
        let albedo=0;
        if id {albedo=load64(p+128)&0xffffffffffff;}
        let rg=(albedo&65535)|(((albedo>>16)&65535)<<32);let b=albedo>>32;
        if j {rg=rg+load64(q+4*stride);b=b+load64(q+5*stride);}
        store64(q+4*stride,rg);store64(q+5*stride,b);
        if gpu_launch_word(7)&4 {
            let n=j+1;let half=n/2;
            let mean=film_pack(((rg&4294967295)+half)/n,((rg>>32)+half)/n,(b+half)/n);
            store64(q+2*stride,mean);
            store64(q+5*stride,((load64(q+8*stride)>>32)*4096)/n);
        }
        if j {return 0;}
        let distance=0;let axis=0;
        if id {
            distance=load64(p+72)&4294967295;
            axis=((load64(p+80)>>2)&65535)|(((load64(p+88)>>2)&65535)<<16)|(((load64(p+96)>>2)&65535)<<32);
        }
        store64(q,distance);store64(q+stride,axis);store64(q+3*stride,id);return 0;
    }
    if j {return 0;}
    let mat=0;
    if o && load64(p+104) {
        mat=(load64(p+104)-load64(gpu_launch_word(2)+360))/96;
        depth=load64(p+72)&4294967295;
        normal=((load64(p+80)>>2)&65535)|(((load64(p+88)>>2)&65535)<<16)|(((load64(p+96)>>2)&65535)<<32);
        color=load64(p+128)&0xffffffffffff;id=load64(o+16);
        let cam=gpu_launch_word(2);let prev=cam+128;
        if load64(prev+96)>0 {
            let x=load64(p);let y=load64(p+8);let z=load64(p+16);
            let a=x+load64(o+208)-load64(o+40);
            let b=y+load64(o+216)-load64(o+48);
            let c=z+load64(o+224)-load64(o+56);
            let previous=load64(load64(cam+248));
            if previous {
                let pose=previous+((o-load64(cam+368))>>8)*80;
                if load64(pose) {
                    let u=pt_local(o,p,0);let v=pt_local(o,p,8);let r=pt_local(o,p,16);
                    a=load64(o+208)+pt_axis(pose+8,u,v,r);
                    b=load64(o+216)+pt_axis(pose+16,u,v,r);
                    c=load64(o+224)+pt_axis(pose+24,u,v,r);
                }
            }
            let h=gpu_launch_word(1);
            let dx=(pt_project(cam,x,y,z,24)-pt_project(prev,a,b,c,24))*h;
            let dy=(pt_project(prev,a,b,c,48)-pt_project(cam,x,y,z,48))*h;
            motion=(dx&4294967295)|(dy<<32);
        }
    }
    if !o {
        let cam=gpu_launch_word(2);let prev=cam+128;
        if load64(prev+96)>0 {
            // An infinitely distant sky has parallax only from rotation.
            let x=load64(p+24);let y=load64(p+32);let z=load64(p+40);
            let u=pt_project(cam,load64(cam)+x,load64(cam+8)+y,load64(cam+16)+z,24);
            let v=pt_project(cam,load64(cam)+x,load64(cam+8)+y,load64(cam+16)+z,48);
            let a=pt_project(prev,load64(prev)+x,load64(prev+8)+y,load64(prev+16)+z,24);
            let b=pt_project(prev,load64(prev)+x,load64(prev+8)+y,load64(prev+16)+z,48);
            let h=gpu_launch_word(1);motion=(((u-a)*h)&4294967295)|(((b-v)*h)<<32);
        }
    }
    store64(q,depth);store64(q+stride,normal);store64(q+2*stride,color);store64(q+3*stride,id);store64(q+4*stride,motion);store64(q+5*stride,mat);
    return 0;
}
fn main(){return 78;}
