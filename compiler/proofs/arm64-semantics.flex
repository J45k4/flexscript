// The same decoder as the linked-image validator, with physical byte loads
// for instruction fields and independently computed signed condition bits.
import "arm64-semantics/operations.flex";

requires cc==0 || cc==1 || cc==10 || cc==11 || cc==12 || cc==13;
ensures result==1;
fn ae_prove_condition(cc,a,b) {
    let v=ae_condition(cc,a,b);
    let diff=a-b;
    let z=diff==0;let n=(diff>>63)&1;let overflow=(((a^b)&(a^diff))>>63)&1;
    let expected=z;
    if cc==1 {expected=!z;}else if cc==10 {expected=n==overflow;}
    else if cc==11 {expected=n!=overflow;}else if cc==12 {expected=!z && n==overflow;}
    else if cc==13 {expected=z || n!=overflow;}
    return expected==v;
}

requires writable_bytes(4096,8);
modifies bytes(4096,8);
ensures result==x;
fn ae_prove_fetch(x) {
    store64(4096,x);
    let a=ae_word(4096);let b=ae_word(4100);
    assert a==(x&0xffffffff) && b==((x>>32)&0xffffffff);
    return ae_pair(4096);
}

requires site>=65536 && site<=268435456 && target>=65536 && target<=268435456;
requires !(site&3) && !(target&3) && target-site>= -134217728 && target-site<134217728;
requires link==0 || link==1;
ensures result==target;
fn ae_prove_branch(site,target,link) {
    let encoded=arm64_word_branch(target-site,link);
    assert (encoded>>26)==5+32*link;
    return ae_branch(encoded,site);
}

requires site>=65536 && site<=268435456 && target>=65536 && target<=268435456;
requires !(site&3) && !(target&3) && target-site>= -1048576 && target-site<1048576;
requires cc>=0 && cc<16;
ensures result==target;
fn ae_prove_short_branch(site,target,cc) {
    let encoded=arm64_word_cond(target-site,cc);
    assert (encoded&0xff00001f)==(0x54000000|cc);
    return ae_cond_branch(encoded,site);
}
