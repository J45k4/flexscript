// P16x16 estimation. Four waves search a dense centre and
// two progressively coarser grids. Refine each winner independently,
// then search the full-pixel winner at half- and quarter-pixel precision.
import "../../../lib/gpu.flex";
import "encode_subpel.flex";

fn vgm_abs(v) {if v<0 {return -v;}return v;}
fn vgm_min(a,b) {if a<b {return a;}return b;}
fn vgm_best(v) {
    let k=gpu_lane();
    v=vgm_min(v,gpu_shuffle(v,k^16,4294967295));
    v=vgm_min(v,gpu_shuffle(v,k^8,4294967295));
    v=vgm_min(v,gpu_shuffle(v,k^4,4294967295));
    v=vgm_min(v,gpu_shuffle(v,k^2,4294967295));
    return vgm_min(v,gpu_shuffle(v,k^1,4294967295));
}
fn vgm_rate(dx,dy,lambda) {
    let d=vgm_abs(dx)+vgm_abs(dy);
    return lambda*(6*(d!=0)+((d+1)>>1));
}
fn vgm_score(sad,dx,dy,lambda) {
    return ((sad+vgm_rate(dx,dy,lambda))<<16)|((dy+64)<<8)|(dx+64);
}
fn vgm_strips(p,i,j) {return (load64(p+i)&4294967295)|(load64(p+j)<<32);}
fn vgm_sample(src,ref,s,x,y,dx,dy,lambda,step) {
    if x+dx<0 || y+dy<0 || x+dx+16>s || y+dy+16>gpu_grid_dim_y()*16 {return 2147483647<<16;}
    let p=ref+dy*s+dx;
    // Cover every quadrant and several vertical phases. Reuse the
    // coarse strips when doubling the local refinement's sample count.
    let sad=vgq_sad(vgm_strips(src,s,6*s+8),vgm_strips(p,s,6*s+8))+
            vgq_sad(vgm_strips(src,8*s+4,15*s+12),vgm_strips(p,8*s+4,15*s+12));
    if step==2 {
        sad=sad+vgq_sad(vgm_strips(src,2*s+8,5*s),vgm_strips(p,2*s+8,5*s))+
                vgq_sad(vgm_strips(src,11*s+12,12*s+4),vgm_strips(p,11*s+12,12*s+4));
    }
    return vgm_score(sad*(step<<2),dx,dy,lambda);
}
fn vgm_full(src,ref,s,v,lambda) {
    let dx=(v&255)-64;let dy=((v>>8)&255)-64;
    let i=(gpu_lane()>>1)*s+((gpu_lane()&1)<<3);
    let sad=vgq_sad(gpu_load_u64(src+i),load64(ref+i+dx+dy*s));
    return vgm_score(vgq_sum(sad),dx,dy,lambda);
}
fn vgm_quarter(src,ref,s,x,y,dx,dy,lambda) {
    let h=gpu_grid_dim_y()*16;
    // Keep the entire prediction in bounds. Filter taps themselves
    // use edge extension when building the three half-sample planes.
    if 4*x+dx<0 || 4*y+dy<0 || 4*x+dx>4*(s-16) || 4*y+dy>4*(h-16) {return 1<<50;}
    let area=s*h;let fx=dx&3;let fy=dy&3;
    let i=(gpu_lane()>>1)*s+((gpu_lane()&1)<<3);
    let off=(dy>>2)*s+(dx>>2)+i;
    let half=gpu_launch_word(2)+y*s+x+off;ref=ref+off;
    let a=load64(vgq_first(ref,half,area,s,fx,fy));
    let b=vgq_second(ref,half,area,s,fx,fy);
    if b {a=vgq_average(a,load64(b));}
    let sad=vgq_sum(vgq_sad(gpu_load_u64(src+i),a));
    let rate=lambda*(6+((vgm_abs(dx)+vgm_abs(dy)+4)>>3));
    return ((sad+rate)<<20)|((dy+256)<<10)|(dx+256);
}
fn vgm_reduce(p,v) {
    if !gpu_lane() {gpu_shared_store64(p+8*(gpu_thread_x()>>5),v);}
    gpu_shared_barrier();
    return vgm_min(vgm_min(gpu_shared_load64(p),gpu_shared_load64(p+8)),
                   vgm_min(gpu_shared_load64(p+16),gpu_shared_load64(p+24)));
}
fn kernel(index,input,output,count) {
    let cols=gpu_grid_dim_x();let s=cols*16;
    let x=gpu_block_x()*16;let y=gpu_block_y()*16;
    let k=gpu_thread_x();let lane=gpu_lane();let wave=k>>5;
    let src=input+y*s+x;let ref=gpu_launch_word(0)+y*s+x;
    let lambda=gpu_launch_word(1);
    let zero=vgm_full(src,ref,s,0x4040,lambda);
    let winner=zero;
    // The full-block error and the threshold are uniform in all waves.
    if (zero>>16)>lambda*6 {
        let dx=(k&7)-4;let dy=((k>>3)&7)-4;
        if wave>=2 {
            dx=dx<<wave;dy=((k>>3)&3)-2;
            if wave==2 {dy=dy*5;}else {dy=dy*9;}
        }
        let v=vgm_best(vgm_sample(src,ref,s,x,y,dx,dy,lambda,4));
        dx=(v&255)-64;dy=((v>>8)&255)-64;
        // A 5x5 neighbourhood plus six extra probes and zero.
        let row=(lane*13)>>6;
        dx=dx+lane-5*row-2;dy=dy+row-2;
        if lane==31 {dx=0;dy=0;}
        v=vgm_best(vgm_sample(src,ref,s,x,y,dx,dy,lambda,2));
        winner=vgm_min(zero,vgm_full(src,ref,s,v,lambda));
    }
    let best=vgm_reduce(0,winner);
    let qx=4*((best&255)-64);let qy=4*(((best>>8)&255)-64);
    let score=((best>>16)<<20)|((qy+256)<<10)|(qx+256);
    if (best>>16)>lambda*8 {
        let step=2;
        while step {
            // Each wave tests the two signs of one axis or diagonal.
            let dx=step*(wave!=1);let dy=step*(wave!=0);
            if wave==3 {dy= -dy;}
            let a=vgm_quarter(src,ref,s,x,y,qx+dx,qy+dy,lambda);
            let b=vgm_quarter(src,ref,s,x,y,qx-dx,qy-dy,lambda);
            score=vgm_min(score,vgm_reduce(32*(3-step),vgm_min(a,b)));
            qx=(score&1023)-256;qy=((score>>10)&1023)-256;
            step=step>>1;
        }
    }
    if !k {
        // The reference id and ready bit match the Baseline motion field.
        let mv=321|((qx&65535)<<16)|((qy&65535)<<32);
        store64(output+832*(gpu_block_y()*cols+gpu_block_x())+816,mv);
    }
    return 0;
}
fn main() {return 78;}
