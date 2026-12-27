import "../../../lib/gpu.flex";
import "../compute-math.flex";

// A wave handles 32 rows against 32 columns. Each lane loads one
// column and shares it with its neighbours, then writes a complete
// result word. Also accept the full v1 grid and skip surplus groups.
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let margin=gpu_launch_word(1);
    let col=gpu_block_y()*32;let i=gpu_block_x()*64+gpu_thread_x();let frame=gpu_block_z();
    if col>=n {return 0;}
    let boxes=input+frame*n*48;
    let a=boxes+i*48;let mask=0;let stride=(n+31)>>5;
    let x=0;let y=0;let z=0;let u=0;let v=0;let w=0;
    if i<n {
        x=load64(a);y=load64(a+8);z=load64(a+16);
        u=load64(a+24)+margin;v=load64(a+32)+margin;w=load64(a+40)+margin;
    }
    let j=col+(i&31);let b=boxes+j*48;
    let bu=0;let bv=0;let bw=0;let bx=0;let by=0;let bz=0;
    if j<n {
        bx=load64(b);by=load64(b+8);bz=load64(b+16);
        bu=load64(b+24)+margin;bv=load64(b+32)+margin;bw=load64(b+40)+margin;
    }
    let lane=0;let end=32;if col+32>n {end=n-col;}
    if col+32>(i& -32) {
        while lane<end {
            let near=(col+lane>i)&(gpu_shuffle(bu,lane,4294967295)>x)&(u>gpu_shuffle(bx,lane,4294967295))
                &(gpu_shuffle(bv,lane,4294967295)>y)&(v>gpu_shuffle(by,lane,4294967295))
                &(gpu_shuffle(bw,lane,4294967295)>z)&(w>gpu_shuffle(bz,lane,4294967295));
            mask=mask|(near<<lane);lane=lane+1;
        }
    }
    // Older hosts pass zero in word seven. A new host asks for an
    // acknowledgement in bit 32 of the first word on the first batch.
    if !index && gpu_launch_word(7)==1 {mask=mask|4294967296;}
    if i<n {store64(output+((frame*n+i)*stride+(col>>5))*8,mask);}
    return 0;
}
