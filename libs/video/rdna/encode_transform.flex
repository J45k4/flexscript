// Three waves per MB, four lanes per 4x4 block. Forward and inverse
// transforms use the same integer factors as avc_forward / avc_residual.
// LDS holds a 384-word tile, 24 separate DC values, 24 counts and 24
// predictors. Coefficients in VRAM use four signed 16-bit levels per word.
import "../../../lib/gpu.flex";
import "encode_subpel.flex";

fn vgt_pack(a,b,c,d) {
    return (a&65535)|((b&65535)<<16)|((c&65535)<<32)|(d<<48);
}
fn vgt_put(p,s,a,b,c,d) {
    gpu_shared_store64(p,a);gpu_shared_store64(p+s,b);
    gpu_shared_store64(p+2*s,c);gpu_shared_store64(p+3*s,d);
    return 0;
}
fn vgt_forward(p,a,b,c,d) {
    let x=a+d;let y=b+c;let u=a-d;let v=b-c;
    return vgt_put(p,8,x+y,2*u+v,x-y,u-2*v);
}
fn vgt_quant(v,f,bias,shift) {
    if v<0 {return -(((-v)*f+bias)>>shift);}
    return (v*f+bias)>>shift;
}
fn vgt_vertical(k,c,q,key,separate,id) {
    let i=k&3;let p=128*(k>>2)+8*i;
    let a=gpu_shared_load64(p);let b=gpu_shared_load64(p+32);
    let d=gpu_shared_load64(p+64);let e=gpu_shared_load64(p+96);
    let x=a+e;let y=b+d;let u=a-e;let v=b-d;
    let shift=gpu_load_u64(q+24);let bias=gpu_load_u64(q+32+8*key);
    let scale=q+8*(i&1);
    let f0=gpu_load_u64(scale);let f1=gpu_load_u64(scale+8);
    let z0=vgt_quant(x+y,f0,bias,shift);
    if !i && separate {gpu_shared_store64(3072+8*id,x+y);z0=0;}
    let z1=vgt_quant(2*u+v,f1,bias,shift);
    let z2=vgt_quant(x-y,f0,bias,shift);
    let z3=vgt_quant(u-2*v,f1,bias,shift);
    store64(c+8*k,vgt_pack(z0,z1,z2,z3));
    let g0=gpu_load_u64(scale+56);let g1=gpu_load_u64(scale+64);
    vgt_put(p,32,z0*g0,z1*g1,z2*g0,z3*g1);
    let n=(z0!=0)+(z1!=0)+(z2!=0)+(z3!=0);
    n=n+gpu_shuffle(n,gpu_lane()^1,4294967295);
    n=n+gpu_shuffle(n,gpu_lane()^2,4294967295);
    if !i {gpu_shared_store64(3264+8*(k>>2),n);}
    return 0;
}
// Unnormalised 2x2 Hadamard, quantization and inverse chroma DC.
fn vgt_chroma(p,dst,q) {
    let a=gpu_shared_load64(p);let b=gpu_shared_load64(p+8);
    let c=gpu_shared_load64(p+16);let d=gpu_shared_load64(p+24);
    let shift=gpu_load_u64(q+24)+1;let bias=7<<(shift-4);let f=gpu_load_u64(q);
    let x=vgt_quant(a+b+c+d,f,bias,shift);let y=vgt_quant(a-b+c-d,f,bias,shift);
    let u=vgt_quant(a+b-c-d,f,bias,shift);let v=vgt_quant(a-b-c+d,f,bias,shift);
    store64(dst,vgt_pack(x,y,u,v));
    let g=gpu_load_u64(q+56);
    vgt_put(p,8,((x+y+u+v)*g)>>1,((x-y+u-v)*g)>>1,
                ((x+y-u-v)*g)>>1,((x-y-u+v)*g)>>1);
    gpu_shared_store64(3264+8*24+8*16+8*(p==3232),x|y|u|v);
    return 0;
}
fn vgt_hadamard_row(p,g) {
    let a=gpu_shared_load64(p);let b=gpu_shared_load64(p+8);
    let c=gpu_shared_load64(p+16);let d=gpu_shared_load64(p+24);
    let x=a+b+c+d;let y=a+b-c-d;let u=a-b-c+d;let v=a-b+c-d;
    if g {
        x=(x*g+2)>>2;y=(y*g+2)>>2;u=(u*g+2)>>2;v=(v*g+2)>>2;
    }
    return vgt_put(p,8,x,y,u,v);
}
fn vgt_hadamard_col(p,dst,q) {
    let a=gpu_shared_load64(p);let b=gpu_shared_load64(p+32);
    let c=gpu_shared_load64(p+64);let d=gpu_shared_load64(p+96);
    let shift=gpu_load_u64(q+24)+2;let bias=7<<(shift-4);let f=gpu_load_u64(q);
    let x=vgt_quant(a+b+c+d,f,bias,shift);let y=vgt_quant(a+b-c-d,f,bias,shift);
    let u=vgt_quant(a-b-c+d,f,bias,shift);let v=vgt_quant(a-b+c-d,f,bias,shift);
    store64(dst,vgt_pack(x,y,u,v));
    return vgt_put(p,32,x+y+u+v,x+y-u-v,x-y-u+v,x-y+u-v);
}
fn vgt_inverse(p,separate,id) {
    let a=gpu_shared_load64(p);let b=gpu_shared_load64(p+8);
    let c=gpu_shared_load64(p+16);let d=gpu_shared_load64(p+24);
    if separate {a=gpu_shared_load64(3072+8*id);}
    let x=a+c;let y=a-c;let z=(b>>1)-d;let w=b+(d>>1);
    return vgt_put(p,8,x+w,y+z,y-z,x-w);
}
fn vgt_sample(dst,pred,v) {
    let t=pred+((v+32)>>6);
    if t<0 {t=0;}else if t>255 {t=255;}
    store8(dst,t);return 0;
}
fn vgt_add(p,dst,s,pred) {
    let a=gpu_shared_load64(p);let b=gpu_shared_load64(p+32);
    let c=gpu_shared_load64(p+64);let d=gpu_shared_load64(p+96);
    let x=a+c;let y=a-c;let z=(b>>1)-d;let w=b+(d>>1);
    vgt_sample(dst,pred&255,x+w);vgt_sample(dst+s,(pred>>8)&255,y+z);
    vgt_sample(dst+2*s,(pred>>16)&255,y-z);vgt_sample(dst+3*s,(pred>>24)&255,x-w);
    return 0;
}

// One wave gathers the 16 Y, 8 Cb and 8 Cr top/left pairs. All edges
// come from the preceding reconstructed but unfiltered diagonal. Reduce
// four-sample sums for the chroma quadrants, sixteen-sample sums for Y.
fn vgt_preds(input,output,cols,rows,col,row) {
    let k=gpu_lane();let s=cols*16;let base=16*(row*s+col);
    let dst=output+base;let stride=s;let line=k;
    if k>=16 {
        line=k&7;stride=s>>1;
        dst=output+cols*rows*(256+64*(k>=24))+8*(row*stride+col);
    }
    let edges=0;
    if row {edges=load8(dst-stride+line);}
    if col {edges=edges|(load8(dst-1+line*stride)<<16);}
    edges=edges+gpu_shuffle(edges,k^1,4294967295);
    edges=edges+gpu_shuffle(edges,k^2,4294967295);
    let x=k&1;let y=(k>>1)&1;let plane=16+8*(k>=20);
    let upper=gpu_shuffle(edges,plane+4*x,4294967295)&65535;
    let side=gpu_shuffle(edges,plane+4*y,4294967295)>>16;
    if k>=16 && k<24 {
        let left=col && (x==y || !x || !row);let top=row && (x==y || !y || !col);
        let v=128;
        if left || top {
            let m=2+(left && top);
            v=(left*side+top*upper+(1<<(m-1)))>>m;
        }
        gpu_shared_store64(3456+8*k,v);
    }
    edges=edges+gpu_shuffle(edges,k^4,4294967295);
    edges=edges+gpu_shuffle(edges,k^8,4294967295);
    edges=gpu_shuffle(edges,0,4294967295);
    let dc=128;
    if row || col {
        let shift=4+(row && col);
        dc=((edges&65535)+(edges>>16)+(1<<(shift-1)))>>shift;
    }
    // Eight pixels per lane. Pack the three full-block SADs in separate
    // 16-bit lanes (the maximum per candidate is 256 * 255).
    let off=(k>>1)*s+(k&1)*8;
    let src=gpu_load_u64(input+base+off);
    let cost=vgq_sad(src,dc*0x0101010101010101);
    if row {cost=cost|(vgq_sad(src,gpu_load_u64(output+base-s+(k&1)*8))<<16);}
    if col {
        let left=load8(output+base+(k>>1)*s-1);
        cost=cost|(vgq_sad(src,left*0x0101010101010101)<<32);
    }
    cost=vgq_sum(cost);
    if !k {
        // A constant offset costs just a DC level. Require a clear
        // reduction before copying an edge's texture into the predictor.
        let mode=2;let best=(cost&65535)>>1;
        let vertical=(cost>>16)&65535;
        if row && vertical<best {mode=0;best=vertical;}
        if col && (cost>>32)<best {mode=1;}
        gpu_shared_store64(3456,dc|(mode<<8));
    }
    return 0;
}
fn vgt_predict(p,s,fx,fy) {
    let a=(8-fx)*load8(p)+fx*load8(p+(fx!=0));
    if !fy {return (a+4)>>3;}
    let b=(8-fx)*load8(p+s)+fx*load8(p+s+(fx!=0));
    return ((8-fy)*a+fy*b+32)>>6;
}
fn vgt_motion(off,mv,s,chroma) {
    let dx=(mv<<32)>>48;let dy=(mv<<16)>>48;
    let fx=dx&7;let fy=dy&7;
    off=off+(dx>>(2+chroma))+(dy>>(2+chroma))*s;
    let p=gpu_launch_word(2)+off;
    if !chroma {
        let half=gpu_launch_word(7)+off;let area=s*gpu_launch_word(1)*16;
        let a=load64(vgq_first(p,half,area,s,fx&3,fy&3));
        let b=vgq_second(p,half,area,s,fx&3,fy&3);
        if b {a=vgq_average(a,load64(b));}
        return a&4294967295;
    }
    return vgt_predict(p,s,fx,fy)|(vgt_predict(p+1,s,fx,fy)<<8)|
           (vgt_predict(p+2,s,fx,fy)<<16)|(vgt_predict(p+3,s,fx,fy)<<24);
}
fn vgt_meta(k,m,qp,qpc,key) {
    let nz=0;
    if k<24 {nz=gpu_shared_load64(3264+8*k);store8(m+4+k,nz);}
    else if k<26 {nz=gpu_shared_load64(3584+8*(k-24));}
    let mask=gpu_ballot(nz,4294967295);
    if !k {
        let cbp=((mask&15)!=0)+2*((mask&240)!=0)+4*((mask&3840)!=0)+8*((mask&61440)!=0);
        if cbp && key {cbp=15;}
        if mask&0xff0000 {cbp=cbp+32;}
        else if mask&0x3000000 {cbp=cbp+16;}
        gpu_store_u32(m,qp|(qpc<<8)|(key<<16));
        let mode=0;if key {mode=gpu_shared_load64(3456)>>8;}
        gpu_store_u32(m+28,cbp|(mode<<8)|(key<<18)|(qpc<<26));
    }
    return 0;
}
fn kernel(index,input,output,count) {
    let cols=gpu_launch_word(0);let rows=gpu_launch_word(1);
    let diag=gpu_launch_word(6);let key=diag>=0;let k=gpu_thread_x();
    let row=gpu_block_y();let col=gpu_block_x();
    if key {
        row=gpu_launch_word(7)+col;col=diag-row;
        if k<32 {vgt_preds(input,output,cols,rows,col,row);}
        gpu_shared_barrier();
    }
    let mb=row*cols+col;let n=cols*rows;let c=gpu_launch_word(3)+832*mb;
    let m=gpu_launch_word(4);let q=gpu_launch_word(5);
    let block=k>>2;let i=k&3;let chroma=k>=64;let separate=key || chroma;
    let x=block&1;let y=(block>>1)&1;let id=block;
    let s=cols*16;let base=0;let mv=64;
    if !key {mv=gpu_load_u64(c+816);}
    if chroma {
        s=s>>1;base=n*(256+64*(k>=80));
    }else {
        x=x|((block>>1)&2);y=y|((block>>2)&2);id=4*y+x;
    }
    let off=base+((row*s+col)<<(4-chroma))+4*(y*s+x);
    let p=input+off+i*s;let pred=0;
    if key {
        let value=gpu_shared_load64(3456+8*block*chroma);
        let mode=value>>8;
        if !chroma && !mode {pred=gpu_load_u32(output+off-(4*y+1)*s);}
        else if !chroma && mode==1 {pred=0x01010101*load8(output+off+i*s-4*x-1);}
        else {pred=0x01010101*(value&255);}
    }else {pred=vgt_motion(off+i*s,mv,s,chroma);}
    // Keep the predictor rows for the final inverse column pass.
    gpu_shared_store64(3648+8*k,pred);
    vgt_forward(32*k,load8(p)-(pred&255),load8(p+1)-((pred>>8)&255),
                load8(p+2)-((pred>>16)&255),load8(p+3)-(pred>>24));
    gpu_shared_barrier();
    vgt_vertical(k,c,q+80*chroma,key,separate,id);
    gpu_shared_barrier();
    if k==4 || k==5 {vgt_chroma(3200+32*(k-4),c+800+8*(k-4),q+80);}
    if key {
        if k<4 {vgt_hadamard_row(3072+32*k,0);}
        gpu_shared_barrier();
        if k<4 {vgt_hadamard_col(3072+8*k,c+768+8*k,q);}
        gpu_shared_barrier();
        if k<4 {vgt_hadamard_row(3072+32*k,gpu_load_u64(q+56));}
    }
    gpu_shared_barrier();
    vgt_inverse(32*k,!i && separate,id);
    if k<32 {vgt_meta(k,m+32*mb,gpu_load_u64(q+48),gpu_load_u64(q+128),key);}
    if k<16 {
        let field=m+32*n+384*mb+24*k;
        store64(field,mv);store64(field+8,0);store64(field+16,0);
    }
    if !k {store64(c+824,0);}
    gpu_shared_barrier();
    let line=3648+32*block;let shift=8*i;
    let column=((gpu_shared_load64(line)>>shift)&255)|(((gpu_shared_load64(line+8)>>shift)&255)<<8)|
               (((gpu_shared_load64(line+16)>>shift)&255)<<16)|(((gpu_shared_load64(line+24)>>shift)&255)<<24);
    return vgt_add(128*block+8*i,output+off+i,s,column);
}
fn main() {return 78;}
