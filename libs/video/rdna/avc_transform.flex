// One workgroup per sparse command, one lane per transform line. Two
// waves cover luma (one for 8x8) and the last covers Cb and Cr. Motion
// prediction has completed. Intra neighbours are replayed by the host.
import "../../../lib/gpu.flex";
import "../avc_transform_math.flex";

// A zero stride denotes a horizontal result in the 384-word shared tile.
// The vertical pass rounds, adds and clips directly into the predicted YUV.
fn avc_tx_put4(p,step,i,a,b,c,d) {
    if !step {
        p=p+8*i;
        gpu_shared_store64(p,a);gpu_shared_store64(p+8,b);
        gpu_shared_store64(p+16,c);gpu_shared_store64(p+24,d);
    }else {
        p=p+i*step;
        avc_tx_add(p,a);avc_tx_add(p+step,b);
        avc_tx_add(p+2*step,c);avc_tx_add(p+3*step,d);
    }
    return 0;
}

// The 2x2 chroma DC Hadamard precedes inverse scaling, with no bias.
fn avt_dc(p,block,scale) {
    let a=gpu_load_u64(p);let b=gpu_load_u64(p+8);
    let c=gpu_load_u64(p+16);let d=gpu_load_u64(p+24);
    if block&1 {b= -b;d= -d;}
    if block&2 {c= -c;d= -d;}
    return ((a+b+c+d)*scale)>>5;
}
fn avt_row4(dst,p,s,dc,block) {
    let a=gpu_load_u64(p);let b=gpu_load_u64(p+8);
    let c=gpu_load_u64(p+16);let d=gpu_load_u64(p+24);
    let w=gpu_load_u64(s);let x=gpu_load_u64(s+8);
    let y=gpu_load_u64(s+16);let z=gpu_load_u64(s+24);
    if dc {a=avt_dc(dc,block,w);}else {a=avc_tx_q4(a,w);}
    return avc_tx4(dst,0,a,avc_tx_q4(b,x),avc_tx_q4(c,y),avc_tx_q4(d,z),0);
}
fn avt_row8(dst,p,s) {
    let a=gpu_load_u64(p);let b=gpu_load_u64(p+8);
    let c=gpu_load_u64(p+16);let d=gpu_load_u64(p+24);
    let e=gpu_load_u64(p+32);let f=gpu_load_u64(p+40);
    let g=gpu_load_u64(p+48);let h=gpu_load_u64(p+56);
    return avc_tx8(dst,0,avc_tx_q8(a,gpu_load_u64(s)),avc_tx_q8(b,gpu_load_u64(s+8)),
        avc_tx_q8(c,gpu_load_u64(s+16)),avc_tx_q8(d,gpu_load_u64(s+24)),
        avc_tx_q8(e,gpu_load_u64(s+32)),avc_tx_q8(f,gpu_load_u64(s+40)),
        avc_tx_q8(g,gpu_load_u64(s+48)),avc_tx_q8(h,gpu_load_u64(s+56)));
}
fn avt_col4(dst,stride,p) {
    return avc_tx4(dst,stride,gpu_shared_load64(p),gpu_shared_load64(p+32),
        gpu_shared_load64(p+64),gpu_shared_load64(p+96),0);
}
fn avt_col8(dst,stride,p) {
    return avc_tx8(dst,stride,gpu_shared_load64(p),gpu_shared_load64(p+64),
        gpu_shared_load64(p+128),gpu_shared_load64(p+192),gpu_shared_load64(p+256),
        gpu_shared_load64(p+320),gpu_shared_load64(p+384),gpu_shared_load64(p+448));
}

fn kernel(index,input,output,count) {
    let cmd=input+3464*gpu_block_x();let mb=gpu_load_u64(cmd)&65535;
    let m=gpu_launch_word(4)+32*(mb-gpu_launch_word(2));
    if load8(m+2) {return 0;}
    let tile=cmd+8;let scales=gpu_launch_word(5);
    let k=gpu_thread_x();let block=k>>2;let line=k&3;
    let cbp=load8(m+28);let chroma=k>=64;let wide=!chroma && load8(m+3);
    let active=0;
    if wide {
        block=k>>3;line=k&7;active=k<32 && (cbp&(1<<block));
        if active {
            let s=scales+896*load8(m)+384+64*line;
            avt_row8(64*k,tile+64*k,s);
        }
    }else {
        let dc=0;let qp=load8(m);let plane=0;
        if chroma {
            active=cbp&48;plane=1+(k>=80);qp=load8(m+1);
            if plane==2 {qp=load8(m+31)>>2;}
            if !line {dc=tile+128*(24+plane);}
        }else {active=load8(m+4+block);}
        if active {
            let s=scales+896*qp+128*plane+32*line;
            avt_row4(32*k,tile+32*k,s,dc,block);
        }
    }
    gpu_shared_barrier();
    if !active {return 0;}
    // ceil(2^32 / cols) gives an exact quotient for the 16-bit MB index.
    let stride=gpu_launch_word(0);let row=(mb*gpu_launch_word(6))>>32;
    let col=mb-row*(stride>>4);
    if chroma {
        let size=stride*gpu_launch_word(1);
        output=output+size+(k>=80)*(size>>2);stride=stride>>1;
    }
    let p=output+((row*stride+col)<<(4-chroma))+line;
    if wide {
        return avt_col8(p+8*((block&1)+(block>>1)*stride),stride,512*block+8*line);
    }
    let x=block&1;let y=(block>>1)&1;
    if !chroma {x=x|((block>>1)&2);y=y|((block>>2)&2);}
    return avt_col4(p+4*(x+y*stride),stride,128*block+8*line);
}
fn main() {return 78;}
