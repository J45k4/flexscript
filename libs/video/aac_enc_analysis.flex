// One hop of overlap. Both channels of a pair share the window sequence.
import "aac_enc_tables.flex";
import "aac_enc_tns.flex";

// Each 64-sample block is compared with a decaying high-pass energy
// envelope. Keep separate flags for the two sides of the short-window
// transition. Bit 2 marks a burst concentrated into one interval. Strong
// attacks in either channel can request short blocks.
fn aace_input(ch,pcm,stride) {
    let dst=ch+4096;
    bytes_copy(dst,dst+8192,8192);
    let prev=load64(ch);let older=load64(ch+8);let env=load64(ch+16);
    let i=0;let attack=0;let sum=0;let peak=0;
    while i<1024 {
        let energy=0;let end=i+64;
        while i<end {
            let x=((load8(pcm)|(load8(pcm+1)<<8))<<48)>>48;
            store64(dst+8192+8*i,aac_float(x));
            let hp=x-2*prev+older;energy=energy+hp*hp;
            older=prev;prev=x;pcm=pcm+stride;i=i+1;
        }
        if energy>12*env+262144 {
            if i<=448 {attack=attack|1;}else {attack=attack|2;}
        }
        sum=sum+energy;if peak<energy {peak=energy;}
        env=(5*env+3*energy)/8;
        if energy>env {env=energy;}
    }
    store64(ch,prev);store64(ch+8,older);store64(ch+16,env);
    if attack && peak*3>sum {attack=attack|4;}
    return attack;
}

fn aace_sequence(e,attack) {
    // Long (0) -> start (1) -> short (2) -> stop (3). Late attacks
    // need short coverage in the next hop, as do repeated early ones.
    let last=load64(e+56);let seq=0;
    if last==1 {seq=2;}
    else if last==2 {
        seq=3;
        if attack || load64(e+104) {seq=2;}
    }else if (attack&2) || (attack&load64(e+112)&1) {seq=1;}
    store64(e+200,(load64(e+112)|attack)&4);
    store64(e+56,seq);store64(e+104,attack&2);store64(e+112,attack);
    store64(e+80,load64(e+64+8*(seq==2)));
    return seq;
}

// Transpose the signed reflections of aac_window. One pair of folded
// PCM values maps onto each half of a DCT-IV. That routine includes
// 1/N from synthesis, so analysis must multiply its result by 2*N.
fn aace_mdct(e,x,pcm,n,seq,prev) {
    let plan=e+65536;if n==128 {plan=e+98304;}
    let left=plan+8*n*prev;let right=plan+8*n;
    let i=0;
    while i<n/2 {
        let j=n-1-i;
        let a=load64(left+8*i);let b=load64(left+8*j);
        let c=load64(right+8*i);let d=load64(right+8*j);
        if seq==3 {
            a=aac_transition(e+99328,i);b=aac_transition(e+99328,j);
        }
        if seq==1 {
            c=aac_transition(e+99328,i);d=aac_transition(e+99328,j);
        }
        let l=aac_sub(aac_mul(a,load64(pcm+8*i)),aac_mul(b,load64(pcm+8*j)));
        let r=aac_add(aac_mul(c,load64(pcm+8*(n+j))),aac_mul(d,load64(pcm+8*(n+i))));
        store64(x+4*n+8*i,l);store64(x+4*n-8-8*i,aac_neg(r));
        i=i+1;
    }
    aac_dct(plan,e+102400,x,n);
    let norm=aac_float(2*n);i=0;
    while i<8*n {store64(x+i,aac_mul(load64(x+i),norm));i=i+8;}
    return 0;
}
fn aace_transform(e,ch,seq) {
    let x=ch+20480;let pcm=ch+4096;
    if seq==2 {
        let w=0;
        while w<8 {
            aace_mdct(e,x+1024*w,pcm+3584+1024*w,128,seq,1);w=w+1;
        }
    }else {aace_mdct(e,x,pcm,1024,seq,load64(e+176));}
    return 0;
}

// Adjacent short windows of similar energy share band gains. Keep a
// large rise or fall in its own group to isolate the transient.
fn aace_groups(e) {
    let groups=1;let mask=0;store8(e+192,1);
    if load64(e+56)==2 {
        let w=0;let prev=0;
        while w<8 {
            let energy=0x40f0000000000000;let c=0;
            while c<load64(e+8) {
                let p=aace_channel(e,c)+20480+1024*w;
                let end=p+1024;
                while p<end {
                    let v=load64(p);energy=aac_add(energy,aac_mul(v,v));p=p+8;
                }
                c=c+1;
            }
            if w {
                let g=e+191+groups;mask=2*mask;
                if load8(g)<4 && energy<prev+(2<<52) && prev<energy+(2<<52) {
                    mask=mask+1;store8(g,load8(g)+1);
                }else {groups=groups+1;store8(g+1,1);}
            }
            prev=energy;w=w+1;
        }
    }
    store64(e+88,groups);store64(e+96,mask);return 0;
}

// Compare the geometric mean of the two band energies before and after
// an orthonormal rotation. Code (L+R)/2 and (L-R)/2 when worthwhile.
fn aace_ms(l,r,n) {
    let el=0;let er=0;let em=0;let es=0;let i=0;
    while i<n {
        let a=load64(l+i);let b=load64(r+i);
        let m=aac_add(a,b);let s=aac_sub(a,b);
        el=aac_add(el,aac_mul(a,a));er=aac_add(er,aac_mul(b,b));
        em=aac_add(em,aac_mul(m,m));es=aac_add(es,aac_mul(s,s));i=i+8;
    }
    // At N lines per band, require roughly one bit of savings for the
    // M/S mask. Approximate 4 * 2^(-2/N) by 4 - 5/N, with n in bytes.
    let threshold=aac_sub(0x4010000000000000,aac_div(0x4044000000000000,aac_float(n)));
    if aac_mul(em,es)>=aac_mul(threshold,aac_mul(el,er)) {return 0;}
    i=0;
    while i<n {
        let a=load64(l+i);let b=load64(r+i);
        store64(l+i,aac_mul(aac_add(a,b),0x3fe0000000000000));
        store64(r+i,aac_mul(aac_sub(a,b),0x3fe0000000000000));
        i=i+8;
    }
    return 1;
}

// Put each group in on-wire order (band, window, line). The resulting
// contiguous spans are also the units of rate/distortion optimization.
fn aace_gather(e) {
    let short=load64(e+56)==2;
    let offsets=e+256+416*short;
    let pos=0;let g=0;let base=0;let i=0;
    while g<load64(e+88) {
        let count=load8(e+192+g);let band=0;
        while band<load64(e+80) {
            let lo=load64(offsets+8*band);let hi=load64(offsets+8*band+8);
            let width=8*(hi-lo);let size=width*count;let c=0;
            while c<load64(e+8) {
                let ch=aace_channel(e,c);let b=aace_band(e,c,i);
                store64(b,pos);store64(b+8,size);
                let w=0;
                while w<count {
                    bytes_copy(ch+28672+pos+w*width,ch+20480+1024*(base+w)+8*lo,width);
                    w=w+1;
                }
                c=c+1;
            }
            let ms=0;
            if load64(e+8)==2 {
                ms=aace_ms(aace_channel(e,0)+28672+pos,aace_channel(e,1)+28672+pos,size);
            }
            let freq=(lo+hi)*load64(e)/(4096>>(short*3));
            let boost=aace_tns_weight(e,0,band);
            let right=0;
            if load64(e+8)==2 {right=aace_tns_weight(e,1,band);}
            if ms && right>boost {boost=right;}
            c=0;
            while c<load64(e+8) {
                let b=aace_band(e,c,i);store64(b+16,ms);store64(b+24,freq);
                if c && !ms {boost=right;}
                store64(b+64,boost);c=c+1;
            }
            pos=pos+size;i=i+1;band=band+1;
        }
        base=base+count;g=g+1;
    }
    return 0;
}
