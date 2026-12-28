// Contracts on the executable loader. No syscall, cryptographic result
// or external contract is assumed by these roots.
import "../keys.flex";

// Exercise the public rejection paths themselves. Even readable input
// memory is unnecessary when these lengths are out of range.
requires n<=0 || n>65536;
reads nothing;
modifies nothing;
ensures result==0;
fn skey_prove_reject_size(input,n,pass,pn,out) {
    return ssh_key_parse(input,n,pass,pn,out);
}

requires pn>1048576;
reads nothing;
modifies nothing;
ensures result==0;
fn skey_prove_reject_pass(path,pass,pn,out) {
    return ssh_key_load(path,pass,pn,out);
}

reads nothing;
modifies nothing;
ensures result==(n>=1 && n<=65536);
ensures !result || (n+1>n && n+1<=65537);
fn skey_prove_limit(n) {return skey_size(n);}

reads nothing;
modifies nothing;
ensures result==(out>0 && out+32>out && pass>=0 && n>=0 && n<=1048576
    && (n==0 || (pass>0 && pass+n>pass && (pass+n<=out || out+32<=pass))));
fn skey_prove_output(pass,n,out) {return skey_output(pass,n,out);}

// Each derivation requests exactly two blocks of the same cost.
reads nothing;
modifies nothing;
ensures result==(rounds>=1 && rounds<=256);
ensures !result || (rounds*2>=2 && rounds*2<=512);
fn skey_prove_cost(rounds) {return skey_bcrypt_cost(rounds);}

requires rounds<1 || rounds>256;
reads nothing;
modifies nothing;
ensures result==0;
fn skey_prove_reject_cost(pass,pn,salt,rounds,out) {
    return skey_bcrypt_pbkdf(pass,pn,salt,rounds,out);
}

// The header words below spell out all bytes independently of the name
// comparisons and uint32 reads in the parser. Includes the NUL in the
// magic, the empty options for "none", the exact nested bcrypt lengths
// and the full big-endian cost. The 16 salt bytes are unconstrained.
requires n>=0 && n<=65536 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result==0 || result==8 || result==16;
fn skey_prove_profile(n) {
    let p=4096;
    let magic=n>=234 && load64(p)==0x2d6873736e65706f && load64(p+7)==0x0031762d79656b2d;
    let plain=magic && load64(p+15)==0x656e6f6e04000000 && load64(p+23)==0x656e6f6e04000000
        && (load64(p+31)&0xffffffff)==0;
    let locked=magic && n>=274 && load64(p+15)==0x327365610a000000
        && load64(p+23)==0x00007274632d3635 && load64(p+31)==0x7470797263620600
        && load64(p+39)==0x1000000018000000 && load8(p+63)==0 && load8(p+64)==0
        && ((load8(p+65)==0 && load8(p+66)>0) || (load8(p+65)==1 && load8(p+66)==0));
    let block=skey_profile(p,n);
    assert (block==8)==plain;
    assert (block==16)==locked;
    return block;
}

// Exactly one 51-byte "ssh-ed25519" blob, with 32 public bytes.
requires readable_bytes(p,27);
reads bytes(p,27);
modifies nothing;
ensures result==(load64(p)==0x3300000001000000 && load64(p+8)==0x2d6873730b000000
    && load64(p+16)==0x0039313535326465 && load8(p+24)==0 && load8(p+25)==0 && load8(p+26)==32);
fn skey_prove_public(p) {return skey_public(p);}

requires block==8 || block==16;
requires n>=0 && n<=65536;
ensures result==(declared==n && n>=131 && ((block==8 && n%8==0) || (block==16 && n%16==0)));
ensures !result || (n>=136 && (block!=16 || n>=144));
fn skey_prove_private_size(declared,n,block) {return skey_private_size(declared,n,block);}

// Fixed model addresses, arbitrary contents. Compare both checkints and
// every duplicated byte, including the private key's second 32-byte half.
requires readable_bytes(4096,127) && readable_bytes(8192,51);
reads bytes(4096,127),bytes(8192,51);
modifies nothing;
ensures result==((forall i in 0..4: load8(4096+i)==load8(4100+i))
    && (forall j in 0..51: load8(4104+j)==load8(8192+j))
    && (load64(4155)&0xffffffff)==0x40000000
    && (forall k in 0..32: load8(4191+k)==load8(8211+k)));
fn skey_prove_inner() {return skey_inner(4096,8192);}

requires block==8 || block==16;
requires comment>=0 && comment<=0xffffffff && remaining>=0 && remaining<=65536;
ensures result==(remaining>=comment && remaining<comment+block);
ensures !result || (remaining-comment>=0 && remaining-comment<=15);
fn skey_prove_tail(comment,remaining,block) {
    return skey_tail_size(comment,remaining,block);
}

// Exact padding sequence, including zero padding on an aligned record.
requires n>=0 && n<8 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(forall j in 0..7: j>=n || load8(p+j)==j+1);
fn skey_prove_padding(p,n) {return skey_padding(p,n);}

// This branch consumes a complete eight-byte prefix before its tail.
requires n>=8 && n<16 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(forall j in 0..15: j>=n || load8(p+j)==j+1);
fn skey_prove_padding_long(p,n) {return skey_padding(p,n);}

// Verify the only seed publication step on symbolic inputs at four
// disjoint model addresses. A mismatch preserves every destination byte.
requires writable_bytes(4096,32) && readable_bytes(8192,32);
requires readable_bytes(12288,32) && readable_bytes(16384,32);
reads bytes(4096,32),bytes(8192,32),bytes(12288,32),bytes(16384,32);
modifies bytes(4096,32);
ensures result==(forall i in 0..32: load8(12288+i)==load8(16384+i));
ensures !result || (forall j in 0..32: load8(4096+j)==old(load8(8192+j)));
ensures result || (forall k in 0..32: load8(4096+k)==old(load8(4096+k)));
fn skey_prove_release() {return skey_release(4096,8192,12288,16384);}

// Verify the exact stat fields and mode allowlist for any effective uid.
requires readable_bytes(st,56);
reads bytes(st,56);
modifies nothing;
ensures result==(load64(st+16)==1 && (load64(st+24)&0xffffff7f)==0x8100
    && ((load64(st+24)>>32)&0xffffffff)==uid && load64(st+48)>0 && load64(st+48)<=65536);
fn skey_prove_file(st,uid) {return skey_file_meta(st,uid);}

// An arbitrary kernel result can only advance within the declared file.
// The extra byte reserved for detecting growth never enters the parser.
requires left>=0 && left<=65536;
ensures result>= -1 && result<=left;
ensures (result==0)==(got==0 || got== -4);
ensures (result>0)==(got>0 && got<=left);
ensures result<=0 || (result==got && left+1-result>=1 && left+1-result<=65537);
fn skey_prove_read(left,got) {return skey_read_count(left,got);}

// A carry out of the low 64 bits increments the high half, even when
// the whole IV wraps. The format bounds the number of blocks to 4096.
requires writable_bytes(p,16);
reads bytes(p,16);
modifies bytes(p,16);
fn skey_prove_counter(p) {
    let hi=cr_load64be(p);
    let lo=cr_load64be(p+8);
    skey_counter(p);
    let next_hi=cr_load64be(p);
    let next_lo=cr_load64be(p+8);
    assert next_lo==lo+1;
    assert next_hi==hi+(lo== -1);
    return 0;
}

// Check every independent bcrypt_pbkdf scatter position. Even and odd
// output bytes come from the corresponding numbered accumulators.
requires i>=0 && i<24;
requires writable_bytes(4096,48) && readable_bytes(8192,64);
reads bytes(4096,48),bytes(8192,64);
modifies bytes(4096+2*i,2);
ensures load8(4096+2*i)==old(load8(8192+i));
ensures load8(4097+2*i)==old(load8(8224+i));
fn skey_prove_interleave(i) {return skey_bcrypt_pair(4096,8192,i);}

// Arbitrary S-box contents. All four indices remain in their own box.
requires readable_bytes(w,8336);
reads bytes(w+144,8192);
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures result==((((load64(w+8*(18+((x>>24)&255))) + load64(w+8*(274+((x>>16)&255))))
    ^ load64(w+8*(530+((x>>8)&255)))) + load64(w+8*(786+(x&255)))) & 0xffffffff);
fn skey_prove_blowfish_f(w,x) {return skey_bf_f(w,x);}
