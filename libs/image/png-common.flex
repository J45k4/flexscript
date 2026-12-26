import "core.flex";

// Each operation owns its tables. PNG uses the reflected IEEE CRC for chunks
// and zlib's Adler-32 over the filtered scanlines, including the filter bytes.
fn im_png_crc_table(table) {
    let i=0;
    while i<256 {
        let value=i;let j=0;
        while j<8 {
            if value&1 {value=(value>>1)^0xedb88320;}else {value=value>>1;}
            j=j+1;
        }
        bytes_store32(table+i*4,value);i=i+1;
    }
    return table;
}

fn im_png_crc(table,p,n) {
    let end=p+n;let crc=0xffffffff;
    while p<end {
        crc=(crc>>8)^bytes_load32(table+((crc^load8(p))&255)*4);p=p+1;
    }
    return crc^0xffffffff;
}

fn im_png_adler(p,n) {
    let a=1;let b=0;let end=p+n;
    while p<end {
        // Even a full block of 255s stays well within a signed 64-bit word.
        let stop=p+65536;if stop>end {stop=end;}
        while p<=stop-4 {
            a=a+load8(p);b=b+a;
            a=a+load8(p+1);b=b+a;
            a=a+load8(p+2);b=b+a;
            a=a+load8(p+3);b=b+a;p=p+4;
        }
        while p<stop {a=a+load8(p);b=b+a;p=p+1;}
        a=a%65521;b=b%65521;
    }
    return (b<<16)|a;
}

fn im_png_paeth(left,up,corner) {
    let a=up-corner;let b=left-corner;let c=a+b;
    if a<0 {a=-a;}if b<0 {b=-b;}if c<0 {c=-c;}
    if a<=b && a<=c {return left;}
    if b<=c {return up;}
    return corner;
}

// RFC 1951 transmits canonical Huffman codes high bit first, within a stream
// of low-bit-first data. All code lengths are at most 15.
fn im_png_reverse(code,length) {
    let reversed=0;
    while length {reversed=(reversed<<1)|(code&1);code=code>>1;length=length-1;}
    return reversed;
}

fn im_png_fixed_lengths(lens) {
    bytes_fill(lens,8,144);bytes_fill(lens+144,9,112);
    bytes_fill(lens+256,7,24);bytes_fill(lens+280,8,8);
    bytes_fill(lens+288,5,32);return 0;
}

// Permutation for the code-length alphabet, starting with 16,17,18,0,8,7,9.
fn im_png_cl_order(i) {
    if i<3 {return 16+i;}if i==3 {return 0;}
    if i&1 {return 9-(i>>1);}return 6+(i>>1);
}

// Return the maximum length (at least one), and leave the first canonical
// code of each length in next[16]. An incomplete tree is valid only for a
// single one-bit literal/distance code or an unused distance alphabet.
fn im_png_canonical(next,lens,n,alphabet) {
    bytes_fill(next,0,128);
    let i=0;let max=0;
    while i<n {
        let length=load8(lens+i);
        if length>15 {return 0;}
        if length {
            let slot=next+length*8;store64(slot,load64(slot)+1);
            if length>max {max=length;}
        }
        i=i+1;
    }
    if !max {if alphabet==2 {return 1;}return 0;}
    let code=0;i=1;
    while i<=max {
        let slot=next+i*8;let count=load64(slot);
        code=code<<1;store64(slot,code);code=code+count;
        if code>(1<<i) {return 0;}
        i=i+1;
    }
    if code!=(1<<max) && (max!=1 || !alphabet) {return 0;}
    return max;
}
