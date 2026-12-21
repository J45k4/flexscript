import "surface.flex";
import "lighting.flex";

// Shade once per visible sample. Reconstruct the world position from
// reciprocal depth and the shared camera's pixel-centre ray.
fn rz_shade(w,q,depth,x,y,layer) {
    let uv=rz_film_pair(w,2*x+1-gpu_launch_word(0),gpu_launch_word(1)-2*y-1);let u=rz_x(uv);let v=rz_y(uv);
    let dx=pt_eye(w,u,v,0);let dy=pt_eye(w,u,v,8);let dz=pt_eye(w,u,v,16);
    let d=pt_int(depth);
    let a=load64(w)+pt_mul(dx,d);let b=load64(w+8)+pt_mul(dy,d);let c=load64(w+16)+pt_mul(dz,d);
    let o=load64(q+72);let k=load64(q+88)-load64(o+160);let id=0;
    if load64(o)==3 {id=rz_mesh(o,q,k,x,y,depth);}
    else {id=rz_solid(o,k,a,b,c);}
    if id<=0 || id>load64(w+536) {return 0x100000001000;}
    let m=load64(w+360)+id*96;
    let paint=0;let lane=gpu_thread_x()*8;
    if load64(m+72)<0 {
        let attr=0;let bary=0;
        if load64(o)==3 && load64(o+184)==64 {
            attr=load64(o+232)+k*128;bary=gpu_shared_load64(lane+2560);
        }
        paint=mt_material(m,o,attr,bary);
        if load64(m+80)&4 {return paint;}
    }else {
        paint=rz_paint(m,o);
        gpu_shared_store64(lane+2560,load64(m+8)|(load64(m+16)<<13)|(4096<<26));
    }
    let s=pt_norm(dx,dy,dz);
    return rz_lighting(w,m,paint,a,b,c,-pt_unit(dx,s),-pt_unit(dy,s),-pt_unit(dz,s),layer);
}
fn kernel(index,input,output,count) {
    let width=gpu_launch_word(0);let height=gpu_launch_word(1);
    let x=gpu_block_x()*8+(gpu_thread_x()&7);let y=gpu_block_y()*8+(gpu_thread_x()>>3);
    if x>=width || y>=height {return 0;}
    let i=y*width+x;let hit=load64(input+i*8);let ids=gpu_launch_word(6);
    let layer=load64(gpu_launch_word(2)+680);
    if layer==input {ids=0;layer=0;}
    if !hit {
        if ids {store64(ids+i*8,0);}
        if layer {return rz_output(output,i,load64(layer+(width*height+i)*8));}
        return 0;
    }
    let q=gpu_launch_word(4)+((hit&4294967295)-1)*96;
    if ids {store64(ids+i*8,load64(load64(q+72)+16));}
    if layer && hit==load64(layer+i*8) {return rz_output(output,i,load64(layer+(width*height+i)*8));}
    let depth=gpu_f32_rcp_approx(hit>>32);
    let color=rz_shade(gpu_launch_word(2),q,depth,x,y,layer);
    return rz_output(output,i,color);
}
fn main(){return 78;}
