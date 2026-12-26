// CAVLC, one wave per macroblock. Each lane owns one syntax fragment and
// up to sixteen 32-bit words. GPU packing leaves only raster-order skip
// runs, PCM alignment, RBSP termination and escaping for the host.
import "../../../lib/gpu.flex";

// avc.flex also owns host-only tables. Mirror the 4:2:0 neighbour
// geometry here, using the exact same 32-byte metadata layout.
fn vgp_nc(m,i,col,row,cols) {
    let a= -1;let b= -1;
    let x=i&1;let y=(i>>1)&1;let delta=1;let down=2;
    if i<16 {
        x=x|((i>>1)&2);y=y|((i>>2)&2);
        if !(x&1) {delta=3;}
        if !(y&1) {down=6;}
    }
    let p=m+4+i;
    if x {a=load8(p-delta);}else if col {a=load8(p-32+1+4*(i<16));}
    if y {b=load8(p-down);}else if row {b=load8(p-32*cols+2+8*(i<16));}
    if a<0 {if b<0 {return 0;}return b;}
    if b<0 {return a;}
    return (a+b+1)>>1;
}
fn vgp_x(v) {return (v<<32)>>48;}
fn vgp_y(v) {return (v<<16)>>48;}
fn vgp_zero(v) {return !v || ((v&1) && !(v&0xffffffff0000));}
fn vgp_median(a,b,c) {
    if a>b {let t=a;a=b;b=t;}
    if c<a {return a;}if c<b {return c;}return b;
}

// Cursor in the high word, up to 31 pending bits in the low word. At
// most 28 bits enter per call. Lane-major addressing avoids LDS conflicts.
fn vgp_put(state,code,width) {
    let n=state>>32;let pending=(n&31)+width;
    let bits=((state&4294967295)<<width)|code;
    if pending>=32 {
        gpu_shared_store64(8*gpu_lane()+256*(n>>5),(bits>>(pending-32))&4294967295);
    }
    return ((n+width)<<32)|(bits&4294967295);
}
fn vgp_ue(state,value) {
    let x=value+1;let width=1;
    while x>1 {width=width+2;x=x>>1;}
    return vgp_put(state,value+1,width);
}
fn vgp_se(state,value) {
    if value>0 {return vgp_ue(state,2*value-1);}
    return vgp_ue(state,-2*value);
}
fn vgp_code(state,p) {
    let code=gpu_load_u32(p);
    return vgp_put(state,code&65535,code>>16);
}
fn vgp_token(table,nc,token) {
    if nc>=8 {
        if !token {return vgp_put(0,3,6);}
        return vgp_put(0,token-4,6);
    }
    let kind=(nc>=0)+(nc>=2)+(nc>=4);
    return vgp_code(0,table+256+272*kind+4*token);
}
fn vgp_level(state,code,suffix) {
    let prefix=code>>suffix;
    if prefix<14 || (suffix && prefix==14) {
        let one=1<<suffix;
        return vgp_put(state,one|(code&(one-1)),prefix+suffix+1);
    }
    if !suffix && code<30 {return vgp_put(state,16+code-14,19);}
    return vgp_put(state,4096+code-(15<<suffix)-15*!suffix,28);
}

// The second half of LDS is scratch for (level, position) pairs. The
// packed columns use a transposed frame zigzag. Chroma DC uses raster.
fn vgp_residual(table,block,nc,max) {
    let list=4096+8*gpu_lane();
    let i=max;let count=0;let ones=0;let signs=0;
    while i {
        i=i-1;let j=i;
        if max!=4 {j=(0xfbeda7369c852140>>(4*(i+16-max)))&15;}
        let v=(gpu_load_u16(block+2*j)<<48)>>48;
        if v {
            // Reserve an out-of-range length for a Baseline level escape
            // that would require more than the allowed twelve suffix bits.
            if v< -2047 || v>2047 {return 4096<<32;}
            if count==ones && ones<3 && (v==1 || v== -1) {
                ones=ones+1;signs=2*signs+(v<0);
            }
            gpu_shared_store64(list+256*count,(v<<8)|i);count=count+1;
        }
    }
    let state=vgp_token(table,nc,4*count+ones);
    if !count {return state;}
    if ones {state=vgp_put(state,signs,ones);}
    let suffix=count>10 && ones<3;
    i=ones;
    while i<count {
        let v=gpu_shared_load64(list+256*i)>>8;let sign=v<0;
        if sign {v= -v;}
        let code=2*v-2+sign-2*(i==ones && ones<3);
        state=vgp_level(state,code,suffix);
        if !suffix {suffix=1;}
        if suffix<6 && v>(3<<(suffix-1)) {suffix=suffix+1;}
        i=i+1;
    }
    if count<max {
        let prev=gpu_shared_load64(list)&255;let left=prev+1-count;
        state=vgp_code(state,table+1344+64*count+1024*(max==4)+4*left);
        i=1;
        while left && i<count {
            let at=gpu_shared_load64(list+256*i)&255;
            let run=prev-at-1;let row=left;if row>7 {row=7;}
            state=vgp_code(state,table+2624+64*row+4*run);
            left=left-run;prev=at;i=i+1;
        }
    }
    return state;
}
fn vgp_mv(c,m,d) {
    if load8(m+32*d+2) {return 64;}
    return gpu_load_u64(c+832*d+816);
}
// Single-reference P16x16, including top-right fallback, the lone
// matching-reference rule, and the special zero vector for P-skip.
fn vgp_header(table,c,m,col,row,cols,key,cbp) {
    if key {
        let t=1+load8(m+29)+4*(cbp>>4)+12*((cbp&15)!=0);
        return vgp_put(vgp_ue(0,t),3,2); // DC chroma, zero QP delta
    }
    let a=0;let b=0;let d=0;
    if col {a=vgp_mv(c,m,-1);}
    if row {
        b=vgp_mv(c,m,-cols);
        if col+1<cols {d=vgp_mv(c,m,1-cols);}
        else if col {d=vgp_mv(c,m,-1-cols);}
    }
    let zero=vgp_zero(a) || vgp_zero(b);
    if !b && !d {b=a;d=a;}
    let x=0;let y=0;
    if (a&1)+(b&1)+(d&1)==1 {
        let pick=a;if b&1 {pick=b;}else if d&1 {pick=d;}
        x=vgp_x(pick);y=vgp_y(pick);
    }else {
        x=vgp_median(vgp_x(a),vgp_x(b),vgp_x(d));
        y=vgp_median(vgp_y(a),vgp_y(b),vgp_y(d));
    }
    let mv=gpu_load_u64(c+816);let dx=vgp_x(mv);let dy=vgp_y(mv);
    if !cbp && dx==x*!zero && dy==y*!zero {return 0;}
    let state=vgp_se(vgp_se(vgp_put(0,1,1),dx-x),dy-y);
    state=vgp_ue(state,load8(table+3136+cbp));
    if cbp {state=vgp_put(state,1,1);}
    return state;
}
fn vgp_fragment(lane,table,c,m,col,row,cols,key) {
    let cbp=load8(m+28);
    if !lane {return vgp_header(table,c,m,col,row,cols,key,cbp);}
    let block=c;let max=16;let nc= -1;let i=0;
    if lane==1 {
        if !key {return 0;}
        block=c+768;
    }else if lane<18 {
        i=lane-2;
        if !(cbp&(1<<(i>>2))) {return 0;}
        block=c+32*i;max=16-key;
    }else if lane<20 {
        if !(cbp&48) {return 0;}
        block=c+800+8*(lane-18);max=4;
    }else {
        if lane>=28 || !(cbp&32) {return 0;}
        i=lane-4;block=c+32*i;max=15;
    }
    if max!=4 {
        nc=vgp_nc(m,i,col,row,cols);
        if lane!=1 && !load8(m+4+i) {return vgp_token(table,nc,0);}
    }
    return vgp_residual(table,block,nc,max);
}
fn vgp_sum(v) {
    let lane=gpu_lane();let step=1;
    while step<32 {
        let p=gpu_shuffle(v,(lane-step)&31,4294967295);
        if lane>=step {v=v+p;}
        step=step<<1;
    }
    return v;
}
// Every fragment owns its interior words, including a possible partial
// tail. Merge first fragments sharing one destination word by segmented
// OR. A single lane then combines that result with any preceding tail.
fn vgp_merge(dst,start,len,total) {
    let lane=gpu_lane();let p=lane*8;let word=start>>5;let shift=start&31;
    let first=0;let base=4096+8*word;
    if len {
        let v=gpu_shared_load64(p);first=v>>shift;
        let bit=32-shift;let i=1;
        while bit<len {
            let next=0;
            if 32*i<len {next=gpu_shared_load64(p+256*i);}
            gpu_shared_store64(base+8*i,((v<<(32-shift))|(next>>shift))&4294967295);
            v=next;bit=bit+32;i=i+1;
        }
    }
    let step=1;
    while step<32 {
        let j=(lane+step)&31;
        let other=gpu_shuffle(first,j,4294967295);
        let id=gpu_shuffle(word,j,4294967295);
        if lane+step<32 && word==id {first=first|other;}
        step=step<<1;
    }
    let prev=gpu_shuffle(word,(lane+31)&31,4294967295);
    gpu_shared_barrier();
    if (!lane || word!=prev) && start<total {
        if shift {first=first|gpu_shared_load64(base);}
        gpu_shared_store64(base,first);
    }
    gpu_shared_barrier();
    let k=lane;
    while k*32<total {gpu_store_u32(dst+4*k,gpu_shared_load64(4096+8*k));k=k+32;}
    return 0;
}
fn vgp_neighbour(c,col,row,cols) {
    if col && gpu_load_u64(c+824-832) {return 1;}
    if !row {return 0;}
    let p=c+824-832*cols;
    return gpu_load_u64(p) || (col && gpu_load_u64(p-832)) ||
           (col+1<cols && gpu_load_u64(p+832));
}
fn kernel(index,input,output,count) {
    let lane=gpu_lane();let cols=gpu_grid_dim_x();let rows=gpu_grid_dim_y();
    let col=gpu_block_x();let row=gpu_block_y();let mb=cols*row+col;
    let c=input+832*mb;let second=gpu_launch_word(3);
    if second && (gpu_load_u64(c+824) || !vgp_neighbour(c,col,row,cols)) {return 0;}
    let state=vgp_fragment(lane,gpu_launch_word(1),c,gpu_launch_word(0)+32*mb,
                           col,row,cols,gpu_launch_word(2));
    let len=state>>32;let end=vgp_sum(len);let total=gpu_shuffle(end,31,4294967295);
    // Switching an adjacent tile to PCM can change at most 17 tokens
    // (15 extra bits each) and two motion differences. Leave 336 bits.
    if !second && total>2736 {
        if !lane {store64(c+824,1);}
        return 0;
    }
    if !lane {store64(output+8*mb,total);}
    if !total || total>3072 {return 0;}
    if len&31 {
        gpu_shared_store64(8*lane+256*(len>>5),(state<<(32-(len&31)))&4294967295);
    }
    gpu_shared_barrier();
    return vgp_merge(output+8*cols*rows+384*mb,end-len,len,total);
}
fn main() {return 78;}
