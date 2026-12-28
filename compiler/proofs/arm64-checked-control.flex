import "arm64-checked-words.flex";
import "../backends/arm64-checked-control.flex";

// The runtime uses directory-relative addresses for both tables. Decode
// the unsigned depth check before computing the shadow record address.
fn ac_shadow_address(p) {
    return ac_wide(p,10)==65536 && ac_u32(p+8)==0xeb0a013f && ac_cond(p+12,2,65536)
        && ac_wide(p+16,10)==67108864 && load64(p+24)==0x8b09154a8b0a026a;
}
requires writable_bytes(69632,68);
requires depth>=0 && depth<=0xffffffff;
modifies output_size,am_failure,bytes(69632,68);
ensures output_size==69700;
ensures (result==0)==(depth>=65536);
ensures !result || (result==depth+1 && result<=65536);
fn ac_push(depth) {
    let p=ac_begin();am_shadow(0);
    let valid=ac_u32(p)==0xb9400e69 && ac_shadow_address(p+4);assert valid;
    // The guest frame pointer, previous frame pointer, and link register.
    assert load64(p+36)==0xf94003abf900015d && load64(p+44)==0xf94007abf900054b;
    assert load64(p+52)==0x91000529f900094b && load64(p+60)==0xd65f03c0b9000e69;
    if depth>=ac_wide(p+4,10) {return 0;}
    let offset=67108864+depth*32;let limit=nm_metadata_size();
    assert offset>=67108864 && offset+24<=limit;
    return depth+1;
}

requires writable_bytes(69632,92);
requires depth>=0 && depth<=0xffffffff;
modifies output_size,am_failure,bytes(69632,92);
ensures output_size==69724;
ensures (result>=0)==(depth>0 && depth<=65536 && fp==old_fp && saved==old_saved && pc==old_pc);
ensures result<0 || result==depth-1;
fn ac_pop(depth,fp,saved,pc,old_fp,old_saved,old_pc) {
    let p=ac_begin();am_shadow(1);
    let valid=load64(p)==0xd1000529b9400e69 && ac_shadow_address(p+8);assert valid;
    valid=load64(p+40)==0xeb0c03bff940014c && ac_cond(p+48,1,65536);assert valid;
    valid=load64(p+52)==0xf940054cf94003ab && ac_u32(p+60)==0xeb0c017f && ac_cond(p+64,1,65536);assert valid;
    valid=load64(p+68)==0xf940094cf94007ab && ac_u32(p+76)==0xeb0c017f && ac_cond(p+80,1,65536);assert valid;
    assert load64(p+84)==0xd65f03c0b9000e69;
    let i=depth-1;
    if i<0 || i>=ac_wide(p+8,10) {return -1;}
    let offset=67108864+i*32;let limit=nm_metadata_size();
    assert offset>=67108864 && offset+24<=limit;
    if fp!=old_fp || saved!=old_saved || pc!=old_pc {return -1;}
    return i;
}

// Compare the entire X16 token. A match falls through to the direct B
// relocation, a mismatch skips that one instruction.
requires writable_bytes(69632,16);
requires i>=0 && i<0x40000000;
modifies output_size,am_failure,bytes(69632,16);
ensures output_size==69648;
ensures result==69648 || result==69652;
ensures (result==69648)==(token==0x40000000+i);
fn ac_callback(i,token) {
    let p=ac_begin();am_callback_case(i);
    let valid=ac_u32(p+8)==0xeb09021f && ac_cond(p+12,1,p+20);assert valid;
    let expected=ac_wide(p,9);assert expected>0;
    if token==expected {return p+16;}
    return p+20;
}

requires writable_bytes(69632,16);
requires reg==0 || reg==9;
requires fd>=0 && fd<=2147483647 && left>=1 && left<=128;
modifies output_size,am_failure,bytes(69632,16);
ensures output_size==69648;
ensures result==69648 || result==69632+left*16+4;
ensures (result==69648)==(value!=fd);
fn ac_descriptor(reg,fd,left,value) {
    let p=ac_begin();am_fd_case(reg,fd,left);
    let target=p+left*16+4;
    let valid=ac_u32(p+8)==(0xeb0f001f|(reg<<5)) && ac_cond(p+12,0,target);assert valid;
    let expected=ac_wide(p,15);assert expected>=0;
    if value==expected {return target;}
    return p+16;
}

requires writable_bytes(69632,32);
requires sending==0 || sending==1;
modifies output_size,am_failure,am_deny,bytes(69632,32);
ensures output_size==69664;
ensures result==(!peer && !length && ((sending && !(flags&~0x4040)) || (!sending && !(flags&~0x162))));
fn ac_peer(sending,peer,length,flags) {
    let p=ac_begin();am_deny=65600;am_peer(sending);
    let valid=ac_u32(p)==0xeb1f009f && ac_cond(p+4,1,65600);assert valid;
    valid=ac_u32(p+8)==0xeb1f00bf && ac_cond(p+12,1,65600);assert valid;
    let mov=ac_u32(p+16);assert (mov&0xffe0001f)==0xd2800009;
    valid=load64(p+20)==0xeb1f013f8a290069 && ac_cond(p+28,1,65600);assert valid;
    if peer || length {return 0;}
    return !(flags&~((mov>>5)&65535));
}

// All descriptor hits branch immediately past the final denial instruction.
// A miss consumes one four-instruction comparison. The last reaches denial.
requires left>=1 && left<=128;
ensures start+16*left+4==(start+16)+16*(left-1)+4;
ensures left!=1 || start+16*left+4==start+20;
lemma fn ac_descriptor_chain(start,left) {}
