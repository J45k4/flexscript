// One 8x8 group of chroma samples per macroblock. The source is either
// packed YUV420p8 in mapped memory or a renderer-owned RGBA8 surface.
// Extend the LAST visible sample, not the last pair, into the coded edges.
import "../../../lib/gpu.flex";
import "../avc_color.flex";

fn vge_clip(x,hi) {if x<0 {return 0;}if x>hi {return hi;}return x;}
fn vge_tap(p,s,i,last) {
    if i>=2 && i+3<=last {
        let q=p+s*i;
        let x=load8(q-2*s);let y=load8(q-s);let z=load8(q);
        let u=load8(q+s);let v=load8(q+2*s);let w=load8(q+3*s);
        return x+w-5*(y+v)+20*(z+u);
    }
    let a=load8(p+s*vge_clip(i-2,last))+load8(p+s*vge_clip(i+3,last));
    let b=load8(p+s*vge_clip(i-1,last))+load8(p+s*vge_clip(i+2,last));
    let c=load8(p+s*i)+load8(p+s*vge_clip(i+1,last));
    return a-5*b+20*c;
}
// One lane per luma sample. Retain all 21 rows of unrounded horizontal
// sums needed by the vertical pass over the 16x16 tile. The three output
// planes fit exactly in the two YUV deblock scratch images.
fn vge_half(input,output,k,cols,rows) {
    let w=cols*16;let h=rows*16;let area=w*h;
    let x=gpu_block_x()*16+(k&15);let y=gpu_block_y()*16+(k>>4);
    let hx=vge_tap(input+y*w,1,x,w-1);
    let hy=vge_tap(input+x,w,y,h-1);
    gpu_shared_store64(8*(k+32),hx);
    if k<80 {
        let line=y-2;let pos=k;
        if k>=32 {line=y+14;pos=k+256;}
        let v=vge_tap(input+vge_clip(line,h-1)*w,1,x,w-1);
        gpu_shared_store64(8*pos,v);
    }
    gpu_shared_barrier();
    let p=8*k;
    let a=gpu_shared_load64(p)+gpu_shared_load64(p+640);
    let b=gpu_shared_load64(p+128)+gpu_shared_load64(p+512);
    let c=hx+gpu_shared_load64(p+384);
    let dst=output+y*w+x;
    store8(dst,vge_clip((hx+16)>>5,255));store8(dst+area,vge_clip((hy+16)>>5,255));
    store8(dst+2*area,vge_clip((a-5*b+20*c+512)>>10,255));return 0;
}

// A rare CAVLC overflow is sent as I_PCM. Intra neighbours have already
// predicted from this tile, so preserve its unfiltered reconstruction.
// P tiles have no spatial pixel dependencies and can use the original.
fn vge_pcm(coeff,records,mb,k,cols,rows) {
    if !gpu_load_u64(coeff+832*mb+824) {return 0;}
    let n=cols*rows;let q=gpu_launch_word(4)+mb*32;
    let slot=records+n*8+384*mb;
    let frame=gpu_launch_word(3);let src=gpu_launch_word(5);
    let s=cols*16;let x=gpu_block_x();let y=gpu_block_y();
    let off=(y*16+(k>>2))*s+x*16+(k&3)*4;
    let luma=gpu_load_u32(src+off);
    gpu_store_u32(slot+4*k,luma);
    if src!=frame {gpu_store_u32(frame+off,luma);}
    if k<32 {
        off=n*256+(k>>4)*n*64+(y*8+((k>>1)&7))*(s>>1)+8*x+4*(k&1);
        let c=gpu_load_u32(src+off);
        gpu_store_u32(slot+256+4*k,c);
        if src!=frame {gpu_store_u32(frame+off,c);}
    }
    if !k {
        // PCM has QP=0 for deblocking and contributes 16 coefficients
        // to neighbouring CAVLC contexts.
        gpu_store_u32(q,65536);
        gpu_store_u32(q+4,0x10101010);store64(q+8,0x1010101010101010);
        store64(q+16,0x1010101010101010);gpu_store_u32(q+24,0x10101010);
        gpu_store_u32(q+28,0x04072f);
        store64(records+8*mb,65535);
    }
    return 0;
}
fn kernel(index,input,output,count) {
    let k=gpu_thread_x();let mx=gpu_block_x();let my=gpu_block_y();
    let cols=gpu_grid_dim_x();let rows=gpu_grid_dim_y();
    let kind=gpu_launch_word(2);
    if kind==3 {return vge_half(input,output,k,cols,rows);}
    if kind==2 {return vge_pcm(input,output,my*cols+mx,k,cols,rows);}
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let x=mx*16+2*(k&7);let y=my*16+2*(k>>3);
    let s=cols*16;let size=s*rows*16;
    let dst=output+y*s+x;let u=output+size+(y>>1)*(s>>1)+(x>>1);
    let v=u+(size>>2);
    let right=x>=w;let bottom=y>=h;
    if right {x=w-2;}
    if bottom {y=h-2;}
    let i=y*w+x;
    if kind {
        let p=input+4*i;
        let a=gpu_load_u32(p);let b=gpu_load_u32(p+4);
        let c=gpu_load_u32(p+4*w);let d=gpu_load_u32(p+4*w+4);
        avce_quad(a,b,c,d,dst,s,u,v);
        if right || bottom {
            let last=avce_y(d);
            if right {store8(dst,avce_y(b));store8(dst+s,last);}
            if bottom {
                if right {store8(dst,last);}else {store8(dst,avce_y(c));}
                store8(dst+1,last);
            }
        }
    }else {
        let p=input+i;
        store8(dst,load8(p+bottom*w+right));store8(dst+1,load8(p+bottom*w+1));
        store8(dst+s,load8(p+w+right));store8(dst+s+1,load8(p+w+1));
        p=input+w*h+(y>>1)*(w>>1)+(x>>1);
        store8(u,load8(p));store8(v,load8(p+((w*h)>>2)));
    }
    return 0;
}
fn main() {return 78;}
