// Native host runner. Verify the shipped sources, then check disposable
// source edits for concrete replay at the expected root. Never run a mutant.
import "lib/arm64-proofs.flex";
import "../compiler/backends/arm64-layout.flex";

fn ap_roots() {
    let mark=h_mark();
    let out=tn_verify("compiler/proofs/arm64.flex",0);
    h_print(1,out);
    let roots=h_args("arm64_prove_page","arm64_prove_size","arm64_order",
        "arm64_distinct","arm64_prove_separation","arm64_prove_headers");
    h_add(roots,"arm64_prove_frame");h_add(roots,"arm64_prove_slot");h_add(roots,"arm64_prove_object_slot");
    h_add(roots,"arm64_same");h_add(roots,"arm64_prove_address");h_add(roots,"arm64_prove_resolution");
    h_add(roots,"a64_patch_range");h_add(roots,"a64_store_pair");h_add(roots,"a64_patch_pair");
    h_add(roots,"arm64_u32");h_add(roots,"arm64_prove_start");h_add(roots,"arm64_prove_prologue");
    h_add(roots,"arm64_prove_return");h_add(roots,"arm64_prove_object_leaf");
    tn_expect_roots(out,roots);
    h_reset(mark);return 0;
}
// Check boundary writes against sentinel words. A rejected record must
// leave both instructions and the surrounding bytes untouched.
fn ap_records() {
    let code=h_take(32)+8;
    let i= -8;while i<24 {store64(code+i,-1);i=i+8;}
    t_assert(a64_patch_pair(code,16,65536,0,15,131088),"first data site");
    t_assert(a64_patch_pair(code,16,65544,9,-1,131088),"last guard site");
    let first=load64(code);let last=load64(code+8);
    t_assert(first==0x91003c0090000080 && last==0x9100012990000109,"unexpected linked instructions");
    t_assert(!a64_patch_pair(code,16,65532,0,0,131088) &&
        !a64_patch_pair(code,16,65537,0,0,131088) &&
        !a64_patch_pair(code,16,65548,0,0,131088),"patch outside aligned instruction span");
    t_assert(!a64_patch_pair(code,16,65536,10,16,131088) &&
        !a64_patch_pair(code,16,65536,9,0,131088) &&
        !a64_patch_pair(code,16,65536,0,-1,131088) &&
        !a64_patch_pair(code,16,65536,18,0,131088),"bad relocation register or symbol");
    t_assert(load64(code-8)== -1 && load64(code)==first && load64(code+8)==last &&
        load64(code+16)== -1,"relocation escaped the destination or wrote on rejection");
    return 0;
}

fn suite(compiler) {
    tn_init(compiler);ap_records();
    let timeout=ap_prepare();
    ap_roots();
    let layout="arm64-layout.flex";let guard="arm64-guard.flex";
    let image="arm64-image.flex";let frames="arm64-frames.flex";
    h_save(h_join(t_work,"program-headers.flex"),h_read("compiler/proofs/program-headers.flex"));
    ap_change(image,layout,"0x100b70003","0x100b70002","arm64_prove_headers");
    ap_change(image,layout,"p,1,5,65536","p,1,7,65536","arm64_prove_headers");
    ap_change(image,layout,"0x6474e551,6,0","0x6474e551,7,0","arm64_prove_headers");
    ap_change(image,layout,"(n+65535)&(-65536)","(n+32767)&(-65536)","arm64_prove_page");
    ap_change(image,layout,"slot+2-object","slot+1-object","arm64_prove_slot");
    let reloc="arm64-relocations.flex";
    ap_change(reloc,layout,"target&4095","target&2047","arm64_prove_address");
    ap_change(reloc,layout,"(target>>12)-(site>>12)","(target>>12)-((site+4)>>12)","arm64_prove_address");
    // Pin only this negative control to the first byte past a 16-byte
    // data segment. The positive profile covers arbitrary legal images.
    let boundary=h_replace(h_read(h_join("compiler/proofs",reloc)),
        "requires end>65536 && end<=268435456;",
        "requires end==65544 && size==131088 && site==65536 && reg==10 && symbol==16;");
    ap_replay(boundary,layout,"target>=size","target>size","arm64_prove_resolution");
    ap_change(reloc,layout,"store64(p,pair)","store64(p,pair+1)","a64_store_pair");
    ap_change(frames,guard,"entry-output_size,0","failure-output_size,0","arm64_prove_start");
    ap_change(frames,guard,"0xf100201f","0xf1001c1f","arm64_prove_start");
    ap_change(frames,guard,"failure-output_size,0","failure-output_size,1","arm64_prove_start");
    ap_change(frames,guard,"arm64_word_movz(2,1)","arm64_word_movz(2,3)","arm64_prove_start");
    ap_change(frames,guard,"0xf81f83a9","0xf81f03a9","arm64_prove_prologue");
    ap_change(frames,guard,"0xf85f83aa","0xf85f03aa","arm64_prove_return");
    ap_change(frames,guard,"arm64_word_cond(20,0)","arm64_word_cond(20,1)","arm64_prove_return");
    h_timeout=timeout;return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
