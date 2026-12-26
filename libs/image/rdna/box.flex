import "common.flex";

// Each unrounded horizontal sum fits in 15 bits (127 * 255). Store all
// three channels in one 64-bit lane and round once after the second pass.
fn kernel(index,input,output,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=gpu_block_x()*64+gpu_thread_x();let y=gpu_block_y();
    if x>=w {return 0;}
    let pos=y*w+x;let radius=gpu_launch_word(2);
    let adaptive=gpu_launch_word(3);let rows=gpu_launch_word(4);
    let j=-radius;let r=0;let g=0;let b=0;
    if !rows {
        while j<=radius {
            let v=gpu_load_u32(input+4*(y*w+imk_clamp(x+j,w)));
            if adaptive {r=r+imk_luma(v);}
            else {r=r+(v&255);g=g+((v>>8)&255);b=b+((v>>16)&255);}
            j=j+1;
        }
        store64(output+8*pos,r|(g<<16)|(b<<32));return 0;
    }
    while j<=radius {
        let v=gpu_load_u64(rows+8*(imk_clamp(y+j,h)*w+x));
        r=r+(v&65535);g=g+((v>>16)&65535);b=b+(v>>32);j=j+1;
    }
    let area=(2*radius+1)*(2*radius+1);let center=gpu_load_u32(input+4*pos);
    if adaptive {
        let white=(imk_luma(center)+gpu_launch_word(5))*area>=r;
        r=255*white;g=r;b=r;
    }else {
        r=(r+area/2)/area;g=(g+area/2)/area;b=(b+area/2)/area;
    }
    gpu_store_u32(output+4*pos,imk_pack(center,r,g,b));return 0;
}
fn main() {return 78;}
