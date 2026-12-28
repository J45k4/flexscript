// RFC 7541 Appendix B. Number the codes from left to right in the code
// tree. These are ranks 0..255, eight octets per little-endian word.
// Rank 256 (EOS) is checked separately and has no octet.
fn hpk_huffman_table(t) {
    store64(t,0x6f69656361323130);
    store64(t+8,0x332f2e2d25207473);
    store64(t+16,0x413d393837363534);
    store64(t+24,0x6d6c68676664625f);
    store64(t+32,0x4443423a7572706e);
    store64(t+40,0x4c4b4a4948474645);
    store64(t+48,0x54535251504f4e4d);
    store64(t+56,0x76716b6a59575655);
    store64(t+64,0x3b2c2a267a797877);
    store64(t+72,0x273f292822215a58);
    store64(t+80,0x5b4024003e237c2b);
    store64(t+88,0x5c7b603c7d5e7e5d);
    store64(t+96,0xc2b8a2838280d0c3);
    store64(t+104,0xb1b0aca7a199e2e0);
    store64(t+112,0x81e6e5e3d9d8d1b3);
    store64(t+120,0xa09c9a9288868584);
    store64(t+128,0xb9b5b2adaaa9a4a3);
    store64(t+136,0xe8e4c6c4bebdbbba);
    store64(t+144,0x8d8c8b8a898701e9);
    store64(t+152,0x9d9b98979695938f);
    store64(t+160,0xb6b4afaea8a6a59e);
    store64(t+168,0x8e09efe7c5bfbcb7);
    store64(t+176,0xe1d7ceab9f949190);
    store64(t+184,0xc1c0ebeacfc7edec);
    store64(t+192,0xdbdad5d2cdcac9c8);
    store64(t+200,0xd3cccbfff3f2f0ee);
    store64(t+208,0xf5f4f1dfdeddd6d4);
    store64(t+216,0xfefdfcfbfaf8f7f6);
    store64(t+224,0x0b08070605040302);
    store64(t+232,0x14131211100f0e0c);
    store64(t+240,0x1d1c1b1a19181715);
    store64(t+248,0x160d0af9dc7f1f1e);
    return t;
}

// x is the next 30 bits, most significant bit first. For each width
// the codes form one contiguous interval. Return rank * 32 + width.
fn hpk_huffman_prefix(x) {
    if x<0x14000000 {return (x>>25)*32+5;}
    if x<0x2e000000 {return ((x>>24)-0x14+10)*32+6;}
    if x<0x3e000000 {return ((x>>23)-0x5c+36)*32+7;}
    if x<0x3f800000 {return ((x>>22)-0xf8+68)*32+8;}
    if x<0x3fd00000 {return ((x>>20)-0x3f8+74)*32+10;}
    if x<0x3fe80000 {return ((x>>19)-0x7fa+79)*32+11;}
    if x<0x3ff00000 {return ((x>>18)-0xffa+82)*32+12;}
    if x<0x3ffc0000 {return ((x>>17)-0x1ff8+84)*32+13;}
    if x<0x3ffe0000 {return ((x>>16)-0x3ffc+90)*32+14;}
    if x<0x3fff8000 {return ((x>>15)-0x7ffc+92)*32+15;}
    if x<0x3fff9800 {return ((x>>11)-0x7fff0+95)*32+19;}
    if x<0x3fffb800 {return ((x>>10)-0xfffe6+98)*32+20;}
    if x<0x3fffd200 {return ((x>>9)-0x1fffdc+106)*32+21;}
    if x<0x3fffec00 {return ((x>>8)-0x3fffd2+119)*32+22;}
    if x<0x3ffffa80 {return ((x>>7)-0x7fffd8+145)*32+23;}
    if x<0x3ffffd80 {return ((x>>6)-0xffffea+174)*32+24;}
    if x<0x3ffffe00 {return ((x>>5)-0x1ffffec+186)*32+25;}
    if x<0x3ffffef0 {return ((x>>4)-0x3ffffe0+190)*32+26;}
    if x<0x3fffff88 {return ((x>>3)-0x7ffffde+205)*32+27;}
    if x<0x3ffffffc {return ((x>>2)-0xfffffe2+224)*32+28;}
    return (x-0x3ffffffc+253)*32+30;
}

fn hpk_padding(bits,count) {
    return count>=0 && count<=7 && bits==(1<<count)-1;
}

// Lookahead zeroes classify a partial final code but cannot complete it.
// Only an incomplete prefix of EOS, at most seven ones, may be discarded.
fn hpk_huffman_window(bits,count) {
    if count>=30 {return bits>>(count-30);}
    return bits<<(30-count);
}
fn hpk_huffman_use(bits,count,code) {
    if (code&31)>count {
        if hpk_padding(bits,count) {return 0;}
        return -1;
    }
    if (code>>5)==256 {return -1;}
    return code;
}

// At most 29 pending bits before a refill and at most 37 after it.
fn hpk_unhuff(table,p,n,out,cap) {
    let i=0;let used=0;let bits=0;let count=0;
    while i<n || count {
        while i<n && count<30 {
            bits=(bits<<8)|load8(p+i);
            i=i+1;count=count+8;
        }
        let next=hpk_huffman_prefix(hpk_huffman_window(bits,count));
        let code=hpk_huffman_use(bits,count,next);
        if code<0 {return -1;}
        if !code {return used;}
        if used>=cap {return -1;}
        store8(out+used,load8(table+(code>>5)));
        used=used+1;
        count=count-(code&31);
        bits=bits&((1<<count)-1);
    }
    return used;
}
