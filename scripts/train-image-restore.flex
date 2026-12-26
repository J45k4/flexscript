// Reproduce libs/image/restore-weights.flex on stdout from the source images.
// The fitted model is deliberately not imported here.
import "train-image-restore-data.flex";
import "../lib/f64.flex";

// Each class owns 24 rows of [X'X | X'Y] (28 columns) and a sample count.
// X contains 24 integer features. The last 1 or 4 slots in each example
// are the training targets. Only the upper triangle of X'X is needed.
fn irt_accumulate(m,vector,outputs) {
    let end=192+8*outputs;let row=0;
    while row<192 {
        let value=load64(vector+row);
        if value {
            let col=row;
            while col<end {
                store64(m+col,load64(m+col)+value*load64(vector+col));
                col=col+8;
            }
        }
        m=m+224;row=row+8;
    }
    store64(m,load64(m)+1);return 0;
}

// Precompute the eight square symmetries for 5x5 patches and 2x2 targets.
fn irt_maps() {
    let maps=h_take(8*32);let turn=0;
    while turn<8 {
        let side=5;
        while side>=2 {
            let i=0;
            while i<side*side {
                let x=i%side;let y=i/side;
                if turn&1 {x=side-1-x;}if turn&2 {y=side-1-y;}
                let source=y*side+x;if turn&4 {source=x*side+y;}
                let at=turn*32+i;if side==2 {at=at+25;}
                store8(maps+at,source);i=i+1;
            }
            side=side-3;
        }
        turn=turn+1;
    }
    return maps;
}

fn irt_luma(q) {return (load8(q)+2*load8(q+1)+load8(q+2)+2)>>2;}

fn irt_super(c,stats,clean,maps,offset) {
    let ox=offset&1;let oy=offset>>1;
    let low=irt_reduce(c,clean,ox,oy);let w=image_width(low);let h=image_height(low);
    let stride=image_stride(clean);let patch=h_take(256);let rotated=h_take(256);
    let truth=h_take(4);let v=h_take(224);let y=0;
    while y<h {
        let x=0;
        while x<w {
            imr_patch(patch,image_pixels(low),w,h,x,y,0);
            let q=image_pixels(clean)+(2*y+oy)*stride+(2*x+ox)*4;
            store8(truth,irt_luma(q));store8(truth+1,irt_luma(q+4));
            store8(truth+2,irt_luma(q+stride));store8(truth+3,irt_luma(q+stride+4));
            let center=load8(patch+112);let map=maps;
            while map<maps+256 {
                let k=0;
                while k<25 {
                    let value=load8(patch+100+load8(map+k));
                    store8(rotated+100+k,value);
                    if k<12 {store64(v+8*k,value-center);}
                    else if k>12 {store64(v+8*(k-1),value-center);}
                    k=k+1;
                }
                k=0;
                while k<4 {
                    store64(v+192+k*8,load8(truth+load8(map+25+k))-center);k=k+1;
                }
                let bucket=imr_bucket(rotated,0);
                irt_accumulate(stats+bucket*5384,v,4);map=map+32;
            }
            x=x+1;
        }
        y=y+1;
    }
    image_free(low);return 0;
}

fn irt_denoise(c,stats,clean,id,level,shared) {
    let noisy=irt_noisy(c,clean,id,level,shared);
    let w=image_width(noisy);let h=image_height(noisy);
    let patch=h_take(256);let v=h_take(200);
    let variance=imr_variance(irt_strength(level));let y=0;
    while y<h {
        let x=0;
        while x<w {
            imr_patch(patch,image_pixels(noisy),w,h,x,y,0);
            let bucket=imr_bucket(patch,variance);
            // Sample all channels evenly without triplicating observations
            // on grayscale scenes. Tied weights are shared across channels.
            let color=(x+2*y+level+id)%3;let center=load8(patch+48+color);
            let k=0;
            while k<12 {
                let a=patch+k*4;let b=patch+96-k*4;
                let da=load8(a+color)-center;let db=load8(b+color)-center;
                let ga=imr_gain(a,patch+48,variance);let gb=imr_gain(b,patch+48,variance);
                store64(v+k*8,da+db);
                store64(v+96+k*8,((da*ga+128)>>8)+((db*gb+128)>>8));
                k=k+1;
            }
            store64(v+192,load8(image_pixels(clean)+4*(y*w+x)+color)-center);
            irt_accumulate(stats+(level*7+bucket)*5384,v,1);
            x=x+1;
        }
        y=y+1;
    }
    image_free(noisy);return 0;
}

// Apply all eight square symmetries to the denoiser statistics. Its target
// is invariant and rotating a patch merely permutes the paired taps and
// directional classes. Transforming X'X and X'Y is equivalent to processing
// eight versions of every noisy example, with much less computation.
fn irt_denoise_symmetries(stats,maps) {
    let dest=h_zero(h_take(35*5384),35*5384);
    let order=h_take(25);store8(order+24,24);
    let turn=0;
    while turn<8 {
        let k=0;
        while k<12 {
            let tap=load8(maps+turn*32+k);if tap>12 {tap=24-tap;}
            store8(order+k,tap);store8(order+12+k,tap+12);k=k+1;
        }
        let index=0;
        while index<35 {
            let bucket=index%7;let src=bucket;
            if (bucket==3 || bucket==5) && (turn&4) {src=8-bucket;}
            if (bucket==4 || bucket==6) && ((turn&3)==1 || (turn&3)==2) {src=10-bucket;}
            let a=stats+(index-bucket+src)*5384;let b=dest+index*5384;
            let i=0;
            while i<24 {
                let j=i;
                while j<25 {
                    let row=load8(order+i);let col=load8(order+j);
                    if row>col {let tmp=row;row=col;col=tmp;}
                    let q=b+224*i+8*j;
                    store64(q,load64(q)+load64(a+224*row+8*col));j=j+1;
                }
                i=i+1;
            }
            store64(b+5376,load64(b+5376)+load64(a+5376));index=index+1;
        }
        turn=turn+1;
    }
    return dest;
}

// Ridge regression. Accumulate exact integer statistics before converting
// to binary64. A positive diagonal penalty makes each matrix positive
// definite, so elimination can use the symmetric upper triangle in place.
fn irt_solve(m,outputs,ridge) {
    let end=192+outputs*8;let i=0;
    while i<192 {
        let row=m+28*i;let j=i;
        while j<end {
            let v=load64(row+j);if i==j {v=v+ridge;}
            store64(row+j,f64_from_i64(v));j=j+8;
        }
        i=i+8;
    }
    i=0;
    while i<192 {
        let pivot=m+i*28;let diag=load64(pivot+i);
        h_assert(f64_is_finite(diag) && f64_gt(diag,0),"Singular restoration fit");
        let k=i+8;
        while k<192 {
            let row=m+28*k;let ratio=f64_div(load64(pivot+k),diag);let j=k;
            while j<end {
                store64(row+j,f64_sub(load64(row+j),f64_mul(ratio,load64(pivot+j))));
                j=j+8;
            }
            k=k+8;
        }
        i=i+8;
    }
    while i>0 {
        i=i-8;let row=m+28*i;let j=192;
        while j<end {
            let rhs=load64(row+j);let k=i+8;
            while k<192 {
                rhs=f64_sub(rhs,f64_mul(load64(row+k),load64(m+28*k+j)));k=k+8;
            }
            store64(row+j,f64_div(rhs,load64(row+i)));j=j+8;
        }
    }
    return 0;
}

fn irt_emit_row(out,m,row,phase,super) {
    let weights=h_take(200);let sum=0;let k=0;
    while k<24 {
        let v=load64(m+k*224+192+phase*8);
        h_assert(f64_is_finite(v),"Nonfinite restoration coefficient");
        let w=f64_to_i64_round(f64_mul(v,f64_from_i64(4096)));
        let idx=k;if super && k>=12 {idx=idx+1;}
        store64(weights+idx*8,w);sum=sum+w;k=k+1;
    }
    // Training used differences from the center. Expand the center tap so
    // the integer filter preserves constant fields exactly after rounding.
    let taps=24;
    if super {taps=25;store64(weights+96,4096-sum);}
    h_text(out,"    if row==");h_text(out,h_int(row));h_text(out," {return \"");
    k=0;
    while k<taps {
        let w=load64(weights+k*8);
        h_assert(w>= -32768 && w<=32767,"Restoration coefficient out of bounds");
        if k {h_text(out," ");}
        h_text(out,h_int(w));k=k+1;
    }
    h_text(out,"\";}\n");return 0;
}

fn irt_fit(out,stats,super) {
    let buckets=35;let outputs=1;let label="denoise";
    if super {buckets=27;outputs=4;label="super";}
    h_text(out,"fn imr_");h_text(out,label);h_text(out,"_row(row) {\n");
    let j=0;let total=0;let minimum=9223372036854775807;
    while j<buckets {
        let m=stats+5384*j;let count=load64(m+5376);
        h_assert(count>=100,"Insufficient training examples in a restoration class");
        if count<minimum {minimum=count;}total=total+count;
        let ridge=count/4+64;
        if !super {ridge=count*imr_variance(irt_strength(j/7))/256+64;}
        irt_solve(m,outputs,ridge);
        let phase=0;
        while phase<outputs {
            irt_emit_row(out,m,j*outputs+phase,phase,super);phase=phase+1;
        }
        j=j+1;
    }
    h_text(out,"    return 0;\n}\n");
    h_print(2,label);h_print(2," samples ");h_print(2,h_int(total));
    h_print(2,", smallest class ");h_print(2,h_int(minimum));h_print(2,"\n");
    return 0;
}

fn main() {
    let c=image_context_scalar();h_assert(c,"Cannot allocate image context");
    let sr=h_zero(h_take(27*5384),27*5384);let dn=h_zero(h_take(35*5384),35*5384);
    let maps=irt_maps();let id=0;
    while id<10 {
        let mark=h_mark();let clean=irt_source(c,id);let offset=0;
        while offset<4 {irt_super(c,sr,clean,maps,offset);offset=offset+1;}
        let level=0;
        while level<5 {
            irt_denoise(c,dn,clean,id,level,0);
            if id<4 {irt_denoise(c,dn,clean,id,level,1);}
            level=level+1;
        }
        image_free(clean);h_reset(mark);id=id+1;
    }
    image_context_free(c);
    let out=h_buffer();
    h_text(out,"// Generated by scripts/train-image-restore.flex. Signed Q12 coefficients.\n");
    h_text(out,"// SR rows are indexed by bucket * 4 + phase. Each row sums to 4096.\n");
    irt_fit(out,sr,1);
    h_text(out,"\n// Denoise rows are indexed by noise level * 7 + bucket.\n");
    irt_fit(out,irt_denoise_symmetries(dn,maps),0);
    h_assert(h_write(1,h_data(out),h_size(out))==h_size(out),"Cannot write restoration weights");
    h_reset(0);return 0;
}
