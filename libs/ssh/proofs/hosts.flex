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

// Both markers must match byte for byte, including '@' and the suffix.
requires n>=0 && n<=16384 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result== -1 || result==1 || result==2;
ensures (result==1)==(n==8 && load64(p)==0x64656b6f76657240);
ensures (result==2)==(n==15 && load64(p)==0x75612d7472656340
    && load64(p+7)==0x797469726f687475);
fn shost_prove_marker(p,n) {return shost_marker(p,n);}

// Compare every byte, including the algorithm and length. A short or long
// record cannot equal a key even if all the bytes of a prefix are equal.
requires readable_bytes(4096,51) && readable_bytes(8192,51);
reads bytes(4096,51),bytes(8192,51);
modifies nothing;
ensures result==(n==51 && (forall i in 0..51: load8(4096+i)==load8(8192+i)));
fn shost_prove_same(n) {return shost_same(4096,n,8192,51);}

// Unequal extents always reject before reading either key, including for
// variable-length RSA keys or an ordinary key beside a certificate.
requires n<=0 || n!=k;
reads nothing;
modifies nothing;
ensures !result;
fn shost_prove_unequal(record,n,key,k) {return shost_same(record,n,key,k);}

// Model two mixed-algorithm certificates. Only the issuer grants trust.
// Either issuer or subject can revoke it. Unequal lengths must prevent
// even reading the larger P-256 key and the certificate itself.
requires readable_bytes(4096,51) && readable_bytes(8192,51);
requires writable_bytes(12288,40);
requires marker>=0 && marker<=2;
reads bytes(4096,51),bytes(8192,51),bytes(12288,40);
modifies bytes(12288,40);
ensures result==1 || result== -1 || result== -2;
ensures (result==1)==(marker==2 && (forall i in 0..51: load8(4096+i)==load8(8192+i)));
ensures (result== -2)==(marker==1 && (forall i in 0..51: load8(4096+i)==load8(8192+i)));
fn shost_prove_ca_record(marker) {
    shost_bind(12288,7936,512,8192,51,104);
    return shost_compare(12288,4096,51,0,marker,1);
}

requires readable_bytes(4096,51) && readable_bytes(12328,51);
requires writable_bytes(12288,40);
requires marker>=0 && marker<=2;
reads bytes(4096,51),bytes(12288,91);
modifies bytes(12288,40);
ensures result== -1 || result== -2;
ensures (result== -2)==(marker==1 && (forall i in 0..51: load8(4096+i)==load8(12328+i)));
fn shost_prove_subject_record(marker) {
    shost_bind(12288,7936,512,8192,104,51);
    return shost_compare(12288,4096,51,0,marker,1);
}

requires n<1 || n>1048576 || bn<1 || bn>32768;
reads nothing;
modifies nothing;
ensures !result;
fn shost_prove_bad_extent(data,n,host,port,blob,bn) {
    return ssh_known_blob_check(data,n,host,port,blob,bn);
}

// Every invalid parser state fails closed. A match can leave the host
// unknown only if the pattern did not cover it. Neither a CA nor an
// ordinary key can be substituted for the other.
ensures result>=-3 && result<=1;
ensures (result==-3)==(prior< -2 || prior>1 || marker<0 || marker>2 ||
    matched<0 || matched>1 || cert<0 || cert>1 || exact<0 || exact>1 ||
    issuer<0 || issuer>1 || subject<0 || subject>1);
ensures result==-3 || ((result==0)==(prior==0 && !matched));
ensures result==-3 || ((result==-2)==(prior==-2 ||
    (marker==1 && matched && (exact || (cert && (issuer || subject))))));
ensures result<=-2 || ((result==1)==(prior==1 ||
    (matched && ((!cert && marker==0 && exact) || (cert && marker==2 && issuer)))));
fn shost_prove_decision(prior,marker,matched,cert,exact,issuer,subject) {
    return shost_decide(prior,marker,matched,cert,exact,issuer,subject);
}

// Revoke an exact certificate, the authority or the subject key before
// or after an otherwise matching authority. Only exclusion can spare it.
requires first==0 || first==1;
requires matched==0 || matched==1;
requires cert==0 || cert==1;
requires ca==0 || ca==1;
requires subject==0 || subject==1;
ensures result== -2 || result==1;
ensures (result== -2)==(matched && (cert || ca || subject));
fn shost_prove_cert_revocation(first,matched,cert,ca,subject) {
    let state=0;
    if first {state=shost_decide(state,1,matched,1,cert,ca,subject);}
    state=shost_decide(state,2,1,1,0,1,0);
    if !first {state=shost_decide(state,1,matched,1,cert,ca,subject);}
    return state;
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
