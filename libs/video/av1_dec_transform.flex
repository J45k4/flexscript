// AV1 sections 7.12 and 7.13. All transforms use integer arithmetic.
// Reversing six bits once also gives every shorter permutation.
fn av1d_transform_init(d) {
    let c=d+219136;let i=0;
    let lookup="4096 4095 4091 4085 4076 4065 4052 4036 4017 3996 3973 3948 3920 3889 3857 3822 3784 3745 3703 3659 3612 3564 3513 3461 3406 3349 3290 3229 3166 3102 3035 2967 2896 2824 2751 2675 2598 2520 2440 2359 2276 2191 2106 2019 1931 1842 1751 1660 1567 1474 1380 1285 1189 1092 0995 0897 0799 0700 0601 0501 0401 0301 0201 0101 0000";
    while i<=64 {
        let v=av1t_qvalue(lookup+80*(i>>4),i);store64(c+8*i,v);
        store64(c+8*(128-i),-v);
        let x=i;let j=0;let r=0;
        while j<6 {r=(r<<1)|(x&1);x=x>>1;j=j+1;}
        store8(d+220224+i,r);i=i+1;
    }
    return 1;
}
fn av1d_reverse(d,n,i) {return load8(d+220224+i)>>(6-word_high_bit(n));}
fn av1d_clamp16(v) {if v< -32768 {return -32768;}if v>32767 {return 32767;}return v;}
fn av1d_round12(v) {return (v+2048)>>12;}
fn av1d_rotate(d,t,i,j,a,flip) {
    let c=load64(d+219136+8*a);let s=load64(d+219136+8*av1d_max(a-64,64-a));
    let x=load64(t+8*i);let y=load64(t+8*j);
    let z=av1d_round12(x*c-y*s);let v=av1d_round12(x*s+y*c);
    if flip {store64(t+8*i,v);store64(t+8*j,z);}
    else {store64(t+8*i,z);store64(t+8*j,v);}
    return 1;
}
fn av1d_pair(t,i,j,flip) {
    let x=load64(t+8*i);let y=load64(t+8*j);
    let sum=av1d_clamp16(x+y);
    if flip {store64(t+8*i,av1d_clamp16(y-x));store64(t+8*j,sum);}
    else {store64(t+8*i,sum);store64(t+8*j,av1d_clamp16(x-y));}
    return 1;
}
// The first two DCT stages are also the entire 4-point inverse DCT.
fn av1d_dct4(t,p,k) {
    let x=load64(p);let y=load64(p+k);let z=load64(p+2*k);let v=load64(p+3*k);
    let a=av1d_round12((x+z)*2896);let b=av1d_round12((x-z)*2896);
    let c=av1d_round12(y*1567-v*3784);let e=av1d_round12(y*3784+v*1567);
    store64(t,av1d_clamp16(a+e));store64(t+8,av1d_clamp16(b+c));
    store64(t+16,av1d_clamp16(b-c));store64(t+24,av1d_clamp16(a-e));return 1;
}
fn av1d_dct8(t,p,k) {
    av1d_dct4(t,p,k*2);
    let x=load64(p+k);let y=load64(p+5*k);let z=load64(p+3*k);let v=load64(p+7*k);
    let a=av1d_round12(x*799-v*4017);let b=av1d_round12(y*3406-z*2276);
    let c=av1d_round12(y*2276+z*3406);let e=av1d_round12(x*4017+v*799);
    let f=av1d_clamp16(a-b);let g=av1d_clamp16(e-c);
    store64(t+32,av1d_clamp16(a+b));store64(t+40,av1d_round12((g-f)*2896));
    store64(t+48,av1d_round12((g+f)*2896));store64(t+56,av1d_clamp16(e+c));
    let i=0;while i<4 {av1d_pair(t,i,7-i,0);i=i+1;}return 1;
}
// For 16/32/64, process the odd-frequency half independently at each
// scale. Each stage doubles the group size then rotates its middle half.
fn av1d_dct(d,t,p,n) {
    if n==4 {return av1d_dct4(t,p,8);}
    av1d_dct8(t,p,n);
    let start=8;
    while start<n {
        let i=0;
        while i<start {
            store64(t+8*(start+i),load64(p+8*av1d_reverse(d,n,start+i)));i=i+1;
        }
        i=0;
        while i<start/2 {
            let angle=64-32/start-(128/start)*av1d_reverse(d,start/2,i);
            av1d_rotate(d,t,start+i,2*start-1-i,angle,0);i=i+1;
        }
        let step=2;
        while step<=start/2 {
            i=0;
            while i<start/step {
                let j=0;let base=start+i*step;
                while j<step/2 {av1d_pair(t,base+j,base+step-1-j,i&1);j=j+1;}
                i=i+1;
            }
            let groups=start/(4*step);i=0;
            if groups {
                while i<groups {
                    let a=64-16/groups-(64/groups)*av1d_reverse(d,groups,i);
                    let j=0;
                    while j<step {
                        let lo=start+step/2+i*step*2+j;
                        av1d_rotate(d,t,3*start-1-lo,lo,a+64*(j>=step/2),1);j=j+1;
                    }
                    i=i+1;
                }
            }else {
                while i<start/4 {
                    av1d_rotate(d,t,2*start-1-start/4-i,start+start/4+i,32,1);i=i+1;
                }
            }
            step=step*2;
        }
        i=0;while i<start {av1d_pair(t,i,2*start-1-i,0);i=i+1;}
        start=start*2;
    }
    return 1;
}
fn av1d_adst4(t,p) {
    let x=load64(p);let y=load64(p+8);let z=load64(p+16);let v=load64(p+24);
    let a=1321*x+3803*z+2482*v;let b=2482*x-1321*z-3803*v;let c=3344*y;
    store64(t,av1d_round12(a+c));store64(t+8,av1d_round12(b+c));
    store64(t+16,av1d_round12(3344*(x-z+v)));store64(t+24,av1d_round12(a+b-c));
    return 1;
}
fn av1d_adst(d,t,p,n) {
    if n==4 {return av1d_adst4(t,p);}if n>16 {return av1d_fail(d);}
    let v=t+512;let i=0;
    while i<n {
        store64(v+8*i,load64(p+8*(n-1-i)));store64(v+8*i+8,load64(p+8*i));
        av1d_rotate(d,v,i,i+1,64-(32+64*i)/n,1);
        i=i+2;
    }
    let step=n/2;
    while step>=2 {
        i=0;
        while i<n {
            let j=0;
            while j<step {av1d_pair(v,i+j,i+step+j,0);j=j+1;}
            let base=i+step;
            if step==8 {
                av1d_rotate(d,v,8,9,56,1);av1d_rotate(d,v,10,11,24,1);
                av1d_rotate(d,v,13,12,8,1);av1d_rotate(d,v,15,14,40,1);
            }else if step==4 {
                av1d_rotate(d,v,base,base+1,48,1);av1d_rotate(d,v,base+3,base+2,16,1);
            }else {av1d_rotate(d,v,base,base+1,32,1);}
            i=i+step*2;
        }
        step=step/2;
    }
    i=0;
    while i<n {
        let value=load64(v+8*av1d_reverse(d,n,i^(i>>1)));
        if i&1 {value=-value;}store64(t+8*i,value);i=i+1;
    }
    return 1;
}
fn av1d_wht(t,p,shift) {
    let a=load64(p)>>shift;let c=load64(p+8)>>shift;
    let v=load64(p+16)>>shift;let b=load64(p+24)>>shift;
    a=a+c;v=v-b;let e=(a-v)>>1;b=e-b;c=e-c;
    store64(t,a-b);store64(t+8,b);store64(t+16,c);store64(t+24,v+c);return 1;
}
fn av1d_line(d,t,p,n,type,column) {
    if av1d_block_lossless(d) {return av1d_wht(t,p,2*(1-column));}
    let op=0; // 0 = DCT, 1 = ADST, 2 = identity
    if column {op=load8("0101101112021212"+type)-48;}
    else {op=load8("0011011112202121"+type)-48;}
    if !op {return av1d_dct(d,t,p,n);}
    if op==1 {return av1d_adst(d,t,p,n);}
    let scale=5793;if n==8 {scale=8192;}else if n==16 {scale=11586;}else if n==32 {scale=16384;}
    let i=0;
    while i<n {store64(t+8*i,av1d_round12(load64(p+8*i)*scale));i=i+1;}
    return 1;
}
fn av1d_row_shift(w,h) {
    if w==h {return vid_min(2,word_high_bit(w)-2);}
    let a=vid_min(w,h);let b=av1d_max(w,h);
    if b==2*a {return a!=4;}return 1+(a>=8);
}
fn av1d_inverse(d,dst,stride,w,h,type,eob) {
    let p=d+8192;let t=d+40960;let tmp=t+1024;
    let rect=(w==2*h || h==2*w);let shift=av1d_row_shift(w,h);
    let round=(1<<shift)>>1;let i=0;
    if eob==1 && !type && !av1d_block_lossless(d) {
        let v=load64(p);if rect {v=av1d_round12(v*2896);}
        v=(av1d_round12(v*2896)+round)>>shift;v=(av1d_round12(v*2896)+8)>>4;
        if !v {return 1;}
        while i<h {
            let j=0;
            while j<w {store8(dst+j,av1d_sat(load8(dst+j)+v));j=j+1;}
            dst=dst+stride;i=i+1;
        }
        return 1;
    }
    while i<h {
        let row=p+8*i*w;let j=0;
        if rect {
            while j<w {store64(row+8*j,av1d_round12(load64(row+8*j)*2896));j=j+1;}
        }
        if !av1d_line(d,t,row,w,type,0) {return 0;}
        j=0;while j<w {
            store64(row+8*j,av1d_clamp16((load64(t+8*j)+round)>>shift));j=j+1;
        }
        i=i+1;
    }
    let flipx=type==5 || type==6 || type==7 || type==15;
    let flipy=type==4 || type==6 || type==8 || type==14;
    let colshift=4;let colround=8;
    if av1d_block_lossless(d) {colshift=0;colround=0;}
    let x=0;
    while x<w {
        let y=0;
        while y<h {store64(tmp+8*y,load64(p+8*(y*w+x)));y=y+1;}
        if !av1d_line(d,t,tmp,h,type,1) {return 0;}
        let out=dst+x;if flipx {out=dst+w-1-x;}
        let k=stride;if flipy {out=out+(h-1)*stride;k=-stride;}
        y=0;
        while y<h {
            let r=(load64(t+8*y)+colround)>>colshift;
            if !colshift && (r< -256 || r>255) {return 0;}
            store8(out,av1d_sat(load8(out)+r));out=out+k;y=y+1;
        }
        x=x+1;
    }
    return 1;
}
