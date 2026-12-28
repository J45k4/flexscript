// The SHA-512 compression, ring, length and padding contracts in
// crypto/proofs/sha2.flex apply unchanged to 128-byte SHA-384 blocks.
import "../../crypto/kdf.flex";

requires writable_bytes(p,64);
reads bytes(p,64);
modifies bytes(p,64);
ensures load64(p)==0xcbbb9d5dc1059ed8 && load64(p+8)==0x629a292a367cd507;
ensures load64(p+16)==0x9159015a3070dd17 && load64(p+24)==0x152fecd8f70e5939;
ensures load64(p+32)==0x67332667ffc00b31 && load64(p+40)==0x8eb44a8768581511;
ensures load64(p+48)==0xdb0c2e0d64f98fa7 && load64(p+56)==0x47b5481dbefa4fa4;
fn nt_prove_sha384_initial_words(p) {return cr_sha384_iv(p);}

// Every output byte is the corresponding big-endian byte of the first
// six words. Even reading either of the last two words is outside the frame.
requires readable_bytes(4096,48) && writable_bytes(8192,48);
reads bytes(4096,48),bytes(8192,48);
modifies bytes(8192,48);
ensures result==48;
ensures forall i in 0..48: load8(8192+i)==old(load8(4096+(i^7)));
fn nt_prove_sha384_digest() {return cr_sha2_emit(4096,8192,48);}

requires d==32 || d==48 || d==64;
requires p>0 && p<=0x7fffffffffffffff-984 && readable_bytes(p,8);
requires load64(p)==0x5348413200000060;
reads bytes(p,8);
modifies nothing;
ensures result==(d==48);
fn nt_prove_sha384_variant(p,d) {return cr_sha2_live_digest(p,d);}

requires d==32 || d==48 || d==64;
ensures result==1;
fn nt_prove_sha384_workspace(d) {
    let block=cr_sha2_block(d);
    let s=cr_kdf_ctx_size(d);
    let pad=3*s;
    let prk=cr_kdf_prk_offset(d);
    let size=cr_kdf_size(d);
    assert s>=792 && s<=984;
    assert (d==32 && block==64) || (d!=32 && block==128);
    assert pad+2*d<=prk && pad+block==prk;
    assert prk+d+4==size && size<=4096;
    assert d!=48 || (s==984 && block==128 && size==3132);
    return 1;
}

ensures result==(n>=0 && n<=12240);
fn nt_prove_hkdf384_limit(n) {return cr_hkdf_length(48,n);}

requires offset>=0 && offset<n && n<=12240;
ensures result>=1 && result<=48;
ensures offset+result<=n && (offset+result==n || result==48);
fn nt_prove_hkdf384_step(offset,n) {return cr_kdf_take(48,n-offset);}

// Expansion enters this helper only at the start of a digest block.
requires block>=0 && block<255;
requires writable_bytes(p,1);
reads bytes(p,1);
modifies bytes(p,1);
ensures result==block+1 && load8(p)==block+1;
fn nt_prove_hkdf384_counter(block,p) {return cr_hkdf_counter(p,48,48*(block&255));}

ensures result==(iterations>0 && n>0 && n<=206158430160);
fn nt_prove_pbkdf384_limit(iterations,n) {return cr_pbkdf2_length(48,iterations,n);}
