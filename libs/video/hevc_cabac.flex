// H.265, clause 9.3. Main / Main 10, 4:2:0.
// The first five words in hevc_cabac_mem hold the range, scaled offset,
// number of prefetched bits, next byte and byte limit. Word 5 records
// whether a WPP snapshot exists in this slice. Context bytes begin at 64,
// their WPP snapshot at 256, and the two arithmetic tables at 512.

// Each field is three decimal digits. Expand the tables once at slice
// initialization so that the decoder can index them directly by byte.
fn hevc_cabac_values(dst,s) {
    while 1 {
        store8(dst,100*(load8(s)-48)+10*(load8(s+1)-48)+load8(s+2)-48);
        if !load8(s+3) {return 1;}
        dst=dst+1;s=s+4;
    }
}

// Tables 9-52 and 9-53. Four consecutive LPS ranges per probability
// state. An MPS increments the state up to 62. State 63 is non-adapting.
fn hevc_cabac_ranges(p) {
    hevc_cabac_values(p,    "128 176 208 240 128 167 197 227 128 158 187 216 123 150 178 205");
    hevc_cabac_values(p+16, "116 142 169 195 111 135 160 185 105 128 152 175 100 122 144 166");
    hevc_cabac_values(p+32, "095 116 137 158 090 110 130 150 085 104 123 142 081 099 117 135");
    hevc_cabac_values(p+48, "077 094 111 128 073 089 105 122 069 085 100 116 066 080 095 110");
    hevc_cabac_values(p+64, "062 076 090 104 059 072 086 099 056 069 081 094 053 065 077 089");
    hevc_cabac_values(p+80, "051 062 073 085 048 059 069 080 046 056 066 076 043 053 063 072");
    hevc_cabac_values(p+96, "041 050 059 069 039 048 056 065 037 045 054 062 035 043 051 059");
    hevc_cabac_values(p+112,"033 041 048 056 032 039 046 053 030 037 043 050 029 035 041 048");
    hevc_cabac_values(p+128,"027 033 039 045 026 031 037 043 024 030 035 041 023 028 033 039");
    hevc_cabac_values(p+144,"022 027 032 037 021 026 030 035 020 024 029 033 019 023 027 031");
    hevc_cabac_values(p+160,"018 022 026 030 017 021 025 028 016 020 023 027 015 019 022 025");
    hevc_cabac_values(p+176,"014 018 021 024 014 017 020 023 013 016 019 022 012 015 018 021");
    hevc_cabac_values(p+192,"012 014 017 020 011 014 016 019 011 013 015 018 010 012 015 017");
    hevc_cabac_values(p+208,"010 012 014 016 009 011 013 015 009 011 012 014 008 010 012 014");
    hevc_cabac_values(p+224,"008 009 011 013 007 009 011 012 007 009 010 012 007 008 010 011");
    hevc_cabac_values(p+240,"006 008 009 011 006 007 009 010 006 007 008 009 002 002 002 002");
    hevc_cabac_values(p+256,"000 000 001 002 002 004 004 005 006 007 008 009 009 011 011 012");
    hevc_cabac_values(p+272,"013 013 015 015 016 016 018 018 019 019 021 021 022 022 023 024");
    hevc_cabac_values(p+288,"024 025 026 026 027 027 028 029 029 030 030 030 031 032 032 033");
    hevc_cabac_values(p+304,"033 033 034 034 035 035 035 036 036 036 037 037 037 038 038 063");
    return 1;
}

// Tables 9-5 through 9-31 in initType order (I, P, B). The caller
// applies cabac_init_flag to the slice type before passing it here.
fn hevc_cabac_row(dst,type,intra,pred,bi) {
    if type==2 {return hevc_cabac_values(dst,intra);}
    if type==1 {return hevc_cabac_values(dst,pred);}
    return hevc_cabac_values(dst,bi);
}
fn hevc_cabac_init(b,type,qp) {
    if hevc_error(b) || type<0 || type>2 {return hevc_fail(b);}
    let c=hevc_cabac_mem(b);let p=c+64;
    store64(c+40,0);
    hevc_cabac_ranges(c+512);
    // 0 SAO merge, 1 type, 2 CU split, 5 transquant bypass, 6 skip,
    // 9 delta QP, 12 pred mode, 13 partition, 17 luma, 18 chroma.
    // Unused slots have value 154.
    hevc_cabac_row(p,type,
        "153 200 139 141 157 154 154 154 154 154 154 154 154 184 154 154 154 184 063 154",
        "153 185 107 139 126 154 197 185 201 154 154 154 149 154 139 154 154 154 152 154",
        "153 160 107 139 126 154 197 185 201 154 154 154 134 154 139 154 154 183 152 154");
    // 20 merge flag, 21 index, 22 inter prediction, 27/29 reference
    // index, 31/33 MVD greater than 0/1, 35 MVP, 36 root CBF.
    hevc_cabac_row(p+20,type,
        "154 154 154 154 154 154 154 154 154 154 154 154 154 154 154 154 154",
        "110 122 095 079 063 031 031 153 153 153 153 140 154 198 154 168 079",
        "154 137 095 079 063 031 031 153 153 153 153 169 154 198 154 168 079");
    // 37 transform split, 40 luma CBF, 42 chroma CBF, 47 transform skip.
    hevc_cabac_row(p+37,type,
        "153 138 138 111 141 094 138 182 154 154 139 139",
        "124 138 094 153 111 149 107 167 154 154 139 139",
        "224 167 122 153 111 149 092 167 154 154 139 139");
    // The last significant X and Y coordinates have identical initial
    // values, but adapt independently.
    hevc_cabac_row(p+49,type,
        "110 110 124 125 140 153 125 127 140 109 111 143 127 111 079 108 123 063",
        "125 110 094 110 095 079 125 111 110 078 110 111 111 095 094 108 123 108",
        "125 110 124 110 095 094 125 111 111 079 125 126 111 111 079 108 123 093");
    bytes_copy(p+67,p+49,18);
    // Coded sub-block, then significant coefficient (27 Y, 15 C).
    hevc_cabac_row(p+85,type,"091 171 134 141","121 140 061 154","121 140 061 154");
    hevc_cabac_row(p+89,type,
        "111 111 125 110 110 094 124 108 124 107 125 141 179 153 125 107 125 141 179 153 125 107 125 141 179 153 125",
        "155 154 139 153 139 123 123 063 153 166 183 140 136 153 154 166 183 140 136 153 154 166 183 140 136 153 154",
        "170 154 139 153 139 123 123 063 124 166 183 140 136 153 154 166 183 140 136 153 154 166 183 140 136 153 154");
    hevc_cabac_row(p+116,type,
        "140 139 182 182 152 136 152 136 153 136 139 111 136 139 111",
        "170 153 123 123 107 121 107 121 167 151 183 140 151 183 140",
        "170 153 138 138 122 121 122 121 167 151 183 140 151 183 140");
    // Absolute coefficient level greater than 1 and greater than 2.
    hevc_cabac_row(p+131,type,
        "140 092 137 138 140 152 138 139 153 074 149 092 139 107 122 152 140 179 166 182 140 227 122 197",
        "154 196 196 167 154 152 167 182 182 134 149 136 153 121 136 137 169 194 166 167 154 167 137 182",
        "154 196 167 167 154 152 167 182 182 134 149 136 153 121 136 122 169 208 166 167 154 152 167 182");
    hevc_cabac_row(p+155,type,"138 153 136 167 152 152","107 167 091 122 107 167","107 167 091 107 107 167");

    // Equations 9-4 to 9-6. Clip signed SliceQpY before multiplying,
    // including for negative QPs in Main 10. Store 2*pStateIdx + valMps.
    qp=hevc_clip(qp,0,51);
    let i=0;
    while i<161 {
        let init=load8(p+i);
        let m=5*(init>>4)-45;let n=8*(init&15)-16;
        let pre=hevc_clip(hevc_sar(m*qp,4)+n,1,126);
        if pre<64 {store8(p+i,2*(63-pre));}
        else {store8(p+i,2*(pre-64)+1);}
        i=i+1;
    }
    return 1;
}

// WPP transfers only the adaptive contexts from the second CTU of the
// preceding row. The arithmetic registers belong to the current substream.
fn hevc_cabac_save(b) {
    if hevc_error(b) {return 0;}
    let c=hevc_cabac_mem(b);
    bytes_copy(c+256,c+64,161);
    store64(c+40,1);
    return 1;
}
fn hevc_cabac_restore(b) {
    let c=hevc_cabac_mem(b);
    if hevc_error(b) || !load64(c+40) {return hevc_fail(b);}
    bytes_copy(c+64,c+256,161);
    return 1;
}

// Clause 9.3.2.6. Scale ivlOffset by 128 and use its low seven bits
// as a reservoir. Source bytes include the stop bit and its alignment.
fn hevc_cabac_start(b,src,n) {
    if hevc_error(b) || !src || n<2 || src+n<src {return hevc_fail(b);}
    let v=(load8(src)<<8)|load8(src+1);
    if v>=(510<<7) {return hevc_fail(b);}
    let c=hevc_cabac_mem(b);
    store64(c,510);store64(c+8,v);store64(c+16,7);
    store64(c+24,src+2);store64(c+32,src+n);
    return 1;
}

// Insert n bits into the scaled offset, consuming whole bytes only when
// needed. No padding or lookahead beyond the substream is required.
fn hevc_cabac_shift(c,v,n) {
    let left=load64(c+16)-n;
    v=v<<n;
    while left<0 {
        let p=load64(c+24);
        if p>=load64(c+32) {return -1;}
        v=v|(load8(p)<<(-1-left));
        store64(c+24,p+1);
        left=left+8;
    }
    store64(c+16,left);
    return v;
}

// Clause 9.3.4.3.2. The two lists share the same reference index
// probabilities (Table 9-4) even though their syntax IDs are distinct.
fn hevc_bin(b,ctx) {
    let c=hevc_cabac_mem(b);let range=load64(c);
    if range<256 || ctx<0 || ctx>=161 || hevc_error(b) {return hevc_fail(b);}
    if ctx==29 || ctx==30 {ctx=ctx-2;}
    let p=c+64+ctx;
    let state=load8(p);let idx=state>>1;let bin=state&1;
    let lps=load8(c+512+4*idx+((range>>6)&3));
    let v=load64(c+8);
    range=range-lps;
    if v>=(range<<7) {
        v=v-(range<<7);range=lps;
        state=(load8(c+768+idx)<<1)|(bin^(idx==0));
        bin=1-bin;
    }else {
        if idx<62 {state=state+2;}
        if range>=256 {store8(p,state);store64(c,range);return bin;}
    }
    // The smallest LPS is 2. Renormalizing one context decision can
    // therefore consume at most seven bits and need just one new byte.
    let n=8-word_high_bit(range);range=range<<n;
    let left=load64(c+16)-n;v=v<<n;
    if left<0 {
        let ptr=load64(c+24);if ptr>=load64(c+32) {return hevc_fail(b);}
        v=v|(load8(ptr)<<(-1-left));store64(c+24,ptr+1);
        left=left+8;
    }
    store64(c+16,left);
    store8(p,state);
    store64(c,range);store64(c+8,v);
    return bin;
}

fn hevc_bypass(b) {
    let c=hevc_cabac_mem(b);let range=load64(c);
    if range<256 || hevc_error(b) {return hevc_fail(b);}
    let v=hevc_cabac_shift(c,load64(c+8),1);
    if v<0 {return hevc_fail(b);}
    let bin=v>=(range<<7);
    store64(c+8,v-bin*(range<<7));
    return bin;
}

// With a fixed range, successive bypass decisions are the bits of the
// quotient. The remainder is the new offset, including prefetched bits.
fn hevc_bypass_n(b,n) {
    let c=hevc_cabac_mem(b);let range=load64(c);
    if range<256 || n<0 || n>32 || hevc_error(b) {return hevc_fail(b);}
    let v=hevc_cabac_shift(c,load64(c+8),n);
    if v<0 {return hevc_fail(b);}
    let bins=v/(range<<7);
    store64(c+8,v-bins*(range<<7));
    return bins;
}

fn hevc_terminate(b) {
    let c=hevc_cabac_mem(b);let range=load64(c);
    if range<256 || hevc_error(b) {return hevc_fail(b);}
    range=range-2;
    let v=load64(c+8);
    if v>=(range<<7) {
        store64(c,-1);
        return 1;
    }
    if range<256 {
        v=hevc_cabac_shift(c,v,1);
        if v<0 {return hevc_fail(b);}
        store64(c+8,v);range=range<<1;
    }
    store64(c,range);
    return 0;
}

// Clause 9.3.4.3.5. The final bit already shifted into ivlOffset is
// rbsp_stop_one_bit or alignment_bit_equal_to_one. Require zero alignment
// bits and allow only complete cabac_zero_word pairs after that byte.
fn hevc_cabac_end(b) {
    let c=hevc_cabac_mem(b);
    if hevc_error(b) || load64(c)!=-1 {return hevc_fail(b);}
    let p=load64(c+24);let end=load64(c+32);
    let stop=1<<load64(c+16);
    if (load8(p-1)&(2*stop-1))!=stop || ((end-p)&1) {return hevc_fail(b);}
    while p<end {
        if load8(p) {return hevc_fail(b);}
        p=p+1;
    }
    return 1;
}
