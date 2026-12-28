// Selected functional and memory properties of the executable host
// verifier. Public-key operations are checked separately by interop tests.
import "../hostkey.flex";

// Exact signature spellings over symbolic bytes. Overlapping terminal
// words cover every octet. No "ssh-rsa" or certificate signature alias.
requires readable_bytes(4096,11);
reads bytes(4096,11);
modifies nothing;
ensures result==(load64(4096)==0x353264652d687373 && load64(4099)==0x393135353264652d);
fn shk_prove_ed_name() {return shk_sig_id(4096,11);}

requires readable_bytes(4096,19);
reads bytes(4096,19);
modifies nothing;
ensures !result || result==2;
ensures (result==2)==(load64(4096)==0x68732d6173646365 && load64(4104)==0x707473696e2d3261
    && load64(4107)==0x363532707473696e);
fn shk_prove_ec_name() {return shk_sig_id(4096,19);}

requires readable_bytes(4096,12);
reads bytes(4096,12);
modifies nothing;
ensures !result || result==3 || result==4;
ensures (result==3)==(load64(4096)==0x326168732d617372 && load64(4100)==0x3231352d32616873);
ensures (result==4)==(load64(4096)==0x326168732d617372 && load64(4100)==0x3635322d32616873);
fn shk_prove_rsa_name() {return shk_sig_id(4096,12);}

requires n!=11 && n!=12 && n!=19;
reads nothing;
modifies nothing;
ensures !result;
fn shk_prove_unknown_name(p,n) {return shk_sig_id(p,n);}

// The only allowed triples of key format, signature algorithm and
// negotiated algorithm. A zero negotiated ID is reserved for issuers.
ensures result==((key==1 && (id==0 || id==1)) || (key==5 && id==5));
fn shk_prove_binding_ed(key,id) {return shk_binding(key,1,id);}

ensures result==((key==2 && (id==0 || id==2)) || (key==6 && id==6));
fn shk_prove_binding_ec(key,id) {return shk_binding(key,2,id);}

ensures result==((key==3 && (id==0 || id==3)) || (key==7 && id==7));
fn shk_prove_binding_sha512(key,id) {return shk_binding(key,3,id);}

ensures result==((key==3 && (id==0 || id==4)) || (key==7 && id==8));
fn shk_prove_binding_sha256(key,id) {return shk_binding(key,4,id);}

requires sig<1 || sig>4;
ensures !result;
fn shk_prove_binding_other(key,sig,id) {return shk_binding(key,sig,id);}

// Host validation cannot select the issuer-only ID 0. Check the
// negotiated ID and all untrusted length limits before allocation.
ensures (!result)==(id<=0 || id>8 || bn<=0 || bn>32768 || sn<=0 || sn>2048 || n<0);
fn shk_prove_verify_limits(id,bn,sn,n) {return shk_verify_limits(id,bn,sn,n);}

// RFC 4251 positive canonical mpint, including the empty and single
// byte cases. No read is allowed past the supplied span.
requires n>=0 && n<=32768 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures (!result)==(!n || load8(4096)>=128 || (!load8(4096) && (n<2 || load8(4097)<128)));
ensures !result || result==n-(load8(4096)==0);
fn shk_prove_uint(n) {return shk_uint(4096,n);}

// Model both canonical forms at every supported width. Success advances
// over the full wire field and returns a view of the magnitude only.
requires n>=1 && n<=1024;
requires writable_bytes(4096,32) && writable_bytes(8192,4) && readable_bytes(8196,n);
requires load8(8196)>0 && load8(8196)<128;
reads bytes(4096,32),bytes(8192,4),bytes(8196,n);
modifies bytes(4096,32),bytes(8192,4);
ensures result==8196 && load64(4112)==n+4 && load64(4120)==n;
fn shk_prove_mpint(n) {
    cr_store32be(8192,n);
    return shk_mpint(sw_begin(4096,8192,n+4));
}

requires n>=2 && n<=1025;
requires writable_bytes(4096,32) && writable_bytes(8192,4) && readable_bytes(8196,n);
requires load8(8196)==0 && load8(8197)>=128;
reads bytes(4096,32),bytes(8192,4),bytes(8196,n);
modifies bytes(4096,32),bytes(8192,4);
ensures result==8197 && load64(4112)==n+4 && load64(4120)==n-1;
fn shk_prove_mpint_guard(n) {
    cr_store32be(8192,n);
    return shk_mpint(sw_begin(4096,8192,n+4));
}

requires n>=0 && n<=32764 && length>n && length<=0xffffffff;
requires writable_bytes(4096,32) && writable_bytes(8192,4);
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32),bytes(8192,4);
ensures !result && load64(4112)==-1 && load64(4120)==0;
fn shk_prove_mpint_short(n,length) {
    cr_store32be(8192,length);
    return shk_mpint(sw_begin(4096,8192,n+4));
}

// Wire timestamps are unsigned even when the high bit is set. Compare
// against an independent split into high and low unsigned halves.
ensures result==(((a>>32)&0xffffffff)<((b>>32)&0xffffffff) ||
    ((a>>32)==(b>>32) && (a&0xffffffff)<(b&0xffffffff)));
fn shk_prove_interval(a,b) {return shk_interval(a,b);}

// A trust lookup supplies a host and requests host certificates only.
// Ensure a nonnegative Unix clock, inclusive start, exclusive end,
// exact type, and no unknown critical option, even for "forever".
ensures result==(type==2 && critical==0 && after>=0 && now>=after &&
    (before<0 || before>now));
fn shk_prove_host_policy(type,critical,after,before,now) {
    return shk_cert_policy(4,type,critical,after,before,1,now);
}

ensures !result || type==1;
fn shk_prove_user_only(type,critical,after,before) {
    return shk_cert_policy(2,type,critical,after,before,0,0);
}

requires a>=0 && a<=255 && b>=0 && b<=255;
ensures result==(a==b || (a>=65 && a<=90 && b==a+32) || (b>=65 && b<=90 && a==b+32));
fn shk_prove_fold(a,b) {return shk_fold(a)==shk_fold(b);}

requires n!=hn;
reads nothing;
modifies nothing;
ensures !result;
fn shk_prove_no_prefix(p,n,host,hn) {return shk_host_equal(p,n,host,hn);}

// Trust requires a complete nonempty list and an actual principal
// match, regardless of earlier parser state or any other type.
ensures result==(type==2 && count>=1 && count<=256 && !left && found==1);
fn shk_prove_principal_policy(type,count,left,found) {
    return shk_principal_policy(type,count,left,1,found);
}

// Every empty or truncated principal fails, with no reads past the
// header even for a wire length near 2^32.
requires writable_bytes(4096,32) && writable_bytes(8192,4);
requires left>=0 && left<=32764 && size>=0 && size<=0xffffffff && (!size || size>left);
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32),bytes(8192,4);
ensures !result && load64(4120)==0 && (!size || load64(4112)==-1);
fn shk_prove_bad_principal(left,size) {
    cr_store32be(8192,size);
    return shk_principal(sw_begin(4096,8192,left+4));
}

// Model the remaining view beginning at the final SSH string header.
// The entire signature must be present after that header with no suffix.
requires available>=0 && available<=32764;
requires declared>=0 && declared<=0xffffffff;
requires writable_bytes(4096,32) && writable_bytes(65536,4);
reads bytes(4096,32),bytes(65536,4);
modifies bytes(4096,32),bytes(65536,4);
ensures (result!=0)==(declared==available && declared>0 && declared<=2048);
ensures !result || (result==65540 && load64(4112)==4+available && load64(4120)==available);
ensures result || (load64(4112)==-1 && load64(4120)==0);
fn shk_prove_final_signature(available,declared) {
    cr_store32be(65536,declared);
    return shk_final_signature(sw_begin(4096,65536,4+available));
}

requires n>=0 && n<=32768 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n>=256 && n<=1024 && load8(p)!=0 &&
    (n!=256 || (load8(p)&128)!=0) && (load8(p+n-1)&1)!=0 &&
    e>1 && e<0x100000000 && (e&1)!=0);
fn shk_prove_rsa_profile(p,n,e) {return shk_rsa_profile(p,n,e);}

requires n>=256 && n<=1024;
ensures result>=512 && result<=2048 && (result&7)==0;
ensures result/2>=n && result/2<n+4 && result*5+64<=10304;
fn shk_prove_rsa_width(n) {return shk_rsa_width(n);}

// The most significant subtraction digit determines whether to undo
// the subtraction. A high bit always pays for a low-word borrow.
requires x>=0 && x<=0xffffffff && n>=0 && n<=0xffffffff;
requires (top==0 || top==1) && (borrow==0 || borrow==-1);
ensures result==-(top==0 && (x<n || (x==n && borrow==-1)));
fn shk_prove_rsa_mask(top,x,n,borrow) {
    let word=frs256_diff(x,n,borrow);
    assert word>=-0x100000000 && word<=0xffffffff;
    let debt=word>>32;
    assert debt==-(x<n || (x==n && borrow==-1));
    return shk_rsa_mask(top,debt);
}

requires (top==0 || top==1) && (borrow==0 || borrow==-1);
ensures top || !borrow || result==raw;
ensures (!top && borrow) || result==reduced;
fn shk_prove_rsa_select(top,borrow,reduced,raw) {
    return shk_rsa_select(reduced,raw,shk_rsa_mask(top,borrow));
}

// The complete separator, DER and digest spans are symbolic, including
// the NULL parameters. These words use little-endian model loads.
requires readable_bytes(4096,52) && readable_bytes(8192,32);
reads bytes(4096,52),bytes(8192,32);
modifies nothing;
ensures result==(load64(4096)==0x6009060d30313000 && load64(4104)==0x0102040365014886 &&
    load64(4108)==0x2004000501020403 && (forall i in 0..32: load8(4116+i)==load8(8192+i)));
fn shk_prove_digest256() {return shk_rsa_tail(4096,8192,4);}

requires readable_bytes(4096,84) && readable_bytes(8192,64);
reads bytes(4096,84),bytes(8192,64);
modifies nothing;
ensures result==(load64(4096)==0x6009060d30513000 && load64(4104)==0x0302040365014886 &&
    load64(4108)==0x4004000503020403 && (forall i in 0..64: load8(4116+i)==load8(8192+i)));
fn shk_prove_digest512() {return shk_rsa_tail(4096,8192,3);}
