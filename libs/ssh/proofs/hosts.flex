// Contracts over the production host-file reader and decision functions.
// The imported line and field readers also prove loop and delimiter bounds.
import "../hosts.flex";

// Only ASCII letters fold. The matching byte in the lookup name has
// already been folded. '?' consumes exactly one byte at this step.
requires a>=0 && a<=255 && b>=0 && b<=255;
ensures result==(a==b || (a>=65 && a<=90 && b==a+32) || (b>=65 && b<=90 && a==b+32));
fn shost_prove_fold(a,b) {return shost_fold(a)==shost_fold(b);}

requires a>=0 && a<=255 && b>=0 && b<=255;
requires b<65 || b>90;
ensures result==(a==63 || a==b || (a>=65 && a<=90 && b==a+32));
fn shost_prove_literal(a,b) {return shost_literal(a,b);}

ensures !result || (c>32 && c<127 && c!=33 && c!=35 && c!=42 && c!=44 &&
    c!=63 && c!=64 && c!=91 && c!=93 && c!=124);
fn shost_prove_host_char(c) {return shost_host_char(c);}

// A matching exclusion wins in either order for two arbitrary patterns.
requires state>=-1 && state<=1;
ensures result>=-1 && result<=1;
ensures (result<0)==(state<0 || (a && neg_a) || (b && neg_b));
ensures (result>0)==(state>=0 && (state==1 || a || b) && !(a && neg_a) && !(b && neg_b));
fn shost_prove_veto(state,a,neg_a,b,neg_b) {
    let updated=shost_merge(state,a,neg_a);
    return shost_merge(updated,b,neg_b);
}

// Check the entire SSH wire header for arbitrary lengths, including
// truncated inputs. A 51-byte key contains no suffix beyond its 32 bytes.
requires n>=0 && n<=12288 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n==51 && load8(p)==0 && load8(p+1)==0 && load8(p+2)==0 && load8(p+3)==11
    && load8(p+4)==115 && load8(p+5)==115 && load8(p+6)==104 && load8(p+7)==45
    && load8(p+8)==101 && load8(p+9)==100 && load8(p+10)==50 && load8(p+11)==53
    && load8(p+12)==53 && load8(p+13)==49 && load8(p+14)==57
    && load8(p+15)==0 && load8(p+16)==0 && load8(p+17)==0 && load8(p+18)==32);
fn shost_prove_blob(p,n) {return shost_ed_blob(p,n);}

// Two disjoint model buffers with fully symbolic contents. Check an
// arbitrary scan prefix and the exact 32-byte comparison at wire offset 19.
requires readable_bytes(4096,51) && readable_bytes(8192,32);
reads bytes(4096,51),bytes(8192,32);
modifies nothing;
ensures result>=-3 && result<=1;
ensures (result==-3)==(prior< -2 || prior>1 || kind<0 || kind>1 || matched<0 ||
    matched>1 || marker<0 || marker>2);
ensures result==-3 || ((result==0)==(prior==0 && matched==0));
ensures result==-3 || ((result==-2)==(prior==-2 ||
    (marker==1 && kind==1 && matched==1 && (forall i in 0..32: load8(4115+i)==load8(8192+i)))));
ensures result<=-2 || ((result==1)==(prior==1 || (marker==0 && matched==1 && kind==1 &&
    (forall i in 0..32: load8(4115+i)==load8(8192+i)))));
fn shost_prove_decision(prior,marker,matched,kind) {
    let same=crypto_equal(4115,8192,32);
    assert same==(forall j in 0..32: load8(4115+j)==load8(8192+j));
    return shost_decide(prior,marker,matched,kind,4096,8192);
}

// On rejection the single-key loader's publication step leaves every
// destination byte unchanged, including for unexpected status values.
requires readable_bytes(4096,51) && writable_bytes(8192,32);
reads bytes(4096,51),bytes(8192,32);
modifies bytes(8192,32);
ensures result==(valid==1);
ensures !result || (forall i in 0..32: load8(8192+i)==old(load8(4115+i)));
ensures result || (forall i in 0..32: load8(8192+i)==old(load8(8192+i)));
fn shost_prove_output(valid) {return shost_store_key(4096,8192,valid);}

// Framing and exact boundaries of the two encoded 20-byte fields.
requires n>=0 && n<=16384 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n==3+28+1+28 && load8(p)==124 && load8(p+1)==49 &&
    load8(p+2)==124 && load8(p+3+28)==124);
fn shost_prove_hash_form(p,n) {return shost_hash_form(p,n);}

// Both HMAC inputs, including the longest bracketed name, fit complete
// SHA-1 blocks, one padding bit and the final eight-byte bit count.
requires name_len>=1 && name_len<=263;
ensures result>=64+name_len+9 && result<64+name_len+9+64;
ensures (result&63)==0 && result<=384;
fn shost_prove_padding(name_len) {return shost_padded(64+name_len);}

// Prove the selector independently from the word addition.
ensures result==((b&c)|((~b)&d));
fn shost_prove_choose(b,c,d) {return cr_sha2_ch(b,c,d);}

requires t>=0 && t<80;
ensures t>=20 || result==((b&c)^((~b)&d))+0x5a827999;
ensures t<20 || t>=40 || result==(b^c^d)+0x6ed9eba1;
ensures t<40 || t>=60 || result==((b&c)^(b&d)^(c&d))+0x8f1bbcdc;
ensures t<60 || result==(b^c^d)+0xca62c1d6;
fn shost_prove_mix(t,b,c,d) {return shost_mix(t,b,c,d);}

requires t>=0 && t<16;
requires readable_bytes(p,64) && writable_bytes(w,128);
reads bytes(p,64),bytes(w,128);
modifies bytes(w+8*t,8);
ensures load64(w+8*t)==result && result>=0 && result<=0xffffffff;
ensures forall i in 0..4: ((result>>(24-8*i))&255)==old(load8(p+4*t+i));
fn shost_prove_input(w,p,t) {return shost_word(w,p,t);}

requires t>=16 && t<80 && writable_bytes(w,128);
reads bytes(w,128);
modifies bytes(w+8*(t&15),8);
ensures load64(w+8*(t&15))==result && result>=0 && result<=0xffffffff;
fn shost_prove_expand(w,t) {
    let word=load64(w+8*((t-16)&15))^load64(w+8*((t-3)&15))
        ^load64(w+8*((t-8)&15))^load64(w+8*((t-14)&15));
    let next=shost_word(w,0,t);
    assert next==(((word<<1)&0xffffffff)|((word>>31)&1));
    return next;
}

// An interrupt is the only result that retries. The one extra byte at
// or across the size boundary always rejects, even at the exact limit.
requires left>=0 && left<=1048576;
ensures result>=-1 && result<=left;
ensures (result==left)==(got==-4);
ensures (result>=0 && result<left)==(got>0 && got<=left);
ensures result<0 || got==-4 || result+got==left;
fn shost_prove_read(left,got) {return shost_read_left(left,got);}

// Check the Linux x86-64 file type and both size limits, and reserve
// space for the size prefix and the extra byte used to check EOF.
requires limit==65536 || limit==1048576;
requires readable_bytes(st,56);
reads bytes(st,56);
modifies nothing;
ensures result>=0 && result<=limit && result+9>result;
ensures (result!=0)==((load8(st+25)&240)==128 && load64(st+48)>0 && load64(st+48)<=limit);
ensures !result || result==load64(st+48);
fn shost_prove_file(st,limit) {return shost_file_size(st,limit);}

// Two symbolic 144-byte stat records. The expected size and both seconds
// and nanoseconds of the modification and change timestamps must match.
requires readable_bytes(4096,288);
reads bytes(4096,288);
modifies nothing;
ensures result==(load64(4288)==n && load64(4184)==load64(4328) && load64(4192)==load64(4336)
    && load64(4200)==load64(4344) && load64(4208)==load64(4352));
fn shost_prove_stable(n) {return shost_file_stable(4096,n);}
