// Immutable after construction. A single mapping holds count, input capacity,
// the DER pointer/length pairs and a private copy of the input. File reads
// reserve one extra byte to distinguish exact EOF from a growing file.
import "../crypto/base64.flex";
import "../crypto/x509-der.flex";

fn tt_limit() {return 8388608;}
fn tt_cert_limit() {return 1048576;}
fn tt_max_count() {return 2048;}
fn tt_prefix() {return 16+16*tt_max_count();}
fn tt_bytes(n) {
    if n<1 || n>tt_limit() {return 0;}
    return tt_prefix()+n+1;
}
fn tt_new(n) {
    let t=cr_alloc(tt_bytes(n));
    if t {store64(t,0);store64(t+8,n);}
    return t;
}
fn tls_trust_free(t) {
    if t {cr_free(t,tt_bytes(load64(t+8)));}
    return 0;
}
fn tls_trust_count(t) {
    if !t {return 0;}
    return load64(t);
}
fn tt_slot(t,i) {
    if i<0 || i>=tls_trust_count(t) {return 0;}
    return t+16+16*i;
}
fn tls_trust_data(t,i) {
    let slot=tt_slot(t,i);
    if !slot {return 0;}
    return load64(slot);
}
fn tls_trust_size(t,i) {
    let slot=tt_slot(t,i);
    if !slot {return 0;}
    return load64(slot+8);
}

// Return the complete size of a nonempty DER SEQUENCE or byte-aligned
// signature BIT STRING. A valid header never extends past the input.
requires p>0 && n>=0 && n<=1048576 && p<=0x7fffffffffffffff-n && readable_bytes(p,n);
requires tag==48 || tag==3;
reads bytes(p,n);
modifies nothing;
ensures !result || (result>=3 && result<=n && load8(p)==tag);
ensures !result || tag!=3 || (result>=4 && load8(p+1)!=0 && load8(p+1)!=1);
ensures !result || (load8(p+1)<128 || (load8(p+1)>=129 && load8(p+1)<=131 && result>=131));
fn tt_field(p,n,tag) {
    let size=x509_size(p,n,tag);
    if !size {return 0;}
    let head=x509_header(p);
    if size==head || (tag==3 && (size-head<2 || load8(p+head))) {return 0;}
    return size;
}

// Only frame the three fields of a DER Certificate. Names, algorithms,
// signatures, CA constraints and trust decisions belong to the verifier.
fn tt_frame(p,n) {
    if n<12 || n>tt_cert_limit() || tt_field(p,n,48)!=n {return 0;}
    let at=x509_header(p);
    let tbs=tt_field(p+at,n-at,48);
    if !tbs {return 0;}
    at=at+tbs;
    let alg=tt_field(p+at,n-at,48);
    if !alg {return 0;}
    at=at+alg;
    return at<n && tt_field(p+at,n-at,3)==n-at;
}
fn tt_insert(t,p,n) {
    let count=load64(t);
    if count>=tt_max_count() {return 0;}
    let slot=t+16+16*count;
    store64(slot,p);store64(slot+8,n);store64(t,count+1);
    return 1;
}
fn tt_add(t,p,n) {return tt_frame(p,n) && tt_insert(t,p,n);}

// LF, CRLF and CR are accepted. A zero byte is never a text terminator.
requires n>=0 && n<=8388608 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>= -1 && result<=n;
ensures result<0 || result==n || load8(p+result)==10 || load8(p+result)==13;
fn tt_line(p,n) {
    let i=0;
    invariant i>=0 && i<=n;
    decreases n-i;
    while i<n {
        let c=load8(p+i);
        if !c {return -1;}
        if c==10 || c==13 {return i;}
        i=i+1;
    }
    return n;
}
fn tt_space(c) {return c==32 || c==9;}
fn tt_begin(p,n) {return n==27 && crypto_equal(p,"-----BEGIN CERTIFICATE-----",27);}
fn tt_end(p,n) {return n==25 && crypto_equal(p,"-----END CERTIFICATE-----",25);}

// One byte consumes zero or one output position. All non-whitespace
// characters, including '=', must reach the strict Base64 decoder.
requires size>=0 && size<=i && i<8388608 && room>=size && room<=1398104;
ensures result== -1 || (result>=size && result<=i+1 && result<=room);
ensures (result==size)==(c==9 || c==32);
ensures (result<0)==(size==room && c!=9 && c!=32);
ensures result<0 || result==size || result==size+1;
fn tt_digit(size,i,room,c) {
    if tt_space(c) {return size;}
    if size>=room {return -1;}
    return size+1;
}

// Compact toward the start of the BEGIN line. The write cursor may meet
// the read cursor but can never overwrite a byte we still need to read.
requires n>=0 && n<=8388608 && room>=0 && room<=1398104;
requires out<=line && writable_bytes(out,n) && readable_bytes(line,n);
reads bytes(line,n);
modifies bytes(out,n);
ensures result>= -1 && result<=n && result<=room;
fn tt_compact(out,room,line,n) {
    let i=0;let size=0;
    invariant i>=0 && i<=n;
    invariant size>=0 && size<=i && size<=room;
    decreases n-i;
    while i<n {
        let c=load8(line+i);
        let next=tt_digit(size,i,room,c);
        if next<0 {return -1;}
        if next!=size {store8(out+size,c);}
        size=next;i=i+1;
    }
    return size;
}

// Decode only at END, using the canonical RFC 4648 decoder including
// unused tail bits. One malformed or incomplete block rejects the bundle.
fn tt_pem(t,p,n) {
    let initial=load64(t);
    let limit=crypto_base64_size(tt_cert_limit());
    let block=0;let used=0;let at=0;
    while at<n {
        let line=p+at;
        let size=tt_line(line,n-at);
        if size<0 {return 0;}
        at=at+size+(size<n-at);
        while size && tt_space(load8(line)) {line=line+1;size=size-1;}
        while size && tt_space(load8(line+size-1)) {size=size-1;}
        if size {
            if !block {
                if tt_begin(line,size) {block=line;used=0;}
                else if load8(line)!=35 {return 0;} // # comment outside a block
            }else if tt_end(line,size) {
                let bytes=crypto_unbase64(block,used,block,used);
                if !tt_add(t,block,bytes) {return 0;}
                block=0;
            }else {
                let added=tt_compact(block+used,limit-used,line,size);
                if added<0 {return 0;}
                used=used+added;
            }
        }
    }
    return !block && load64(t)>initial;
}

fn tt_input(p,n,pem) {
    return n>=1 && n<=tt_limit() && (pem || n<=tt_cert_limit()) && cr_span(p,n);
}
fn tt_memory(p,n,pem) {
    if !tt_input(p,n,pem) {return 0;}
    let t=tt_new(n);
    if !t {return 0;}
    let copy=cr_copy(t+tt_prefix(),p,n);
    if pem {
        if tt_pem(t,copy,n) {return t;}
    }else if tt_add(t,copy,n) {return t;}
    return tls_trust_free(t);
}
fn tls_trust_der(der,n) {return tt_memory(der,n,0);}
fn tls_trust_pem(p,n) {return tt_memory(p,n,1);}
