import "display.flex";

// A Q12 bilinear sample of the opaque lighting plane. Discard foreground
// taps to avoid dragging a silhouette in front of the glass into the ray.
fn rz_through_tap(layer,i,n,front,original) {
    let hit=load64(layer+i*8);
    if hit && pt_int(gpu_f32_rcp_approx(hit>>32))<front {i=original;}
    return load64(layer+(n+i)*8);
}
fn rz_through(w,layer,dx,dy,dz) {
    let forward=pt_dot(w+72,dx,dy,dz);
    if !layer || forward<=4096 {return rz_environment(w,dx,dy,dz);}
    let width=gpu_launch_word(0);let height=gpu_launch_word(1);let n=width*height;
    let x=gpu_block_x()*8+(gpu_thread_x()&7);let y=gpu_block_y()*8+(gpu_thread_x()>>3);
    let at=y*width+x;let guide=load64(layer+(2*n+at)*8);
    let front=rz_x(guide);let thickness=rz_y(guide);
    if thickness<=0 {return rz_environment(w,dx,dy,dz);}
    // Project the internal Snell ray onto the measured exit plane.
    // The local parallel-slab approximation restores the original ray
    // direction beyond that plane. Use the actual front sample for a
    // distorted lens, making IOR 1 an identity even at the frame edges.
    let u=pt_div16(pt_dot(w+24,dx,dy,dz),forward);
    let v=pt_div16(pt_dot(w+48,dx,dy,dz),forward);
    let uv=rz_film_pair(w,2*x+1-width,height-2*y-1);
    let t=pt_div16(thickness,front+thickness);
    let scale=pt_mul(t,load64(w+96))*height;
    let sx=(x<<12)+(((u-rz_x(uv))*scale)>>20);
    let sy=(y<<12)-(((v-rz_y(uv))*scale)>>20);
    if sx<0 || sy<0 || sx>((width-1)<<12) || sy>((height-1)<<12) {return rz_environment(w,dx,dy,dz);}
    let left=sx>>12;let row=(sy>>12)*width;
    let right=pt_min(left+1,width-1);let below=pt_min(row+width,n-width);
    let a=rz_through_tap(layer,row+left,n,front,at);
    let b=rz_through_tap(layer,row+right,n,front,at);
    let c=rz_through_tap(layer,below+left,n,front,at);
    let d=rz_through_tap(layer,below+right,n,front,at);
    return rz_mix(rz_mix(a,b,sx&4095),rz_mix(c,d,sx&4095),sy&4095);
}
