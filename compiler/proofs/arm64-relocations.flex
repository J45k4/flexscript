import "../backends/arm64-layout.flex";

// Reassociate the load bias and the page delta using word subtraction.
requires left-right==0;
ensures left==right;
lemma fn arm64_same(left,right) {}

// Decode ADRP's split, signed 21-bit page delta and the unshifted ADD
// immediate. The architectural 4 KiB PC page is independent of PT_LOAD
// alignment. Include page crossings between the two instruction words.
requires site>=65536 && site<target && !(site&3);
requires target<=268435456 && reg>=0 && reg<=30 && !(bias&4095);
ensures result==bias+target;
fn arm64_prove_address(site,target,reg,bias) {
    let pair=a64_address_pair(site,target,reg);
    let adrp=pair&0xffffffff;
    let add=(pair>>32)&0xffffffff;
    assert (adrp&0x9f00001f)==(0x90000000|reg);
    assert (add&0xffc003ff)==(0x91000000|(reg<<5)|reg);
    let raw=((adrp>>29)&3)|(((adrp>>5)&0x7ffff)<<2);
    let pages=(raw<<43)>>43;
    let low=(add>>10)&4095;
    assert pages==(target>>12)-(site>>12) && low==(target&4095);
    let start=site&-4096;
    let delta=pages<<12;
    let pc=bias+start;
    assert pc==((bias+site)&-4096);
    let page=start+delta;
    assert page==(target&-4096);
    let relative=page+low;
    assert relative==target;
    proof {arm64_same((pc+delta)+low,bias+relative);}
    return (pc+delta)+low;
}

// Arbitrary site, register and symbol words. Only whole aligned pairs in
// RX may be written. x9 is reserved for the guard. x0 and x10 address data.
requires end>65536 && end<=268435456;
requires size>=((end+65535)&-65536)+16 && size<=268435456;
ensures !result || (site>=65536 && site<=end-8 && !(site&3));
ensures !result || ((reg==9 && symbol== -1) || ((reg==0 || reg==10) && symbol>=0));
fn arm64_prove_resolution(site,reg,symbol,end,size) {
    let pair=a64_link_pair(site,reg,symbol,end,size);
    if site<65536 || site>end-8 || (site&3) {assert !pair;return 0;}
    let base=(end+65535)&-65536;
    assert base>=end && base<=size-16;
    if reg==9 {
        if symbol!= -1 {assert !pair;return 0;}
        let guard=(size+65535)&-65536;
        assert guard>site && guard<=268435456;
        let sealed=a64_address_pair(site,guard,9);
        assert pair==sealed && pair!=0;
        return pair;
    }
    if (reg!=0 && reg!=10) || symbol<0 || symbol>=size {assert !pair;return 0;}
    let target=base+symbol;
    if target>=size {assert !pair;return 0;}
    assert target>=base && target<size && target>site && reg>=0 && reg<=30;
    let expected=a64_address_pair(site,target,reg);
    assert pair==expected && pair!=0;
    return pair;
}
