// ITU-T T.81 Annex K example tables. The quantization tables here are
// already in zigzag order. Scale and clamp to 8 bits for baseline output.
fn jpeg_word(p,v) {store8(p,v>>8);store8(p+1,v);return p+2;}
fn jpeg_write_quant(e,p,id,scale) {
    jpeg_word(p,0xffdb);jpeg_word(p+2,67);store8(p+4,id);p=p+5;
    if id {
        jpeg_set8(p,  17,18,18,24,21,24,47,26);
        jpeg_set8(p+8,26,47,99,66,56,66,99,99);
        bytes_fill(p+16,99,48);
    }else {
        jpeg_set8(p,   16, 11, 12, 14, 12, 10, 16, 14);
        jpeg_set8(p+8, 13, 14, 18, 17, 16, 19, 24, 40);
        jpeg_set8(p+16,26, 24, 22, 22, 24, 49, 35, 37);
        jpeg_set8(p+24,29, 40, 58, 51, 61, 60, 57, 51);
        jpeg_set8(p+32,56, 55, 64, 72, 92, 78, 64, 68);
        jpeg_set8(p+40,87, 69, 55, 56, 80,109, 81, 87);
        jpeg_set8(p+48,95, 98,103,104,103, 62, 77,113);
        jpeg_set8(p+56,121,112,100,120,92,101,103, 99);
    }
    let q=jpeg_quant(e,id);let i=0;
    while i<64 {
        let value=jpeg_clip((load8(p+i)*scale+50)/100);
        if !value {value=1;}
        // Encoder only. Pack ceil(2^32 / divisor) and the rounding bias.
        let divisor=value*8;
        let reciprocal=(4294967295+divisor)/divisor;
        store8(p+i,value);store64(q+i*8,(reciprocal<<16)|(divisor>>1));i=i+1;
    }
    return p+64;
}
fn jpeg_codes(e,id,ac) {return e+6144+(id*2+ac)*2048;}
fn jpeg_ac_symbols(p,id,table) {
    let n=40;
    if id {
        jpeg_set8(p,   0x00,0x01,0x02,0x03,0x11,0x04,0x05,0x21);
        jpeg_set8(p+8, 0x31,0x06,0x12,0x41,0x51,0x07,0x61,0x71);
        jpeg_set8(p+16,0x13,0x22,0x32,0x81,0x08,0x14,0x42,0x91);
        jpeg_set8(p+24,0xa1,0xb1,0xc1,0x09,0x23,0x33,0x52,0xf0);
        jpeg_set8(p+32,0x15,0x62,0x72,0xd1,0x0a,0x16,0x24,0x34);
        store8(p+40,0xe1);store8(p+41,0x25);store8(p+42,0xf1);
        n=43;
    }else {
        jpeg_set8(p,   0x01,0x02,0x03,0x00,0x04,0x11,0x05,0x12);
        jpeg_set8(p+8, 0x21,0x31,0x41,0x06,0x13,0x51,0x61,0x07);
        jpeg_set8(p+16,0x22,0x71,0x14,0x32,0x81,0x91,0xa1,0x08);
        jpeg_set8(p+24,0x23,0x42,0xb1,0xc1,0x15,0x52,0xd1,0xf0);
        jpeg_set8(p+32,0x24,0x33,0x62,0x72,0x82,0x09,0x0a,0x16);
    }
    // The remaining run/category pairs occur in numerical order.
    let i=0;
    while i<n {store64(table+load8(p+i)*8,1);i=i+1;}
    let run=0;
    while run<16 {
        let size=1;
        while size<=10 {
            let symbol=(run<<4)|size;
            if !load64(table+symbol*8) {store8(p+n,symbol);n=n+1;}
            size=size+1;
        }
        run=run+1;
    }
    return n;
}
fn jpeg_huffman_segment(p,id,ac,table) {
    jpeg_word(p,0xffc4);store8(p+4,(ac<<4)|id);
    let counts=p+5;let symbols=p+21;let n=12;
    if ac {
        if id {
            jpeg_set8(counts,  0,2,1,2,4,4,3,4);
            jpeg_set8(counts+8,7,5,4,4,0,1,2,119);
        }else {
            jpeg_set8(counts,  0,2,1,3,3,2,4,3);
            jpeg_set8(counts+8,5,5,4,4,0,0,1,125);
        }
        n=jpeg_ac_symbols(symbols,id,table);
    }else {
        if id {
            jpeg_set8(counts,  0,3,1,1,1,1,1,1);
            jpeg_set8(counts+8,1,1,1,0,0,0,0,0);
        }else {
            jpeg_set8(counts,  0,1,5,1,1,1,1,1);
            jpeg_set8(counts+8,1,0,0,0,0,0,0,0);
        }
        let i=0;
        while i<n {store8(symbols+i,i);i=i+1;}
    }
    jpeg_word(p+2,19+n);
    return symbols+n;
}
fn jpeg_write_huffman(e,p,id,ac) {
    let table=jpeg_codes(e,id,ac);
    jpeg_huffman_segment(p,id,ac,table);
    let counts=p+5;let symbols=p+21;
    let code=0;let len=1;
    while len<=16 {
        let left=load8(counts+len-1);
        while left {
            store64(table+load8(symbols)*8,(code<<8)|len);
            symbols=symbols+1;code=code+1;left=left-1;
        }
        len=len+1;code=code*2;
    }
    return symbols;
}
fn jpeg_header(e,p,w,h,quality) {
    let scale=200-quality*2;
    if quality<50 {scale=5000/quality;}
    // SOI and JFIF 1.01, square pixels, no thumbnail.
    jpeg_word(p,0xffd8);jpeg_word(p+2,0xffe0);jpeg_word(p+4,16);
    bytes_copy(p+6,"JFIF\0",5);store8(p+11,1);
    p=jpeg_set8(p+12,1,0,0,1,0,1,0,0);
    p=jpeg_write_quant(e,p,0,scale);
    p=jpeg_write_quant(e,p,1,scale);
    jpeg_word(p,0xffc0);jpeg_word(p+2,17);store8(p+4,8);
    jpeg_word(p+5,h);jpeg_word(p+7,w);store8(p+9,3);
    p=jpeg_set8(p+10,1,0x22,0,2,0x11,1,3,0x11);
    store8(p,1);p=p+1;
    p=jpeg_write_huffman(e,p,0,0);
    p=jpeg_write_huffman(e,p,0,1);
    p=jpeg_write_huffman(e,p,1,0);
    p=jpeg_write_huffman(e,p,1,1);
    jpeg_word(p,0xffda);jpeg_word(p+2,12);
    p=jpeg_set8(p+4,3,1,0,2,0x11,3,0x11,0);
    return jpeg_word(p,0x3f00);
}
