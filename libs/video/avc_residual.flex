// H.264 9.2, frame scans with 4:2:0 chroma.
import "avc_bits.flex";
import "avc_transform_math.flex";

// One row per codeword length, shortest first. Each row gives its
// width then the symbols indexed by unsigned codeword, all biased by
// ASCII '0'. A dot leaves the prefix open. '!' ends the table.
fn avc_vlc(b,p) {
    let code=0;
    while load8(p)!=33 {
        let width=load8(p)-48;
        code=2*code+avc_bit(b);
        if code<width {
            let symbol=load8(p+1+code)-48;
            if symbol>=0 {return symbol;}
        }
        p=p+1+width;
    }
    avc_fail(b);return -1;
}

// Table 9-5. Symbol = 4*TotalCoeff + TrailingOnes.
fn avc_token_codes(nc) {
    if nc<0 {return "2.52.02.:008..@<8?944C.>=4..BA!";}
    if nc<2 {return "2.02.52.:04...?6...C946....G>8....KB=88....OFA<8....SJE@8....WNID0@........PVQL[RMH@........c^YX_ZUT@.e......kfa`gb]\\@....prqlsnmhojid!";}
    if nc<4 {return "04..504...:6....C?8......G9<....OBA8K>=48....SFE<8....DJI@8....WNMH0@........_VUP[RQL@........\\^]XcZYT@.o....jhkfedgba`<....srqpmlni!";}
    if nc<8 {return "000@........OKGC?:50@........EFAB=S>9@........<NM8WJI4@........LHVD[RQ@@........c^YT_ZUP@.......e`fa\\gb]X>.psrqlonmhkjid!";}
    return 0;
}
fn avc_coeff_token(b,nc) {
    if nc<8 {return avc_vlc(b,avc_token_codes(nc));}
    let fixed=avc_bits(b,6);
    if fixed==3 {return 0;}
    return fixed+4;
}

// Tables 9-7 through 9-9.
fn avc_zero_codes(total,max) {
    if max==4 {
        if total==1 {return "2.02.1232!";}
        if total==2 {return "2.0221!";}
        if total==3 {return "210!";}
    }
    if total==1 {return "2.004..214..434..654..874..:94..<;4.?>=!";}
    if total==2 {return "008...432106..87654..:94>=<;!";}
    if total==3 {return "008...763216..85404.<:92=;!";}
    if total==4 {return "008...865416..97324<;:0!";}
    if total==5 {return "008...765436.:82102;9!";}
    if total==6 {return "008.97654322.82.12:0!";}
    if total==7 {return "04...56.864322.72.1290!";}
    if total==8 {return "04..544.7632.12.2280!";}
    if total==9 {return "04.6432.52.22.7210!";}
    if total==10 {return "04.5432.22.6210!";}
    if total==11 {return "2.404.235201!";}
    if total==12 {return "2.32.22.4201!";}
    if total==13 {return "2.22.3201!";}
    if total==14 {return "2.2201!";}
    if total==15 {return "201!";}
    return 0;
}
fn avc_total_zeros(b,total,max) {
    if total==max {return 0;}
    let p=avc_zero_codes(total,max);
    if !p {avc_fail(b);return -1;}
    return avc_vlc(b,p);
}

// Table 9-10.
fn avc_run_codes(left) {
    if left==1 {return "210!";}
    if left==2 {return "2.0221!";}
    if left==3 {return "043210!";}
    if left==4 {return "04.210243!";}
    if left==5 {return "04..1045432!";}
    if left==6 {return "04...06124365!";}
    return "008.65432102.72.82.92.:2.;2.<2.=2.>!";
}
fn avc_run_before(b,left) {return avc_vlc(b,avc_run_codes(left));}

// Frame zig-zag, or raster for the 2x2 chroma DC array.
fn avc_scan(dst,max,i) {
    if max==4 {return dst+8*i;}
    return dst+8*(load8("014852369<=:7;>?"+16-max+i)-48);
}

fn avc_residual(b,nc,max,dst) {
    let i=0;
    while i<128 {store64(dst+i,0);i=i+8;}
    if (max!=4 && max!=15 && max!=16) || (nc<0)!=(max==4) {
        avc_fail(b);return -1;
    }
    let token=avc_coeff_token(b,nc);
    let total=token>>2;let ones=token&3;
    if avc_error(b) || total>max || ones>total {avc_fail(b);return -1;}
    if !total {return 0;}

    // Levels arrive in reverse scan order. Pack them at the start of
    // the scan so expanding zero runs later never overwrites unread levels.
    let suffix=0;
    if total>10 && ones<3 {suffix=1;}
    i=0;
    while i<total {
        let level=0;
        if i<ones {level=1-2*avc_bit(b);}
        else {
            let prefix=0;
            while !avc_bit(b) {
                prefix=prefix+1;
                if prefix>28 || avc_error(b) {avc_fail(b);return -1;}
            }
            let size=suffix;let code=prefix<<suffix;
            if prefix==14 && !suffix {size=4;}
            if prefix>=15 {
                size=prefix-3;code=15<<suffix;
                if !suffix {code=code+15;}
                if prefix>=16 {code=code+(1<<size)-4096;}
            }
            code=code+avc_bits(b,size);
            if i==ones && ones<3 {code=code+2;}
            level=1+(code>>1);
            if !suffix {suffix=1;}
            if suffix<6 && level>(3<<(suffix-1)) {suffix=suffix+1;}
            if code&1 {level=0-level;}
        }
        if avc_error(b) || level< -32768 || level>32767 {avc_fail(b);return -1;}
        store64(avc_scan(dst,max,total-1-i),level);
        i=i+1;
    }
    let left=avc_total_zeros(b,total,max);
    if avc_error(b) || left+total>max {avc_fail(b);return -1;}
    i=total-1;
    while left && i>=0 {
        let src=avc_scan(dst,max,i);
        store64(avc_scan(dst,max,i+left),load64(src));store64(src,0);
        if i {
            let run=avc_run_before(b,left);
            if avc_error(b) || run>left {avc_fail(b);return -1;}
            left=left-run;
        }
        i=i-1;
    }
    return total;
}

// Inverse quantization factors. Each QP remainder has
// three factors (both indices even, mixed, both odd), biased by '0'.
fn avc_res_factors(qp) {return ":=@;>B=@D>BG@DIBGM"+3*(qp%6);}
fn avc_res_scale(qp,kind) {
    return (load8(avc_res_factors(qp)+kind)-48)<<(qp/6);
}
fn avc_tx_scale4(factors,shift,weights,i) {
    let kind=(i&1)+((i>>2)&1);
    return ((load8(factors+kind)-48)*load8(weights+i))<<shift;
}

fn avc_tx_put4(p,step,i,a,b,c,d) {
    p=p+i*step;
    store64(p,a);store64(p+step,b);store64(p+2*step,c);store64(p+3*step,d);
    return 0;
}
fn avc_inverse_line(p,step,hadamard) {
    return avc_tx4(p,step,load64(p),load64(p+step),
                   load64(p+2*step),load64(p+3*step),hadamard);
}
fn avc_inverse_square(p,hadamard) {
    let i=0;
    while i<4 {avc_inverse_line(p+i*32,8,hadamard);i=i+1;}
    i=0;
    while i<4 {avc_inverse_line(p+i*8,32,hadamard);i=i+1;}
    return 0;
}

// Consume the block in place. A separately transformed DC coefficient
// has already been scaled and must bypass ordinary inverse quantization.
fn avc_res_add(p,stride,block,qp,separate,weights) {
    let factors=avc_res_factors(qp);let shift=qp/6;let i=separate;let ac=0;
    while i<16 {
        let v=load64(block+i*8);
        if v {
            ac=i;let scale=avc_tx_scale4(factors,shift,weights,i);
            store64(block+i*8,avc_tx_q4(v,scale));
        }
        i=i+1;
    }
    // The last nonzero index stays zero for DC-only and empty blocks.
    // This is common after the separate intra and chroma DC transforms.
    if !ac {
        let v=load64(block);
        if (v+32)>>6 {
            i=0;
            while i<4 {
                avc_tx_add(p,v);avc_tx_add(p+1,v);avc_tx_add(p+2,v);avc_tx_add(p+3,v);
                p=p+stride;i=i+1;
            }
        }
        return 1;
    }
    avc_inverse_square(block,0);
    i=0;
    while i<4 {
        avc_tx_add(p,load64(block));avc_tx_add(p+1,load64(block+8));
        avc_tx_add(p+2,load64(block+16));avc_tx_add(p+3,load64(block+24));
        block=block+32;p=p+stride;i=i+1;
    }
    return 1;
}
fn avc_res_plane(p,stride,blocks,dc,qp,weights) {
    let a=load64(dc);let b=load64(dc+8);
    let c=load64(dc+16);let d=load64(dc+24);
    let scale=avc_res_scale(qp,0)*load8(weights);
    store64(blocks,((a+b+c+d)*scale)>>5);
    store64(blocks+128,((a-b+c-d)*scale)>>5);
    store64(blocks+256,((a+b-c-d)*scale)>>5);
    store64(blocks+384,((a-b-c+d)*scale)>>5);
    let i=0;
    while i<4 {
        avc_res_add(p+4*(i&1)+4*(i>>1)*stride,stride,blocks+i*128,qp,1,weights);
        i=i+1;
    }
    return 1;
}
fn avc_add_chroma(u,v,stride,coeff,qpc,qpr,weights) {
    avc_res_plane(u,stride/2,coeff+16*128,coeff+25*128,qpc,weights+16);
    avc_res_plane(v,stride/2,coeff+20*128,coeff+26*128,qpr,weights+32);
    return 1;
}

fn avc_add_luma(y,stride,coeff,qp,intra16,weights,nz) {
    let dc=coeff+24*128;
    if intra16 {avc_inverse_square(dc,1);}
    let i=0;
    while i<16 {
        // Four 8x8 groups, each containing four 4x4 blocks.
        let x=(i&1)+((i>>1)&2);let row=((i>>1)&1)+((i>>2)&2);
        let block=coeff+i*128;
        if intra16 {
            let value=load64(dc+8*(row*4+x));
            store64(block,(value*avc_res_scale(qp,0)*load8(weights)+32)>>6);
        }
        if load8(nz+i) || (intra16 && load64(block)) {
            avc_res_add(y+4*(row*stride+x),stride,block,qp,intra16,weights);
        }
        i=i+1;
    }
    return 1;
}
