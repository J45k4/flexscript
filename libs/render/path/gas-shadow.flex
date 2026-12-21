import "grid.flex";
// Integrate extinction to each sampled emitter. This pass only runs
// for worlds with an active volume. No extra per-pixel allocation.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*64;let c=load64(p+56);if !c {return 0;}
    let w=gpu_launch_word(2);
    let clip=pt_volume_segment(w,p,load64(p+48));if !clip {return 0;}
    let n=load64(w+320);let length=load64(w+312);
    let scale=pt_div16(n*4096,length);
    let dt=pt_max(1,pt_ratio(length*2,n));
    let d=(clip&4294967295)+dt/2;let far=clip>>32;let trans=4096;
    // Transform once. Keep subcell residuals while marching rather
    // than rounding each step, especially along near-axial rays.
    let ax=pt_vol_axis(w,p,0,d,scale)<<16;
    let ay=pt_vol_axis(w,p,8,d,scale)<<16;
    let az=pt_vol_axis(w,p,16,d,scale)<<16;
    let dx=pt_mul(pt_grid_direction(w,p,0)*dt,scale);
    let dy=pt_mul(pt_grid_direction(w,p,8)*dt,scale);
    let dz=pt_mul(pt_grid_direction(w,p,16)*dt,scale);
    while d<far && trans>32 {
        let x=ax>>16;let y=ay>>16;let z=az>>16;
        ax=ax+dx;ay=ay+dy;az=az+dz;
        let f=pt_gas(w,x,y,z);
        if f {trans=trans*(4096-pt_gas_opacity(f,load64(w+472),n,8192))>>12;}
        d=d+dt;
    }
    store64(p+56,film_scale(c,trans));return 0;
}
fn main(){return 78;}
