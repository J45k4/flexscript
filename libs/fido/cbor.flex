// Definite-length CBOR for CTAP and WebAuthn. Input fields are borrowed
// from one immutable [p,end) span. Validate the entire object before lookup.
// No tags, floats, indefinite lengths, duplicate keys or nonminimal integers.
import "../crypto/common.flex";
import "../unicode/utf8.flex";

fn fc_strlen(s,max) {
    if max<0 || max>65535 || !cr_span(s,max+1) {return -1;}
    let n=0;
    while n<=max {
        if !load8(s+n) {return n;}
        n=n+1;
    }
    return -1;
}
fn fc_utf8(p,n) {
    if !cr_span(p,n) {return 0;}
    let i=0;
    while i<n {
        let c=unicode_utf8_read(p,n,i);
        if c<0 {return 0;}
        i=i+(c&7);
    }
    return 1;
}

// A 24-byte writer holds the destination, capacity and sticky byte count.
// Fields and their input must not overlap. On failure discard the message.
fn fc_writer(w,p,cap) {
    store64(w,p);store64(w+8,cap);store64(w+16,0);
    if p<=0 || !cr_span(p,cap) {store64(w+16,-1);}
    return w;
}
fn fc_size(w) {return load64(w+16);}
fn fc_error(w) {store64(w+16,-1);return 0;}
fn fc_fits(at,n,cap) {return at>=0 && at<=cap && n>=0 && n<=cap-at;}
fn fc_take(w,n) {
    let at=fc_size(w);let cap=load64(w+8);
    if !fc_fits(at,n,cap) {return fc_error(w);}
    store64(w+16,at+n);
    return load64(w)+at;
}
fn fc_width(x) {
    if x<0 {return 0;}
    if x<24 {return 1;}
    if x<=255 {return 2;}
    if x<=65535 {return 3;}
    if x<=0xffffffff {return 5;}
    return 9;
}
fn fc_head(w,major,x) {
    let n=fc_width(x);
    if !n || major<0 || major>7 {return fc_error(w);}
    let p=fc_take(w,n);if !p {return 0;}
    let base=major<<5;
    if n==1 {store8(p,base+x);}
    else if n==2 {store8(p,base+24);store8(p+1,x);}
    else if n==3 {store8(p,base+25);store8(p+1,x>>8);store8(p+2,x);}
    else if n==5 {store8(p,base+26);cr_store32be(p+1,x);}
    else {store8(p,base+27);cr_store64be(p+1,x);}
    return 1;
}
fn fc_int(w,x) {
    if x<0 {return fc_head(w,1,x^ -1);}
    return fc_head(w,0,x);
}
fn fc_bool(w,x) {return fc_head(w,7,20+!!x);}
fn fc_array(w,n) {return fc_head(w,4,n);}
fn fc_map(w,n) {return fc_head(w,5,n);}
fn fc_string(w,major,p,n) {
    if !cr_span(p,n) || !fc_head(w,major,n) {return fc_error(w);}
    let q=fc_take(w,n);if !q {return 0;}
    cr_copy(q,p,n);
    return 1;
}
fn fc_bytes(w,p,n) {return fc_string(w,2,p,n);}
fn fc_text(w,s) {
    let n=fc_strlen(s,65535);
    if !fc_utf8(s,n) {return fc_error(w);}
    return fc_string(w,3,s,n);
}

fn fc_type(p,end) {
    if p<=0 || p>=end {return -1;}
    return load8(p)>>5;
}
// Check the complete header before reading the argument. Use signed word
// bounds throughout. An invalid or unsupported unsigned argument gives -1.
fn fc_len(p,end) {
    if p<=0 || p>=end {return -1;}
    let ai=load8(p)&31;
    if ai<24 {return ai;}
    if ai>27 {return -1;}
    let size=1+(1<<(ai-24));
    if size>end-p {return -1;}
    let x=0;
    if ai==24 {x=load8(p+1);}
    else if ai==25 {x=(load8(p+1)<<8)|load8(p+2);}
    else if ai==26 {x=cr_load32be(p+1);}
    else {x=cr_load64be(p+1);}
    if fc_width(x)!=size {return -1;}
    return x;
}
fn fc_num(p,end,fallback) {
    let x=fc_len(p,end);
    if x>=0 {
        let kind=fc_type(p,end);
        if kind==0 {return x;}
        if kind==1 {return x^ -1;}
    }
    return fallback;
}
fn fc_data(p,end,major) {
    if (major!=2 && major!=3) || fc_type(p,end)!=major {return 0;}
    let n=fc_len(p,end);if n<0 {return 0;}
    let start=p+fc_width(n);
    if n>end-start {return 0;}
    return start;
}
fn fc_blob(p,end,n) {
    if fc_len(p,end)!=n {return 0;}
    return fc_data(p,end,2);
}
fn fc_equal(p,end,text) {
    let s=fc_data(p,end,3);if !s {return 0;}
    let n=fc_len(p,end);
    return n==fc_strlen(text,65535) && crypto_equal(s,text,n);
}
fn fc_before(p,n,q,m) {
    let a=load8(p)>>5;let b=load8(q)>>5;
    if a!=b {return a<b;}
    if n!=m {return n<m;}
    let i=0;
    while i<n {
        if load8(p+i)!=load8(q+i) {return load8(p+i)<load8(q+i);}
        i=i+1;
    }
    return 0;
}

// mode 2 is CTAP canonical key order. Mode 1 also accepts reordered maps
// from WebAuthn. Mode 0 skips previously checked fields without recursively
// rechecking key uniqueness. Only integer and text labels are used here.
fn fc_scan(p,end,depth,mode) {
    if depth>12 {return 0;}
    let n=fc_len(p,end);if n<0 {return 0;}
    let kind=load8(p)>>5;
    let q=p+fc_width(n);
    if kind<2 {return q;}
    if kind==7 && n>=20 && n<=22 {return q;}
    if kind==2 || kind==3 {
        if n>end-q || (kind==3 && mode && !fc_utf8(q,n)) {return 0;}
        return q+n;
    }
    if (kind!=4 && kind!=5) || n>128 || (kind==5 && n>64) {return 0;}
    let start=q;let prev=0;let last=0;
    let i=0;
    while i<n {
        if kind==5 {
            let t=fc_type(q,end);
            if t!=0 && t!=1 && t!=3 {return 0;}
            let key=q;
            q=fc_scan(key,end,depth+1,mode);if !q {return 0;}
            if mode==2 && prev && !fc_before(prev,last,key,q-key) {return 0;}
            if mode==1 {
                let k=start;
                while k<key {
                    let v=fc_scan(k,key,depth+1,0);
                    if !v || (v-k==q-key && crypto_equal(k,key,q-key)) {return 0;}
                    k=fc_scan(v,key,depth+1,0);if !k {return 0;}
                }
            }
            prev=key;last=q-key;
        }
        q=fc_scan(q,end,depth+1,mode);if !q {return 0;}
        i=i+1;
    }
    return q;
}
fn fc_check(p,n,mode) {
    return n>0 && n<=65535 && cr_span(p,n) && fc_scan(p,p+n,0,mode)==p+n;
}
fn fc_valid(p,n) {return fc_check(p,n,1);}
fn fc_canonical(p,n) {return fc_check(p,n,2);}
fn fc_next(p,end) {return fc_scan(p,end,0,0);}
fn fc_first(p,end,major) {
    if fc_type(p,end)!=major {return 0;}
    let n=fc_len(p,end);if n<0 {return 0;}
    return p+fc_width(n);
}
fn fc_lookup(p,end,key,text) {
    let q=fc_first(p,end,5);if !q {return 0;}
    let count=fc_len(p,end);
    while count>0 {
        let v=fc_next(q,end);if !v || v>=end {return 0;}
        if text {
            if fc_equal(q,v,text) {return v;}
        }else if fc_num(q,v,key^1)==key {return v;}
        q=fc_next(v,end);if !q {return 0;}
        count=count-1;
    }
    return 0;
}
fn fc_get(p,end,key) {return fc_lookup(p,end,key,0);}
fn fc_named(p,end,key) {return fc_lookup(p,end,0,key);}
fn fc_true(p,end) {return p>0 && p<end && load8(p)==245;}
