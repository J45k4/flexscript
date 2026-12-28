import "frame.flex";

// Decode the linked function at its current PC. Each accepted group has a
// fixed register footprint. All frame references are relative to x29 and
// exclude the saved guard and caller's frame. Reject unknown instructions.
global ae_next=0;
global ae_target=0;
global ae_arg=0;
global ae_reg=0;

fn ae_div_words(p) {
    // CMP with zero, B.NE over BRK. Build -1, skip the MIN check only
    // when the divisor differs, otherwise trap on the one overflow case.
    return ae_pair(p)==0x54000041eb1f001f && ae_pair(p+8)==0xd29fffe9d4200000
        && ae_pair(p+16)==0xf2dfffe9f2bfffe9 && ae_pair(p+24)==0xeb09001ff2ffffe9
        && ae_pair(p+32)==0xd2800009540000c1 && ae_pair(p+40)==0xeb09003ff2f00009
        && ae_pair(p+48)==0xd420000054000041 && ae_word(p+56)==0x9ac00c29;
}
fn ae_condition(cc,a,b) {
    if cc==0 {return a==b;}if cc==1 {return a!=b;}
    if cc==10 {return a>=b;}if cc==11 {return a<b;}
    if cc==12 {return a>b;}if cc==13 {return a<=b;}
    return -1;
}
fn ae_move(word) {
    if (word&0xffe0001f)==0xd2800000 {ae_arg=(word>>5)&65535;return 3;}
    if (word&0xff80001f)==0xf2800000 {ae_arg=(word>>5)&65535;ae_reg=((word>>21)&3)<<4;return 4;}
    return 0;
}
fn ae_decode(code,pc,end,checked) {
    if pc>end-4 || (pc&3) {return 0;}
    let p=code+pc;let word=ae_word(p);
    ae_next=pc+4;ae_arg=0;ae_target=0;ae_reg=0;
    if (word&0xffe0001f)==0xd2800009 {
        if pc>end-12 || ae_word(p+4)!=0xcb0903aa {return 0;}
        ae_arg=(word>>5)&65535;
        let mem=ae_word(p+8);ae_reg=mem&31;ae_next=pc+12;
        if (mem&-32)==0xf9000140 && (ae_reg<=5 || ae_reg==31) {return 1;}
        if (mem&-32)==0xf9400140 && ae_reg<=5 {return 2;}
        return 0;
    }
    let move=ae_move(word);
    if move {return move;}
    if word==0x8b000020 {return 43;}if word==0xcb000020 {return 45;}
    if word==0x9b007c20 {return 42;}if word==0x8a000020 {return 38;}
    if word==0xaa000020 {return 124;}if word==0xca000020 {return 94;}
    if word==0x9ac02020 {return 265;}if word==0x9ac02820 {return 266;}
    if word==0xcb0003e0 {return 5;}if word==0xaa2003e0 {return 6;}
    if word==0xeb00003f || word==0xeb1f001f {
        if pc>end-8 {return 0;}
        let next=ae_word(p+4);
        if (next&0xffff0fff)==0x9a9f07e0 {
            ae_arg=((next>>12)&15)^1;ae_next=pc+8;
            if word==0xeb00003f {return 7;}return 8;
        }
        if word!=0xeb1f001f || pc>end-12 {return 0;}
        if (next&-2)==0x54000040 && ae_word(p+8)>>26==5 {
            ae_arg=next&1;ae_next=pc+12;ae_target=ae_branch(ae_word(p+8),pc+8);
            return 9;
        }
        if pc>end-64 || !ae_div_words(p) {return 0;}
        ae_next=pc+64;
        if ae_word(p+60)==0xaa0903e0 {return 47;}
        if ae_word(p+60)==0x9b008520 {return 37;}
        return 0;
    }
    if word>>26==5 {ae_target=ae_branch(word,pc);return 10;}
    if checked && word>>26==37 {return 11;}
    if !checked && (word&0x9f00001f)==0x90000009 {return 11;}
    return 0;
}
