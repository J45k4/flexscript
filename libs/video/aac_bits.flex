// One raw_data_block per packet. Do not rely on readable padding after it.
// The first four words of the decoder hold source, next bit, limit and error.
fn aac_reader(b,p,n) {
    store64(b,p);store64(b+8,0);store64(b+16,n*8);store64(b+24,0);
    return 0;
}
fn aac_error(b) {return load64(b+24);}
fn aac_fail(b) {store64(b+24,1);return 0;}
fn aac_left(b) {return load64(b+16)-load64(b+8);}
fn aac_skip(b,n) {
    if n<0 || n>aac_left(b) {return aac_fail(b);}
    store64(b+8,load64(b+8)+n);return 1;
}
fn aac_bits(b,n) {
    let i=load64(b+8);
    if n<1 || n>24 || n>load64(b+16)-i {return aac_fail(b);}
    store64(b+8,i+n);
    let p=load64(b)+(i>>3);
    let x=load8(p);let avail=8-(i&7);
    while avail<n {
        p=p+1;x=(x<<8)|load8(p);avail=avail+8;
    }
    return (x>>(avail-n))&((1<<n)-1);
}
fn aac_bit(b) {
    let i=load64(b+8);
    if i>=load64(b+16) {return aac_fail(b);}
    store64(b+8,i+1);
    return (load8(load64(b)+(i>>3))>>(7-(i&7)))&1;
}

// A prefix remaining after subtraction of a row's count continues in
// the following row. The longest code in the scalefactor book is 19 bits.
fn aac_huff(b,book) {
    let t=b+1024+2560*book;let start=t+32;
    let pos=load64(b+8);let limit=load64(b+16);let p=load64(b);
    let code=0;let len=1;
    while len<=19 && pos<limit {
        code=2*code+((load8(p+(pos>>3))>>(7-(pos&7)))&1);
        pos=pos+1;
        let count=load8(t+len);
        if code<count {
            store64(b+8,pos);
            return load64(start+8*code);
        }
        code=code-count;start=start+count*8;len=len+1;
    }
    return aac_fail(b);
}

fn aac_escape(b) {
    let width=4;
    while aac_bit(b) {
        width=width+1;
        if width>12 {return aac_fail(b);}
    }
    return (1<<width)+aac_bits(b,width);
}

// Decode a whole band in one window. Widths are multiples of four.
// Unsigned tuples transmit all signs before the codebook 11 escapes.
fn aac_coefficients(b,book,out,end) {
    let size=2;let radix=3;let bias=0;
    if book<=4 {size=4;if book<=2 {bias=1;}}
    else if book<=6 {radix=9;bias=4;}
    else if book<=8 {radix=8;}
    else if book<=10 {radix=13;}
    else {radix=17;}
    while out<end {
        let v=aac_huff(b,book);
        let i=size;
        while i {
            i=i-1;store64(out+8*i,v%radix-bias);v=v/radix;
        }
        if !bias {
            while i<size {
                let p=out+8*i;let x=load64(p);
                if x && aac_bit(b) {store64(p,0-x);}
                i=i+1;
            }
        }
        if book==11 {
            i=0;
            while i<2 {
                let p=out+8*i;let x=load64(p);
                if x==16 || x== -16 {store64(p,(x/16)*aac_escape(b));}
                i=i+1;
            }
        }
        if aac_error(b) {return 0;}
        out=out+8*size;
    }
    return 1;
}
