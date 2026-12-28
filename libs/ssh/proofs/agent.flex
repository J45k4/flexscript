// Contracts over the live agent codec and I/O decisions. No OS, clock or
// cryptographic result is supplied by a trusted external contract.
import "../agent.flex";

ensures (result!=0)==(now>=0 && ms>0 && ms<=2147483647 && now<=0x7fffffffffffffff-ms*1000000);
ensures !result || result==now+ms*1000000;
fn sa_prove_deadline(now,ms) {return sa_deadline(now,ms);}

ensures result>=0 && result<=2147483647000000;
ensures (result!=0)==(now>=0 && now<end && end-now<=2147483647000000);
ensures !result || result==end-now;
fn sa_prove_remaining(end,now) {return sa_remaining(end,now);}

requires left>0 && left<=262148;
ensures result>= -1 && result<=left;
ensures (result==0)==(got== -4 || got== -11);
ensures (result>0)==(got>0 && got<=left);
ensures result<=0 || (result==got && left-result>=0 && left-result<left);
fn sa_prove_transfer(left,got) {return sa_advance(left,got);}

ensures result==((op==11 && n>=5 && n<=262144) || (op==13 && n==88)
    || ((op==11 || op==13) && n==1));
fn sa_prove_reply_size(op,n) {return sa_reply_size(op,n);}

ensures (result!=0)==(n>=0 && n<=262080);
ensures !result || (result==68+n && result>=68 && result-4<=262144 && result<=88+n);
fn sa_prove_sign_size(n) {return sa_sign_size(n);}

// Check the four byte loads and bound the whole field, including the
// exact-fit and empty cases. The wire length is an arbitrary unsigned u32.
requires n>=0 && n<4;
reads nothing;
modifies nothing;
ensures !result;
fn sa_prove_short_string(p,n) {return sa_string_size(p,n);}

requires remaining>=0 && remaining<=262140 && readable_bytes(p,4);
requires ((load8(p)<<24)|(load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3))<=remaining;
reads bytes(p,4);
modifies nothing;
ensures result>=4;
ensures result-4<=remaining;
ensures result==4+((load8(p)<<24)|(load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3));
fn sa_prove_string(p,remaining) {return sa_string_size(p,remaining+4);}

requires remaining>=0 && remaining<=262140 && readable_bytes(p,4);
requires ((load8(p)<<24)|(load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3))>remaining;
reads bytes(p,4);
modifies nothing;
ensures !result;
fn sa_prove_oversized_string(p,remaining) {return sa_string_size(p,remaining+4);}

// A public key can be selected only for the exact algorithm, length and
// blob extent. Bytes of the public point remain arbitrary at this layer.
requires p>0 && n>=0 && n<=262144 && p<=0x7fffffffffffffff-n && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>= -1 && result<=1;
ensures (result==1)==(n==51 && load64(p)==0x2d6873730b000000
    && load64(p+8)==0x0039313535326465 && load8(p+16)==0 && load8(p+17)==0 && load8(p+18)==32);
ensures result!=1 || (p+19>p && p+19+32==p+n);
fn sa_prove_key(p,n) {return sa_key_kind(p,n);}

// The list header bounds the maximum number of iterations even when
// the agent claims an excessive count. Every valid index is zero-based.
requires n>=0 && n<=262144 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>0 && result<=2048 && index>=0 && index<result);
ensures !result || (n>=5 && load8(p)==12 && load8(p+1)==0 && load8(p+2)==0
    && result==load8(p+3)*256+load8(p+4));
ensures result || n<5 || load8(p)!=12 || load8(p+1)!=0 || load8(p+2)!=0
    || load8(p+3)*256+load8(p+4)>2048 || index<0 || index>=load8(p+3)*256+load8(p+4);
fn sa_prove_count(p,n,index) {return sa_identity_count(p,n,index);}

// Check all 24 header bytes of the sign reply independently, for every
// truncation and any suffix. Signature verification follows this gate.
requires p>0 && n>=0 && n<=262144 && p<=0x7fffffffffffffff-n && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n==88 && load64(p)==0x000000530000000e
    && load64(p+8)==0x3264652d6873730b && load64(p+16)==0x4000000039313535);
ensures !result || (p+24>p && p+24+64==p+n);
fn sa_prove_signature(p,n) {return sa_signature(p,n);}

// Check the actual algorithm literal, then the encoding of every byte
// of the request prefix for arbitrary algorithm and public-key bytes.
reads nothing;
modifies nothing;
fn sa_prove_algorithm() {
    let name=sa_algorithm();
    assert load64(name)==0x353264652d687373 && load64(name+3)==0x393135353264652d;
    return 0;
}

requires writable_bytes(4096,64) && readable_bytes(8192,32) && readable_bytes(16384,11);
requires n>=0 && n<=262080;
reads bytes(4096,64),bytes(8192,32),bytes(16384,11);
modifies bytes(4096,64);
ensures result==4160;
ensures load8(4100)==13;
ensures forall i in 0..11: load8(4109+i)==old(load8(16384+i));
ensures forall i in 0..32: load8(4124+i)==old(load8(8192+i));
fn sa_prove_sign_header(n) {
    let data=sa_sign_header(4096,8192,n,16384);
    let size=cr_load32be(4096);let blob=cr_load32be(4101);
    let alg=cr_load32be(4105);let key=cr_load32be(4120);
    let msg=cr_load32be(4156);
    assert size==64+n && blob==51 && alg==11 && key==32 && msg==n;
    assert data+n+4==4096+size+4;
    return data;
}

// Model any verification outcome and any clock reading. Only an explicit
// success before expiry can publish bytes. Every rejection preserves all
// destination bytes. The two fixed buffers have arbitrary initial contents.
requires writable_bytes(4096,32) && readable_bytes(8192,32);
reads bytes(4096,32),bytes(8192,32);
modifies bytes(4096,32);
ensures result==(valid==1 && now>=0 && now<end && end-now<=2147483647000000);
ensures !result || (forall i in 0..32: load8(4096+i)==old(load8(8192+i)));
ensures result || (forall i in 0..32: load8(4096+i)==old(load8(4096+i)));
fn sa_prove_publish_key(valid,end,now) {return sa_publish(4096,8192,32,valid,end,now);}

requires writable_bytes(4096,64) && readable_bytes(8192,64);
reads bytes(4096,64),bytes(8192,64);
modifies bytes(4096,64);
ensures result==(valid==1 && now>=0 && now<end && end-now<=2147483647000000);
ensures !result || (forall i in 0..64: load8(4096+i)==old(load8(8192+i)));
ensures result || (forall i in 0..64: load8(4096+i)==old(load8(4096+i)));
fn sa_prove_publish_signature(valid,end,now) {return sa_publish(4096,8192,64,valid,end,now);}
