// Proofs of executable KDF helpers. These cover the byte transforms and
// block arithmetic independently of SHA compression and of any test vectors.
import "../kdf.flex";

// For every 8-byte slice of K0, using the inner pad as the input to the
// second transform gives exactly the outer pad of the original key.
requires writable_bytes(p,8);
reads bytes(p,8);
modifies bytes(p,8);
ensures result==(old(load64(p))^0x3636363636363636);
ensures load64(p)==(old(load64(p))^0x5c5c5c5c5c5c5c5c);
fn cr_prove_hmac_pads(p) {
    let inner=cr_hmac_pad_word(p,0);
    assert load64(p)==inner;
    cr_hmac_pad_word(p,1);
    return inner;
}

// For SHA-256 this is one whole fold, for SHA-512 one of two disjoint
// halves. In both cases only the accumulator may change.
requires writable_bytes(t,32) && readable_bytes(u,32);
requires disjoint_bytes(t,32,u,32);
reads bytes(t,32),bytes(u,32);
modifies bytes(t,32);
ensures load64(t)==(old(load64(t))^old(load64(u)));
ensures load64(t+8)==(old(load64(t+8))^old(load64(u+8)));
ensures load64(t+16)==(old(load64(t+16))^old(load64(u+16)));
ensures load64(t+24)==(old(load64(t+24))^old(load64(u+24)));
fn cr_prove_pbkdf2_fold(t,u) {
    return cr_pbkdf2_xor32(t,u);
}

// A partial final block copies exactly the remaining bytes. Every other
// copy advances by a full digest without exceeding the caller's span.
requires d==32 || d==64;
requires offset>=0 && offset<outlen && outlen<=274877906880;
ensures result>0 && result<=d;
ensures offset+result>offset && offset+result<=outlen;
ensures offset+result==outlen || result==d;
fn cr_prove_kdf_take(d,offset,outlen) {
    return cr_kdf_take(d,outlen-offset);
}

// Each non-final step above advances by d, giving the next block number.
requires d==32 || d==64;
requires offset>=0 && offset<274877906880;
ensures result==1;
fn cr_prove_kdf_stride(d,offset) {
    return cr_kdf_index(d,offset+d)-cr_kdf_index(d,offset);
}

requires d==32 || d==64;
ensures (result!=0)==(outlen>=0 && ((d==32 && outlen<=8160) || (d==64 && outlen<=16320)));
fn cr_prove_hkdf_length(d,outlen) {return cr_hkdf_length(d,outlen);}

requires d==32 || d==64;
ensures (result!=0)==(iterations>0 && outlen>0 &&
    ((d==32 && outlen<=137438953440) || (d==64 && outlen<=274877906880)));
fn cr_prove_pbkdf2_length(d,iterations,outlen) {
    return cr_pbkdf2_length(d,iterations,outlen);
}

// A legal offset yields a nonzero, losslessly encoded block number.
requires d==32 || d==64;
requires offset>=0 && offset<outlen;
requires writable_bytes(p,1);
reads bytes(p,1);
modifies bytes(p,1);
ensures result==0 || (result>=1 && result<=255 && load8(p)==result);
ensures result==0 || d!=32 || ((result-1)*32<=offset && offset<result*32);
ensures result==0 || d!=64 || ((result-1)*64<=offset && offset<result*64);
ensures result!=0 || outlen>255*d;
fn cr_prove_hkdf_counter(d,offset,outlen,p) {
    if !cr_hkdf_length(d,outlen) {return 0;}
    return cr_hkdf_counter(p,d,offset);
}

requires d==32 || d==64;
requires offset>=0 && offset<outlen;
requires writable_bytes(p,4);
reads bytes(p,4);
modifies bytes(p,4);
ensures result==0 || (result>=1 && result<=0xffffffff);
ensures result==0 || d!=32 || ((result-1)*32<=offset && offset<result*32);
ensures result==0 || d!=64 || ((result-1)*64<=offset && offset<result*64);
ensures result==0 || result==((load8(p)<<24)|(load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3));
ensures result!=0 || outlen>0xffffffff*d;
fn cr_prove_pbkdf2_counter(d,offset,outlen,p) {
    if !cr_pbkdf2_length(d,1,outlen) {return 0;}
    return cr_pbkdf2_counter(p,d,offset);
}

// All calls use at most a previous SHA-512 digest and a one-byte counter
// in addition to the variable-length message. Validate the early rejection
// path before key preparation and before any result is published.
requires d==32 || d==64;
requires extra>=0 && extra<=65;
reads nothing;
modifies nothing;
ensures !result || (key>=0 && kn>=0 && key<=0x7fffffffffffffff-kn && (kn==0 || key>0));
ensures !result || (msg>=0 && n>=0 && msg<=0x7fffffffffffffff-n && (n==0 || msg>0));
ensures !result || (out>=0 && outlen>=0 && out<=0x7fffffffffffffff-outlen && (outlen==0 || out>0));
ensures !result || kn==0 || outlen==0 || key+kn<=out || out+outlen<=key;
ensures !result || n==0 || outlen==0 || msg+n<=out || out+outlen<=msg;
ensures !result || d==64 || (kn<0x2000000000000000 && n+64+extra>=0 && n+64+extra<0x2000000000000000);
fn cr_prove_kdf_inputs(d,key,kn,msg,n,extra,out,outlen) {
    return cr_kdf_inputs(d,key,kn,msg,n,extra,out,outlen);
}

// Workspace size follows the actual SHA context size. In both variants a
// full key pad fits before the PRK, and the counter fits after it.
requires d==32 || d==64;
reads nothing;
modifies nothing;
ensures result>0 && result<=4096;
fn cr_prove_kdf_workspace(d) {
    let s=cr_kdf_ctx_size(d);
    let size=cr_kdf_size(d);
    let pad=3*s;
    let mac=pad+d;
    let prk=mac+d;
    let counter=prk+d;
    assert s>0 && s<2*s && 2*s<pad;
    assert pad<mac && mac<prk && prk<counter;
    assert pad+2*d<=prk && counter+4==size;
    return size;
}
