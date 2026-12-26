// Entropy bytes are MSB first. A stuffed FF 00 contributes one byte, while
// any other FF stays at the cursor for the restart or marker parser. Never
// synthesize bits on an early marker, even for the prefix-table lookahead.
fn jpeg_refill(d) {
    let p=load64(d);let end=load64(d+8);
    let bits=load64(d+16);let n=load64(d+24);let stop=0;
    while n<=48 && p<end && !stop {
        let b=load8(p);
        if b==255 {
            if end-p<2 || load8(p+1)!=0 {stop=1;}
            else {p=p+1;}
        }
        if !stop {bits=(bits<<8)|b;n=n+8;p=p+1;}
    }
    store64(d,p);store64(d+16,bits);store64(d+24,n);
    return n;
}
fn jpeg_bits(d,k) {
    let n=load64(d+24);
    if n<k {
        n=jpeg_refill(d);
        if n<k {store64(d+32,1);return 0;}
    }
    store64(d+24,n-k);
    return (load64(d+16)>>(n-k))&((1<<k)-1);
}
fn jpeg_symbol(d,t) {
    let n=load64(d+24);
    if n<16 {n=jpeg_refill(d);}
    let bits=load64(d+16);let len=1;
    if n>=8 {
        let fast=load64(t+512+((bits>>(n-8))&255)*8);
        if fast {store64(d+24,n-(fast>>8));return fast&255;}
        len=9;
    }
    while len<=16 && len<=n {
        let code=(bits>>(n-len))&((1<<len)-1);
        if code<load64(t+len*8) {
            store64(d+24,n-len);
            return load8(load64(t+128+len*8)+code);
        }
        len=len+1;
    }
    return -1;
}
fn jpeg_signed(d,k) {
    let v=jpeg_bits(d,k);
    if v<(1<<(k-1)) {return v+1-(1<<k);}
    return v;
}
fn jpeg_dc(d,t) {
    let size=jpeg_symbol(d,load64(t+80));
    if size<0 || size>11 {store64(d+32,1);return 0;}
    let dc=load64(t+96);
    if size {dc=dc+jpeg_signed(d,size);}
    if dc< -32768 || dc>32767 {store64(d+32,1);return 0;}
    store64(t+96,dc);
    return dc;
}
fn jpeg_sequential(d,t,out) {
    let block=d+320;let q=t+192;let ac=load64(t+88);
    let dc=jpeg_dc(d,t)*load64(q);
    if load64(d+32) {return 0;}
    let symbol=jpeg_symbol(d,ac);
    if !symbol {
        if out {jpeg_dc_block(dc,out,load64(t+48)*8);}
        return 1;
    }
    store64(block,dc);bytes_fill(block+8,0,504);
    let k=1;
    while symbol {
        if symbol<0 {return 0;}
        if symbol==240 {
            if k>48 {return 0;}
            k=k+16;
        }else {
            let size=symbol&15;k=k+(symbol>>4);
            if !size || size>10 || k>=64 {return 0;}
            let value=jpeg_signed(d,size)*load64(q+k*8);
            store64(block+load8(d+256+k)*8,value);
            k=k+1;
        }
        symbol=0;
        if k<64 {symbol=jpeg_symbol(d,ac);}
    }
    if out {jpeg_idct(block,out,load64(t+48)*8);}
    return !load64(d+32);
}

// Progressive blocks stay in spectral (zigzag) order between scans. Use
// two bytes per coefficient so the full frame need not hold 64-bit words.
fn jpeg_coeff(p) {return (im_le16(p)^32768)-32768;}
fn jpeg_put_coeff(p,v) {store8(p,v);store8(p+1,v>>8);return 0;}
fn jpeg_first_ac(d,t,block) {
    let k=load64(d+168);let se=load64(d+176);let al=load64(d+192);
    while k<=se {
        let symbol=jpeg_symbol(d,load64(t+88));
        if symbol<0 {return 0;}
        let skip=symbol>>4;let size=symbol&15;
        if size {
            k=k+skip;
            if k>se || size>10 {return 0;}
            let value=jpeg_signed(d,size)<<al;
            if value< -32768 || value>32767 {return 0;}
            jpeg_put_coeff(block+k*2,value);
            store64(t+104,load64(t+104)|(1<<k));
            k=k+1;
        }else if skip==15 {
            k=k+16;
            if k>se+1 {return 0;}
        }else {
            store64(d+48,(1<<skip)+jpeg_bits(d,skip)-1);
            return !load64(d+32);
        }
    }
    return !load64(d+32);
}
fn jpeg_adjust(d,p,value,bit) {
    if jpeg_bits(d,1) {
        if value<0 {value=value-bit;}else {value=value+bit;}
        if value< -32768 || value>32767 {store64(d+32,1);}
        jpeg_put_coeff(p,value);
    }
    return 0;
}
fn jpeg_refine_ac(d,t,block) {
    let eob=load64(d+48);let bit=1<<load64(d+192);
    let p=block+load64(d+168)*2;let end=block+(load64(d+176)+1)*2;
    while p<end && !eob {
        let symbol=jpeg_symbol(d,load64(t+88));
        if symbol<0 || (symbol&15)>1 {return 0;}
        let skip=symbol>>4;
        if !(symbol&1) && skip<15 {
            eob=(1<<skip)+jpeg_bits(d,skip);
        }else {
            // Count only zero coefficients. Earlier nonzero entries have a
            // correction bit each, even under a ZRL or an end-of-band run.
            let insert=0;
            if symbol&1 {
                insert=bit;
                if !jpeg_bits(d,1) {insert=-bit;}
            }
            while skip>=0 {
                if p>=end {return 0;}
                let old=jpeg_coeff(p);
                if old {jpeg_adjust(d,p,old,bit);}
                else {
                    if !skip && insert {
                        jpeg_put_coeff(p,insert);
                        store64(t+104,load64(t+104)|(1<<((p-block)>>1)));
                    }
                    skip=skip-1;
                }
                p=p+2;
            }
        }
    }
    if eob {
        while p<end {
            let old=jpeg_coeff(p);
            if old {jpeg_adjust(d,p,old,bit);}
            p=p+2;
        }
        store64(d+48,eob-1);
    }
    return !load64(d+32);
}
fn jpeg_block(d,t,x,y) {
    // Interleaved MCUs at the right/bottom edge can contain dummy units.
    // Consume those, including their DC differences, without storing them.
    let cols=load64(t+48);let visible=x<cols && y<load64(t+56);
    let block=0;
    if !load64(d+96) {
        if visible {block=load64(t+64)+y*cols*64+x*8;}
        return jpeg_sequential(d,t,block);
    }
    if visible {block=load64(t+64)+(y*cols+x)*128;}
    if !load64(d+168) {
        let al=load64(d+192);
        if !load64(d+184) {
            let dc=jpeg_dc(d,t)<<al;
            if dc< -32768 || dc>32767 {return 0;}
            if block {jpeg_put_coeff(block,dc);}
        }else if jpeg_bits(d,1) && block {
            jpeg_put_coeff(block,jpeg_coeff(block)|(1<<al));
        }
        return !load64(d+32);
    }
    if !block {return 0;}
    if !load64(d+184) {return jpeg_first_ac(d,t,block);}
    return jpeg_refine_ac(d,t,block);
}
fn jpeg_interleaved(d,x,y) {
    let i=0;
    while i<load64(d+160) {
        let t=load64(d+128+i*8);let h=load64(t+8);let v=load64(t+16);
        let j=0;
        while j<v {
            let k=0;
            while k<h {
                if !jpeg_block(d,t,x*h+k,y*v+j) {return 0;}
                k=k+1;
            }
            j=j+1;
        }
        i=i+1;
    }
    return 1;
}
fn jpeg_scan_data(d,skip_runs) {
    let count=load64(d+160);let first=load64(d+128);
    let cols=load64(first+48);let rows=load64(first+56);
    if count>1 {
        let w=load64(d+72)*8;let h=load64(d+80)*8;
        cols=(load64(d+56)+w-1)/w;rows=(load64(d+64)+h-1)/h;
    }
    let interval=load64(d+40);let left=interval;let restart=0;
    store64(d+24,0);store64(d+48,0);
    let y=0;
    while y<rows {
        let x=0;
        while x<cols {
            if interval && !left {
                if load64(d+24)>7 || load64(d+48) || jpeg_marker(d)!=0xd0+restart {return 0;}
                restart=(restart+1)&7;left=interval;
                store64(d+24,0);
                let i=0;
                while i<count {store64(load64(d+128+i*8)+96,0);i=i+1;}
            }
            if count==1 {
                if !jpeg_block(d,first,x,y) {return 0;}
                // A first AC pass, or a band with no previously nonzero
                // coefficients, has no correction bits within an EOB run.
                // Advance whole runs without walking every empty block.
                if skip_runs && load64(d+48) {
                    let run=load64(d+48);
                    if interval && run>=left {return 0;}
                    y=y+(x+run)/cols;x=(x+run)%cols;
                    if y>=rows {return 0;}
                    store64(d+48,0);left=left-run;
                }
            }else if !jpeg_interleaved(d,x,y) {return 0;}
            x=x+1;left=left-1;
        }
        y=y+1;
    }
    return load64(d+24)<=7 && !load64(d+48) && !load64(d+32);
}
