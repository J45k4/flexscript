import "pyramid.flex";
fn pt_code(curve,c,luma,gain,noise) {
    let k=film_sat(((c*7+luma)*gain)>>15);
    return pt_clamp(load8(curve+k)+noise,0,255);
}
fn pt_code16(curve,c,luma,gain,grain) {
    let k=film_sat(((c*7+luma)*gain)>>15);
    return film_sat(load64(curve+65536+k*8)+grain);
}
fn pt_optics(tex,w,h,x,y,gain) {
    let u=(w+1)>>1;let v=(h+1)>>1;
    let line=pt_up(tex,u,v,x,y);
    let c=film_scale(pt_product(line,0x10000ad00680),gain);
    // Faint complementary pupil reflections about the optical centre.
    let a=(w-x)*3/4+w/8;let b=(h-y)*3/4+h/8;
    let ghost=pt_up(tex,u,v,a,b);
    // Feather the enlarged reflection into a circular pupil. A hard
    // rectangular crop leaves a visible sensor edge near bright emitters.
    let nx=(2*x-w)*1536/w;let ny=(2*y-h)*1536/h;
    let edge=pt_clamp((1048576-nx*nx-ny*ny)>>6,0,4096);let r=0;
    if edge {
        let weight=(edge*edge*(12288-2*edge))>>24;
        r=film_scale(pt_up(tex,u,v,(w-x)*3/2-w/4,(h-y)*3/2-h/4),weight);
    }
    return film_sum(c,film_scale(film_sum(ghost,r),gain>>4));
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let x=index%w;let y=index/w;
    let c=load64(input+index*8);let p=gpu_launch_word(3);
    let halo=pt_up(p,(w+1)>>1,(h+1)>>1,x,y);
    if gpu_launch_word(7) {c=film_sum(c,pt_optics(gpu_launch_word(6),w,h,x,y,gpu_launch_word(7)));}
    let r=(c&65535)+((halo&65535)*3>>3);
    let g=((c>>16)&65535)+(((halo>>16)&65535)*3>>3);
    let b=(c>>32)+((halo>>32)*3>>3);
    let luma=(r*3+g*6+b)/10;
    let nx=(2*x-w)*1024/w;let ny=(2*y-h)*1024/h;
    let gain=(gpu_launch_word(5)&4294967295)*(4096-((nx*nx+ny*ny)>>10))>>12;
    if (gpu_launch_word(5)>>32)==2 {
        // Keep exposure, glare and lens shading before the SDR display
        // curve. Three linear Q12 channels leave four stops above white.
        let red=film_sat(((r*7+luma)*gain)>>15);
        let green=film_sat(((g*7+luma)*gain)>>15);
        let blue=film_sat(((b*7+luma)*gain)>>15);
        store64(output+index*8,red|(green<<16)|(blue<<32));return 0;
    }
    let curve=gpu_launch_word(4);
    let hash=film_hash(index+gpu_launch_word(2)*217);
    if gpu_launch_word(5)>>32 {
        let grain=(hash-2048)>>3;
        let r16=pt_code16(curve,r,luma,gain,grain);
        let g16=pt_code16(curve,g,luma,gain,grain);
        let b16=pt_code16(curve,b,luma,gain,grain);
        store64(output+index*8,r16|(g16<<16)|(b16<<32)|0xffff000000000000);
        return 0;
    }
    let noise=((hash*4)>>12)-2;
    let red=pt_code(curve,r,luma,gain,noise);
    let green=pt_code(curve,g,luma,gain,noise);
    let blue=pt_code(curve,b,luma,gain,noise);
    gpu_store_u32(output+index*4,red|(green<<8)|(blue<<16)|0xff000000);
    return 0;
}
fn main(){return 78;}
