// Individual channel stream. Channel storage (byte offsets):
// 0 sequence, 8 shape, 16 max_sfb, 24 band count, 32 offsets,
// 40 group count, 48 group lengths (8 bytes), 56 previous shape,
// 64 codebooks (120 bytes), 192 band gains, 1152 pulse count/positions/
// amplitudes, 1224 TNS count, 1280 TNS filters, 2304 coefficient scratch,
// 4096 spectrum (integer, then binary64), 12288 overlap (1024 binary64).
import "../../lib/bytes.flex";
import "aac_bits.flex";
import "aac_tables.flex";
import "aac_math.flex";
import "aac_tns.flex";

fn aac_info(b,ch) {
    if aac_bit(b) {return 0;}
    let seq=aac_bits(b,2);store64(ch,seq);store64(ch+8,aac_bit(b));
    let groups=1;let max=0;let bands=load64(b+64);let offsets=b+256;
    store8(ch+48,1);
    if seq==2 {
        max=aac_bits(b,4);bands=load64(b+72);offsets=b+672;
        let i=1;
        while i<8 {
            if aac_bit(b) {
                let p=ch+47+groups;store8(p,load8(p)+1);
            }else {
                store8(ch+48+groups,1);groups=groups+1;
            }
            i=i+1;
        }
    }else {
        max=aac_bits(b,6);
        if aac_bit(b) {return 0;} // prediction is not part of AAC-LC
    }
    if max>bands || aac_error(b) {return 0;}
    store64(ch+16,max);store64(ch+24,bands);
    store64(ch+32,offsets);store64(ch+40,groups);
    return 1;
}

// A section cannot span more than one window group. A full-size
// increment is followed by another increment, possibly zero.
fn aac_sections(b,ch,intensity) {
    let width=5;if load64(ch)==2 {width=3;}
    let escape=(1<<width)-1;
    let group=0;let max=load64(ch+16);
    while group<load64(ch+40) {
        let i=0;
        while i<max {
            let book=aac_bits(b,4);
            if book==12 || (book>=14 && !intensity) {return 0;}
            let length=0;let add=escape;
            while add==escape {
                add=aac_bits(b,width);length=length+add;
                if length>max-i || aac_error(b) {return 0;}
            }
            if !length {return 0;}
            bytes_fill(ch+64+group*max+i,book,length);
            i=i+length;
        }
        group=group+1;
    }
    return 1;
}

// The three differential streams (regular gains, noise energy,
// intensity position) have independent accumulators across groups.
fn aac_scalefactors(b,ch,gain) {
    let noise=gain-90;let first=1;let pos=0;
    let count=load64(ch+16)*load64(ch+40);let i=0;
    while i<count {
        let book=load8(ch+64+i);let scale=0;
        if book==13 {
            if first {noise=noise+aac_bits(b,9)-256;first=0;}
            else {noise=noise+aac_huff(b,0)-60;}
            let q=noise;if q< -100 {q= -100;}if q>155 {q=155;}
            scale=aac_power(q);
        }else if book>=14 {
            pos=pos+aac_huff(b,0)-60;
            let q=pos;if q< -155 {q= -155;}if q>100 {q=100;}
            scale=aac_power(0-q);
        }else if book {
            gain=gain+aac_huff(b,0)-60;
            if gain<0 || gain>255 {return 0;}
            scale=aac_power(gain-100);
        }
        if aac_error(b) {return 0;}
        store64(ch+192+8*i,scale);i=i+1;
    }
    return 1;
}

fn aac_pulses(b,ch) {
    if load64(ch)==2 {return 0;}
    let n=1+aac_bits(b,2);let band=aac_bits(b,6);
    if band>=load64(ch+24) {return 0;}
    let pos=load64(load64(ch+32)+8*band);let i=0;
    while i<n {
        pos=pos+aac_bits(b,5);
        // Outside max_sfb there is no scalefactor to dequantize a pulse.
        if pos>=load64(load64(ch+32)+8*load64(ch+16)) {return 0;}
        store64(ch+1160+8*i,pos);store64(ch+1192+8*i,aac_bits(b,4));
        i=i+1;
    }
    store64(ch+1152,n);return !aac_error(b);
}

// The packet orders grouped windows by band, then by window. Scatter
// directly into window order so prediction and the IMDCT see contiguous data.
fn aac_spectrum(b,ch) {
    let offsets=load64(ch+32);let data=ch+4096;bytes_fill(data,0,8192);
    let group=0;let base=0;let index=0;
    while group<load64(ch+40) {
        let length=load8(ch+48+group);let band=0;
        while band<load64(ch+16) {
            let book=load8(ch+64+index);
            if book>0 && book<=11 {
                let lo=load64(offsets+8*band);let hi=load64(offsets+8*band+8);
                let w=0;
                while w<length {
                    let p=data+1024*(base+w);
                    if !aac_coefficients(b,book,p+8*lo,p+8*hi) {return 0;}
                    w=w+1;
                }
            }
            band=band+1;index=index+1;
        }
        base=base+length;group=group+1;
    }
    let i=0;
    while i<load64(ch+1152) {
        let p=data+8*load64(ch+1160+i*8);let v=load64(p);let amp=load64(ch+1192+i*8);
        if v>0 {v=v+amp;}else {v=v-amp;}
        if v< -8191 || v>8191 {return 0;}
        store64(p,v);i=i+1;
    }
    return !aac_error(b);
}

fn aac_ics(b,ch,common,intensity) {
    let gain=aac_bits(b,8);
    if !common && !aac_info(b,ch) {return 0;}
    if !aac_sections(b,ch,intensity) || !aac_scalefactors(b,ch,gain) {return 0;}
    store64(ch+1152,0);store64(ch+1224,0);
    if aac_bit(b) && !aac_pulses(b,ch) {return 0;}
    if aac_bit(b) && !aac_tns_parse(b,ch) {return 0;}
    if aac_bit(b) || aac_error(b) {return 0;} // gain control needs SSR
    return aac_spectrum(b,ch);
}

// Perceptual noise substitution uses a deterministic signed 32-bit LCG.
// Normalize each window's band to the transmitted energy independently.
fn aac_noise(b,start,end,scale) {
    let seed=load64(b+56);let sum=0;let p=start;
    while p<end {
        seed=(1664525*seed+1013904223)&0xffffffff;
        let value=aac_float((seed<<32)>>32);
        store64(p,value);sum=aac_add(sum,aac_mul(value,value));p=p+8;
    }
    store64(b+56,seed);
    let gain=aac_div(scale,aac_sqrt(sum));p=start;
    while p<end {
        store64(p,aac_mul(load64(p),gain));p=p+8;
    }
    return 0;
}

fn aac_dequantize(b,ch) {
    let offsets=load64(ch+32);let group=0;let base=0;let index=0;
    while group<load64(ch+40) {
        let length=load8(ch+48+group);let band=0;
        while band<load64(ch+16) {
            let book=load8(ch+64+index);let gain=load64(ch+192+8*index);
            let lo=load64(offsets+8*band);let hi=load64(offsets+8*band+8);
            let w=0;
            while w<length {
                let data=ch+4096+1024*(base+w);let p=data+8*lo;let end=data+8*hi;
                if book==13 {aac_noise(b,p,end,gain);}
                else if book && book<=11 {
                    while p<end {
                        let x=load64(p);
                        if x {store64(p,aac_mul(gain,aac_invq(b,x)));}
                        p=p+8;
                    }
                }else {bytes_fill(p,0,end-p);}
                w=w+1;
            }
            band=band+1;index=index+1;
        }
        base=base+length;group=group+1;
    }
    return 0;
}
