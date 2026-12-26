import "png-common.flex";

// Up to nine bits index the first table. Only prefixes that need more bits
// spill into the full 15-bit table. Complete trees overwrite every reachable
// entry, so rebuilding a small tree never clears 32K unused slots.
fn im_png_decode_tree(table,lens,n,alphabet,next) {
    let max=im_png_canonical(next,lens,n,alphabet);if !max {return 0;}
    if max==1 {store64(table,0);}
    let size=1<<max;if size>512 {size=512;}
    let i=0;
    while i<n {
        let length=load8(lens+i);
        if length {
            let slot=next+length*8;let code=load64(slot);store64(slot,code+1);
            let at=im_png_reverse(code,length);let step=1<<length;
            let entry=(i<<4)|length;
            if length<=9 {
                while at<size {bytes_store32(table+at*4,entry);at=at+step;}
            }else {
                bytes_store32(table+(at&511)*4,65535);
                while at<32768 {bytes_store32(table+2048+at*4,entry);at=at+step;}
            }
        }
        i=i+1;
    }
    return size-1;
}

// The four trailing Adler bytes are readable lookahead for a 32-bit load at
// any position in the DEFLATE payload. The bit limit excludes them. Every
// consumed code, including its extra bits, must end within that limit.
fn im_png_dynamic(src,bit,limit,work,lit,dist) {
    if bit+14>limit {return -1;}
    let bits=bytes_load32(src+(bit>>3))>>(bit&7);bit=bit+14;
    let nl=257+(bits&31);let nd=1+((bits>>5)&31);let nc=4+((bits>>10)&15);
    if nl>286 || nd>30 || bit+3*nc>limit {return -1;}
    let next=work+32;let lens=work+160;let cl=work+480;
    bytes_fill(lens,0,19);
    let i=0;
    while i<nc {
        let length=(im_le16(src+(bit>>3))>>(bit&7))&7;
        store8(lens+im_png_cl_order(i),length);bit=bit+3;i=i+1;
    }
    let mask=im_png_decode_tree(cl,lens,19,0,next);if !mask {return -1;}
    i=0;
    while i<nl+nd {
        if bit>=limit {return -1;}
        bits=bytes_load32(src+(bit>>3))>>(bit&7);
        let entry=bytes_load32(cl+(bits&mask)*4);
        let length=entry&15;bit=bit+length;bits=bits>>length;
        let value=entry>>4;let count=1;
        if value==16 {
            if !i {return -1;}
            value=load8(lens+i-1);count=3+(bits&3);bit=bit+2;
        }else if value==17 {value=0;count=3+(bits&7);bit=bit+3;}
        else if value==18 {value=0;count=11+(bits&127);bit=bit+7;}
        if bit>limit || count>nl+nd-i {return -1;}
        bytes_fill(lens+i,value,count);i=i+count;
    }
    if !load8(lens+256) {return -1;}
    let lm=im_png_decode_tree(lit,lens,nl,1,next);
    let dm=im_png_decode_tree(dist,lens+nl,nd,2,next);
    if !lm || !dm {return -1;}
    store64(work+8,lm);store64(work+16,dm);return bit;
}

fn im_png_codes(src,bit,limit,work,lit,dist,out,cap,window) {
    let pos=load64(work);let lm=load64(work+8);let dm=load64(work+16);
    while bit<limit {
        let bits=bytes_load32(src+(bit>>3))>>(bit&7);
        let entry=bytes_load32(lit+(bits&lm)*4);
        if entry==65535 {entry=bytes_load32(lit+2048+(bits&32767)*4);}
        bit=bit+(entry&15);
        if !entry || bit>limit {return -1;}
        let symbol=entry>>4;
        if symbol<256 {
            if pos>=cap {return -1;}
            store8(out+pos,symbol);pos=pos+1;
        }else if symbol==256 {
            store64(work,pos);return bit;
        }else {
            if symbol>285 {return -1;}
            let length=symbol-254;
            if symbol==285 {length=258;}
            else if symbol>=265 {
                let extra=(symbol-261)>>2;
                let base=3+((4+((symbol-261)&3))<<extra);
                length=base+((bits>>(entry&15))&((1<<extra)-1));bit=bit+extra;
            }
            if bit>=limit || length>cap-pos {return -1;}
            bits=bytes_load32(src+(bit>>3))>>(bit&7);
            entry=bytes_load32(dist+(bits&dm)*4);
            if entry==65535 {entry=bytes_load32(dist+2048+(bits&32767)*4);}
            symbol=entry>>4;bit=bit+(entry&15);
            if !entry || symbol>29 || bit>limit {return -1;}
            let distance=symbol+1;
            if symbol>=4 {
                let extra=(symbol>>1)-1;
                if bit+extra>limit {return -1;}
                bits=bytes_load32(src+(bit>>3))>>(bit&7);bit=bit+extra;
                distance=1+((2+(symbol&1))<<extra)+(bits&((1<<extra)-1));
            }
            if distance>pos || distance>window {return -1;}
            // bytes_copy has forward byte-copy semantics for overlapping ranges.
            if distance==1 {bytes_fill(out+pos,load8(out+pos-1),length);}
            else {bytes_copy(out+pos,out+pos-distance,length);}
            pos=pos+length;
        }
    }
    return -1;
}

// work holds the output cursor and two masks, 16 counters, 320 lengths,
// the code-length tree, two fixed trees and two (512+32768)-entry trees.
fn im_png_blocks(src,n,out,cap,window,work) {
    let bit=0;let limit=n*8;let final=0;let fixed=0;
    while !final {
        if bit+3>limit {return 0;}
        let header=im_le16(src+(bit>>3))>>(bit&7);bit=bit+3;
        final=header&1;let kind=(header>>1)&3;
        if !kind {
            let at=(bit+7)>>3;if at+4>n {return 0;}
            let length=im_le16(src+at);let pos=load64(work);
            if (length^im_le16(src+at+2))!=65535 || length>n-at-4 || length>cap-pos {return 0;}
            bytes_copy(out+pos,src+at+4,length);store64(work,pos+length);
            bit=(at+4+length)*8;
        }else {
            let lit=work+1024;let dist=work+3072;
            if kind==1 {
                if !fixed {
                    let lens=work+160;im_png_fixed_lengths(lens);
                    im_png_decode_tree(lit,lens,288,1,work+32);
                    im_png_decode_tree(dist,lens+288,32,2,work+32);fixed=1;
                }
                store64(work+8,511);store64(work+16,31);
            }else if kind==2 {
                lit=work+4096;dist=lit+133120;
                bit=im_png_dynamic(src,bit,limit,work,lit,dist);if bit<0 {return 0;}
            }else {return 0;}
            bit=im_png_codes(src,bit,limit,work,lit,dist,out,cap,window);
            if bit<0 {return 0;}
        }
    }
    return ((bit+7)>>3)==n && load64(work)==cap;
}

fn im_png_inflate(c,z,n,out,expected) {
    if n<8 || (load8(z)&15)!=8 || (load8(z)>>4)>7 || (load8(z+1)&32) || im_be16(z)%31 {
        return im_fail(c,"Invalid PNG zlib header");
    }
    let work=alloc(270336);if work<=0 {return im_fail(c,"Cannot allocate PNG inflate tables");}
    let window=1<<(8+(load8(z)>>4));
    let ok=im_png_blocks(z+2,n-6,out,expected,window,work);
    syscall(11,work,270336,0,0,0,0);
    if !ok {return im_fail(c,"Invalid or truncated PNG DEFLATE stream");}
    if im_png_adler(out,expected)!=im_be32(z+n-4) {return im_fail(c,"PNG Adler-32 mismatch");}
    return 1;
}
