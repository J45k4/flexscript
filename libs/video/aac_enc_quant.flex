// Band quantization and reconstruction error, in binary64 MDCT units.
import "aac_enc_tables.flex";

// Band record, 4096 bytes. Offset 0 span start, 8 span bytes, 16 M/S,
// 24 centre frequency, 32 candidate count, 40 chosen trial, 48 book,
// 56 gain, 64 TNS boost, 72 weight, 80 search paths, 240 next gain,
// 248 rate lower bound and 256 up to 80 trials.
// Each 48-byte trial has the following fields.
// 0 weighted squared error, 8 minimum rate, 16 gain / first legal
// book / cheapest book / spectral bits, 24..47 packed costs of books 1..11.
fn aace_bits_for(t,book) {
    if !book {return 0;}
    let b=book-1;
    return (load64(t+24+8*(b>>2))>>((b&3)*16))&65535;
}
fn aace_costs(e,t,q,n,max,sf) {
    let lo=0;let mid=0;let hi=0;
    let end=q+n;
    if max<=2 {
        let p=q;
        while p<end {
            let key=125*load64(p)+25*load64(p+8)+5*load64(p+16)+load64(p+24)+312;
            lo=lo+load64(e+51200+8*key);p=p+32;
        }
    }
    // A band that fits the pair tables needs no escape tests.
    if max<16 {
        while q<end {
            let at=e+32768+16*((load64(q)+16)*33+load64(q+8)+16);
            mid=mid+load64(at);hi=hi+load64(at+8);q=q+16;
        }
    }
    while q<end {
        let a=load64(q);let b=load64(q+8);
        if a>=16 || a<= -16 {
            let extra=(2*word_high_bit(aace_abs(a))-3)<<32;
            hi=hi+extra+(extra<<16);a=16;
        }
        if b>=16 || b<= -16 {
            let extra=(2*word_high_bit(aace_abs(b))-3)<<32;
            hi=hi+extra+(extra<<16);b=16;
        }
        let p=e+32768+16*((a+16)*33+b+16);
        mid=mid+load64(p);hi=hi+load64(p+8);q=q+16;
    }
    store64(t+24,lo);store64(t+32,mid);store64(t+40,hi);
    if !max {store64(t+8,0);store64(t+16,0);return 0;}
    let first=1;
    if max>12 {first=11;}
    else if max>7 {first=9;}
    else if max>4 {first=7;}
    else if max>2 {first=5;}
    else if max>1 {first=3;}
    let book=first;let best=first;let bits=65535;
    if first==11 {bits=(hi>>32)&65535;book=12;}
    while book<=11 {
        let cost=aace_bits_for(t,book);
        if cost<bits {bits=cost;best=book;}
        book=book+1;
    }
    store64(t+8,aac_float(bits));
    store64(t+16,sf|(first<<8)|(best<<16)|(bits<<24));
    return bits;
}

// The nearest integer in the 3/4-power domain can round upwards just
// before the actual midpoint between two decoded values. Compare with
// that midpoint in the signal domain, including the zero-to-one step.
fn aace_quantize(e,ch,pos,n,sf,trial) {
    let p=ch+28672+pos;let end=p+n;
    let gain=load64(e+57344+16*sf);let inv=load64(e+57352+16*sf);
    let error=0;let max=0;
    while p<end {
        let x=load64(p);let mag=x&0x7fffffffffffffff;
        let y=aac_mul(load64(p+8192),inv);
        let q=aac_add(0x4330000000000000,y)-0x4330000000000000;
        if q>8191 {return -1;}
        let rq=0;
        if q {
            let table=e+139264+8*q;
            rq=aac_mul(load64(table),gain);
            let lower=aac_mul(load64(table-8),gain);
            if aac_add(mag,mag)<aac_add(lower,rq) {q=q-1;rq=lower;}
        }
        let d=aac_sub(mag,rq);error=aac_add(error,aac_mul(d,d));
        if q>max {max=q;}
        let sign=x>>63;
        store64(p+16384,(q^sign)-sign);p=p+8;
    }
    if trial {store64(trial,error);}
    return max;
}

// A mild masking slope over the band power and extra sensitivity in
// the midrange. M/S quantization noise reaches both output channels.
fn aace_weight(e,b,energy,peak) {
    let freq=load64(b+24);let ms=load64(b+16);
    let mean=aac_div(energy,aac_float(load64(b+8)>>3));
    let power=(mean>>52)-1023+ms;
    let q=(32-power)/2;
    if q< -8 {q= -8;}if q>12 {q=12;}
    if freq>=24000 {q=q-28;}
    else if freq>=22000 {q=q-5;}
    else if freq>=19000 {q=q-4;}
    else if freq>=15500 {q=q-3;}
    else if freq>=12000 {q=q-2;}
    else if freq>=750 && freq<=5500 {q=q+1;}
    if freq>=15500 && load64(e+16)<2*load64(e)*load64(e+8) {q=q-3;}
    if aac_mul(peak,peak)>aac_mul(energy,0x3fe0000000000000) {q=q+1;}
    return aac_power(q+4*ms+load64(b+64));
}

// Start with a zero trial and the first quarter-octave gain just above
// the zero threshold. The legal 13-bit magnitudes span under 75 steps.
fn aace_prepare_band(e,ch,b) {
    let pos=load64(b);let n=load64(b+8);let x=ch+28672+pos;
    let energy=0;let peak=0;let i=0;
    while i<n {
        let v=load64(x+i)&0x7fffffffffffffff;
        store64(x+8192+i,aace_power34(v));
        energy=aac_add(energy,aac_mul(v,v));
        if v>peak {peak=v;}
        i=i+8;
    }
    let weight=aace_weight(e,b,energy,peak);
    let q=ch+45056+pos;let t=b+256;
    bytes_fill(q,0,n);aace_costs(e,t,q,n,0,0);
    store64(t,aac_mul(energy,weight));
    let sf= -1;
    if peak>0x3ff0000000000000 {sf=106+((peak-0x3ff0000000000000)>>50);}
    // A gain greater than twice the peak reconstructs every line as
    // zero. The zero trial already covers those gains. Keep exact ties.
    let twice=aac_add(peak,peak);
    while sf>=0 && load64(e+57344+16*sf)>twice {sf=sf-1;}
    store64(b+32,1);store64(b+72,weight);store64(b+240,sf);store64(b+248,0);
    return 0;
}

// Once a magnitude exceeds 12, all finer trials require book 11.
// Sign counts and escape widths are monotone. Even with zero distortion
// a trial whose lower bound exceeds the search margin cannot be selected.
// Resume at the next gain if a smaller lambda needs more candidates.
fn aace_expand(e,ch,b,lambda,best,margin,costs) {
    let sf=load64(b+240);let bound=load64(b+248);let count=load64(b+32);
    if sf<0 || aac_mul(lambda,bound)>aac_add(best,margin) {return best;}
    let pos=load64(b);let n=load64(b+8);let floor=aac_float(n>>3);
    while sf>=0 && count<80 && aac_mul(lambda,bound)<=aac_add(best,margin) {
        let t=b+256+48*count;let max=aace_quantize(e,ch,pos,n,sf,t);
        if max<0 {sf=0;}
        else if max {
            let error=load64(t);
            store64(t,aac_mul(error,load64(b+72)));
            aace_costs(e,t,ch+45056+pos,n,max,sf);count=count+1;
            if max>12 {bound=aac_float(load64(t+40)>>48);}
            let cost=aac_add(load64(t),aac_mul(lambda,load64(t+8)));
            store64(costs,cost);costs=costs+8;
            if cost<best {best=cost;}
            if error<floor {sf=0;}
        }
        sf=sf-1;
    }
    store64(b+32,count);store64(b+240,sf);store64(b+248,bound);
    return best;
}
