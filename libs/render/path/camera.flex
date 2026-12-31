import "math.flex";
// A one-pixel tent on either side of the centre suppresses subpixel
// aliasing without blurring the finished image or crossing tile seams.
fn pt_tent(u) {
    if u<32768 {return pt_sqrt((u*2+1)<<16)-32768;}
    return 98304-pt_sqrt((131071-u*2)<<16);
}
// Launch words: width, height, scene, sample, bounce, state, AOVs, options.
// 160 bytes per path: ray, throughput, radiance, hit, normal, material,
// base colour, tangent data and previous event PDF. 0 throughput ends a ray.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let cam=gpu_launch_word(2);let j=gpu_launch_word(3);
    let p=output+160*index;
    let pixel=pt_pixel(index);
    if gpu_launch_word(7)&128 {
        let crop=load64(cam+248)+112;w=load64(crop);h=load64(crop+8);
    }
    let seed=pt_hash(pixel);
    let sx=(pt_rand(seed)+j*49471)&65535;
    let sy=(pt_rand(seed+1)+j*37344)&65535;
    if gpu_launch_word(7)&128 {sx=pt_tent(sx);sy=pt_tent(sy);}
    if gpu_launch_word(7)&1 {sx=32768;sy=32768;}
    let focal=load64(cam+96)*h;
    let u=pt_div16((pixel%w)*65536+sx-w*32768,focal);
    let v=pt_div16(h*32768-(pixel/w)*65536-sy,focal);
    let lens=load64(cam+248);
    let r2=pt_min(262144,pt_mul(u,u)+pt_mul(v,v));
    let warp=65536+pt_mul(r2,load64(lens+8)+pt_mul(r2,load64(lens+16)));
    u=pt_mul(u,warp);v=pt_mul(v,warp);
    let dx=pt_eye(cam,u,v,0);let dy=pt_eye(cam,u,v,8);let dz=pt_eye(cam,u,v,16);
    let x=load64(cam);let y=load64(cam+8);let z=load64(cam+16);
    let aperture=load64(cam+112);
    if aperture>0 {
        let ax=0;let ay=0;
        if gpu_launch_word(7)&128 {
            // A separately scrambled 2D net covers the full pupil even
            // for a short exposure. Use uniform area on the disk.
            let table=load64(cam+400);
            let pair=load64(table+65536+j*8)^pt_hash(seed+633967);
            let radius=pt_mul(aperture,pt_sqrt((pair&65535)<<16));
            let pos=table+((pair>>20)*16);
            ax=pt_mul(radius,load64(pos));ay=pt_mul(radius,load64(pos+8));
        }else {
            let a=pt_rand(seed+j*173+2)-32768;let b=pt_rand(seed+j*179+3)-32768;
            let r=0;
            while a*a+b*b>1073741824 && r<8 {
                a=pt_rand(a+seed+r)-32768;b=pt_rand(b+seed+r)-32768;r=r+1;
            }
            ax=a*aperture>>15;ay=b*aperture>>15;
        }
        let tx=(ax*load64(cam+24)+ay*load64(cam+48))>>16;
        let ty=(ax*load64(cam+32)+ay*load64(cam+56))>>16;
        let tz=(ax*load64(cam+40)+ay*load64(cam+64))>>16;
        let focus=load64(cam+104);
        x=x+tx;y=y+ty;z=z+tz;
        dx=dx-pt_div16(tx,focus);dy=dy-pt_div16(ty,focus);dz=dz-pt_div16(tz,focus);
    }
    pt_store(p,x,y,z);pt_normalize(p+24,dx,dy,dz);
    if gpu_launch_word(7)&128 {
        let forward=pt_max(1,pt_dot(cam+72,load64(p+24),load64(p+32),load64(p+40)));
        let near=pt_div16(load64(lens+144),forward);
        pt_store(p,x+pt_mul(load64(p+24),near),y+pt_mul(load64(p+32),near),z+pt_mul(load64(p+40),near));
    }
    store64(p+48,0x100010001000);store64(p+56,0);
    let band=0;
    // The step for each cycle is coprime to its length. Select a
    // wavelength independently of the subpixel jitter. In particular,
    // a step of 7/16 nearly complements the vertical step 37344/65536
    // and produces visible false colour along horizontal silhouettes.
    if load64(lens+32) {
        let start=pt_rand(seed+701);let cycle=gpu_launch_word(7)&96;
        if cycle {
            let ids=load64(cam+400)+65536+1920+8*(cycle-32);
            let slot=start+j*25;
            if cycle==32 {slot=start+j*11+2*(j>>5);}
            band=load64(ids+8*(slot&(cycle-1)));
        }else {band=1+((start+j*3+8*(j>>4))&15);}
    }
    store64(p+104,0);store64(p+144,0);store64(p+152,band);return 0;
}
fn main(){return 78;}
