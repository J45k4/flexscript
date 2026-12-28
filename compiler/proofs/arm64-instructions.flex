// Bounded little-endian instruction writer for the AArch64 emitter proofs.
// The production encoder supplies each word, including its branch condition.
import "../../lib/arm64-code.flex";
global output_size=0;

fn a64_ins(word) {
    store8(output_size,word);store8(output_size+1,word>>8);
    store8(output_size+2,word>>16);store8(output_size+3,word>>24);
    output_size=output_size+4;return 0;
}

// Resolve the local forward branch in the bounded writer. Its target
// must match the independent decoder, including PC and condition.
fn a64_cond(condition) {
    let at=output_size;a64_ins(0x54000000|condition);return at;
}
fn a64_patch_cond(at,to) {
    let end=output_size;output_size=at;
    a64_ins(arm64_word_cond(to-at,load8(at)&15));output_size=end;return 0;
}
