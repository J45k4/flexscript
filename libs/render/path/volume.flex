import "density.flex";
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;let w=gpu_launch_word(2);
    if !load64(p+48) {return 0;}
    let far=536870912;
    if load64(p+64) {far=load64(p+72)&4294967295;}
    let clip=pt_volume_segment(w,p,far);
    if !clip {return 0;}
    let near=clip&4294967295;far=clip>>32;
    let length=load64(w+312);
    let n=load64(w+320);let scale=pt_div16(n*4096,length);
    let dt=pt_max(1,pt_ratio(length*3,n*4));
    let d=near+((pt_rand(index+gpu_launch_word(3)*1889)*dt)>>16);
    let trans=4096;let c=0;let brightness=pt_ratio(load64(w+480)*48,n);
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
        if f {
            f=pt_detail(w,f,x,y,z,n);
            let opacity=pt_gas_opacity(f,load64(w+472),n,3072);
            let col=pt_transfer(f,opacity,brightness);
            c=film_sum(c,film_scale(col,trans));
            trans=trans*(4096-opacity)>>12;
        }
        d=d+dt;
    }
    store64(p+56,film_sum(load64(p+56),pt_product(load64(p+48),pt_spectrum(p,c))));
    store64(p+48,film_scale(load64(p+48),trans));return 0;
}
fn main(){return 78;}
