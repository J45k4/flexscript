// Decode the words emitted by the production helpers. Linker and entry
// layout bounds are checked separately in arm64-image.flex.
import "arm64-writer.flex";
import "../backends/arm64-checked-memory.flex";

fn ac_begin() {output_size=69632;am_failure=65536;return output_size;}
fn ac_u32(p) {
    return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);
}
fn ac_cond(p,condition,target) {
    let inst=ac_u32(p);
    if (inst&0xff00001f)!=(0x54000000|condition) {return 0;}
    return p+(((inst<<40)>>45)<<2)==target;
}
fn ac_b(p,link,target) {
    let inst=ac_u32(p);
    return (inst>>26)==5+32*link && p+((inst<<38)>>36)==target;
}
fn ac_wide(p,reg) {
    let low=ac_u32(p);let high=ac_u32(p+4);
    if (low&0xffe0001f)!=(0xd2800000|reg) || (high&0xffe0001f)!=(0xf2a00000|reg) {return -1;}
    return ((low>>5)&65535)|(((high>>5)&65535)<<16);
}
fn ac_mmap(p) {
    return load64(p)==0xd2800062d2800000 && load64(p+8)==0x92800004d2800443
        && load64(p+16)==0xd2801bc8d2800005 && ac_u32(p+24)==0xd4000001;
}

// The length and next ID are unsigned 32-bit loads. Each failure branch
// must target the shared process exit before a guest address can be used.
fn ac_range(p,h,w) {
    return ac_u32(p)==(0xd368fc09|(h<<5)) && load64(p+4)==0xeb0a013fb9400a6a && ac_cond(p+12,2,65536)
        && load64(p+16)==0xf940018d8b09126c && ac_u32(p+24)==0xeb1f01bf && ac_cond(p+28,0,65536)
        && ac_u32(p+32)==0xb940098a && ac_u32(p+36)==(0xd3409c0b|(h<<5))
        && ac_u32(p+40)==0xeb0b014a && ac_cond(p+44,3,65536)
        && ac_u32(p+48)==(0xeb00015f|(w<<16)) && ac_cond(p+52,3,65536)
        && ac_u32(p+56)==(0x8b0b01a0|h);
}
