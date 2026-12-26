// AAC synthesis filter bank for 1024-line frames and eight 128-line
// short blocks. Each transform plan occupies 32*N bytes.
import "../../lib/bytes.flex";
import "aac_math.flex";

// Consecutive complex unit vectors with a fixed angular step.
fn aac_rotations(p,count,start,step) {
    let c=f64_cos(step);let s=f64_sin(step);
    let r=f64_cos(start);let i=f64_sin(start);
    while count {
        store64(p,r);store64(p+8,i);
        let x=aac_sub(aac_mul(r,c),aac_mul(i,s));
        i=aac_add(aac_mul(i,c),aac_mul(r,s));r=x;
        p=p+16;count=count-1;
    }
    return 0;
}

// I0(2*sqrt(x)), evaluated from its power series. Even for alpha=6
// the sum stops changing at binary64 precision before term 40.
fn aac_kaiser(x) {
    let sum=0x3ff0000000000000;let term=sum;let k=1;
    while k<=40 {
        term=aac_mul(term,aac_div(x,aac_float(k*k)));
        let v=aac_add(sum,term);
        if v==sum {return sum;}
        sum=v;k=k+1;
    }
    return sum;
}
fn aac_plan(p,n) {
    let pi=0x400921fb54442d18;let step=aac_div(pi,aac_float(n));
    let alpha=4;if n==128 {alpha=6;}
    let z=aac_mul(step,aac_float(alpha));z=aac_mul(z,z);
    let angle=aac_mul(step,0x3fe0000000000000);
    let s=f64_sin(angle);let c=f64_cos(angle);
    let a=f64_sin(aac_mul(angle,0x3fe0000000000000));
    let v=f64_cos(aac_mul(angle,0x3fe0000000000000));
    let sum=0;let i=0;
    while i<n {
        store64(p+8*i,a);
        let x=aac_add(aac_mul(a,c),aac_mul(v,s));
        v=aac_sub(aac_mul(v,c),aac_mul(a,s));a=x;
        sum=aac_add(sum,aac_kaiser(aac_mul(z,aac_float(i*(n-i)))));
        store64(p+8*n+8*i,sum);
        i=i+1;
    }
    // The full Kaiser sum includes the Nth endpoint I0(0) = 1.
    sum=aac_add(sum,0x3ff0000000000000);
    i=0;
    while i<n {
        let q=p+8*n+8*i;
        store64(q,aac_sqrt(aac_div(load64(q),sum)));
        i=i+1;
    }
    aac_rotations(p+16*n,n/2,aac_mul(step,0x3fc0000000000000),step);
    aac_rotations(p+24*n,n/4,0,aac_mul(step,0x4010000000000000));
    i=0;
    while i<n/2 {
        let rev=0;let j=i;let k=n/2;
        while k>1 {rev=rev*2+(j&1);j=j>>1;k=k>>1;}
        store64(p+28*n+8*i,rev*16);i=i+1;
    }
    return 0;
}

// Radix-2 positive-sign FFT. Input pairs are already in bit-reversed
// order. The table spans the first half turn for the largest stage.
fn aac_fft(tmp,roots,n) {
    let half=16;let bytes=n*8;
    while half<bytes {
        let stride=bytes*8/half;let base=tmp;
        while base<tmp+bytes {
            let p=base;let w=roots;
            while p<base+half {
                let q=p+half;
                let c=load64(w);let s=load64(w+8);
                let r=load64(q);let i=load64(q+8);
                let a=aac_sub(aac_mul(c,r),aac_mul(s,i));
                let b=aac_add(aac_mul(s,r),aac_mul(c,i));
                let u=load64(p);let v=load64(p+8);
                store64(p,aac_add(u,a));store64(p+8,aac_add(v,b));
                store64(q,aac_sub(u,a));store64(q+8,aac_sub(v,b));
                p=p+16;w=w+stride;
            }
            base=base+2*half;
        }
        half=half*2;
    }
    return 0;
}

// DCT-IV paired as C[2j] + i*C[N-1-2j]. Pre- and post-rotations by
// pi*(j+1/8)/N leave a single N/2-point FFT. The IMDCT is a signed
// reflection of these N results, unfolded as the windows are applied.
fn aac_dct(plan,tmp,x,n) {
    let tw=plan+16*n;let i=0;
    while i<n/2 {
        let p=tmp+load64(plan+28*n+8*i);
        let c=load64(tw+16*i);let s=load64(tw+16*i+8);
        let a=load64(x+16*i);let b=load64(x+8*n-8-16*i);
        store64(p,aac_add(aac_mul(a,c),aac_mul(b,s)));
        store64(p+8,aac_sub(aac_mul(a,s),aac_mul(b,c)));
        i=i+1;
    }
    aac_fft(tmp,plan+24*n,n);
    let scale=aac_div(0x3ff0000000000000,aac_float(n));
    i=0;
    while i<n/2 {
        let c=load64(tw+16*i);let s=load64(tw+16*i+8);
        let a=load64(tmp+16*i);let b=load64(tmp+16*i+8);
        let r=aac_sub(aac_mul(a,c),aac_mul(b,s));
        let v=aac_add(aac_mul(a,s),aac_mul(b,c));
        store64(x+16*i,aac_mul(r,scale));
        store64(x+8*n-8-16*i,aac_mul(v,scale));
        i=i+1;
    }
    return 0;
}

// The short side of a transition contains 448 zeros, the rising short
// window and 448 ones, traversed in reverse for a long-start block.
fn aac_transition(shortwin,i) {
    if i<448 {return 0;}
    if i<576 {return load64(shortwin+8*(i-448));}
    return 0x3ff0000000000000;
}
fn aac_window(b,dst,x,n,seq,prev,shape) {
    let plan=b+77824;if n==128 {plan=b+110592;}
    aac_dct(plan,b+131072,x,n);
    let left=plan+8*n*prev;let right=plan+8*n*shape;
    let i=0;
    while i<n {
        let a=load64(left+8*i);let z=load64(right+8*i);
        if seq==3 {a=aac_transition(b+110592+1024*prev,i);}
        if seq==1 {z=aac_transition(b+110592+1024*shape,i);}
        let l=0;let r=0;
        if i<n/2 {
            l=load64(x+4*n+8*i);r=aac_neg(load64(x+4*n-8-8*i));
        }else {
            l=aac_neg(load64(x+12*n-8-8*i));r=aac_neg(load64(x+8*i-4*n));
        }
        let p=dst+8*i;let q=dst+16*n-8-8*i;
        store64(p,aac_add(load64(p),aac_mul(a,l)));
        store64(q,aac_add(load64(q),aac_mul(z,r)));
        i=i+1;
    }
    return 0;
}

fn aac_synthesize(b,ch,out,stride) {
    let seq=load64(ch);let shape=load64(ch+8);let prev=load64(ch+56);
    let tmp=b+114688;let spectrum=ch+4096;let overlap=ch+12288;
    bytes_fill(tmp,0,16384);
    if seq==2 {
        let w=0;
        while w<8 {
            aac_window(b,tmp+8*448+1024*w,spectrum+1024*w,128,seq,prev,shape);
            prev=shape;w=w+1;
        }
    }else {
        aac_window(b,tmp,spectrum,1024,seq,prev,shape);
    }
    let i=0;
    while i<8192 {
        let v=f64_to_i64_nearest(aac_add(load64(overlap+i),load64(tmp+i)));
        if v< -32768 {v= -32768;}
        if v>32767 {v=32767;}
        store8(out,v);store8(out+1,v>>8);
        out=out+stride;i=i+8;
    }
    bytes_copy(overlap,tmp+8192,8192);
    store64(ch+56,shape);
    return 0;
}
