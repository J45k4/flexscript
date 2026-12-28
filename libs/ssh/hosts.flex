// Explicit OpenSSH known_hosts and single-key .pub input, Linux x86-64.
// No defaults, updates, agent, or shell. A successful lookup still requires
// the SSH transport to verify a signature by the selected public key.
import "../crypto/base64.flex";
import "../crypto/curve25519.flex";
import "../crypto/kdf.flex";
import "host-trust.flex";

fn shost_fold(c) {
    if c>=65 && c<=90 {return c+32;}
    return c;
}

fn shost_host_char(c) {
    return (c>=65 && c<=90) || (c>=97 && c<=122) || (c>=48 && c<=57)
        || c==45 || c==46 || c==95 || c==58 || c==37;
}

// Match the complete OpenSSH lookup string. Port 22 uses the bare name.
// The caller passes an unbracketed host. At most 255+8 bytes are written.
fn shost_name(host,port,out) {
    if !cr_span(host,256) || port<1 || port>65535 {return 0;}
    let n=0;
    if port!=22 {store8(out,91);n=1;}
    let i=0;
    while i<256 && load8(host+i) {
        let c=load8(host+i);
        if i==255 || !shost_host_char(c) {return 0;}
        store8(out+n,shost_fold(c));
        n=n+1;
        i=i+1;
    }
    if !i {return 0;}
    if port!=22 {
        store8(out+n,93);store8(out+n+1,58);
        n=n+2;
        let scale=10000;
        while scale>port {scale=scale/10;}
        while scale {
            store8(out+n,48+(port/scale)%10);
            n=n+1;
            scale=scale/10;
        }
    }
    return n;
}

fn shost_literal(pattern,c) {return pattern==63 || shost_fold(pattern)==c;}

// A retry consumes one more byte for the latest star. No recursion or
// backtracking stack, even for an adversarial sequence of wildcards.
fn shost_glob(p,n,name,m) {
    let i=0;let j=0;
    let star=0;let retry=0;
    while j<m {
        if i<n && load8(p+i)==42 {
            i=i+1;star=i;retry=j;
        }else if i<n && shost_literal(load8(p+i),load8(name+j)) {
            i=i+1;j=j+1;
        }else if star {
            retry=retry+1;j=retry;i=star;
        }else {return 0;}
    }
    while i<n && load8(p+i)==42 {i=i+1;}
    return i==n;
}

// -1 is an absorbing veto within one pattern list. An excluded record
// says nothing about the identity, even when its marker is @revoked.
fn shost_merge(prior,matched,veto) {
    if prior<0 || (matched && veto) {return -1;}
    return prior==1 || matched!=0;
}

fn shost_patterns(p,end,name,m) {
    let state=0;
    while p<end {
        let negative=load8(p)==33;
        if negative {p=p+1;}
        let q=p;
        while q<end && load8(q)!=44 {
            let c=load8(q);
            if !shost_host_char(c) && c!=42 && c!=63 && c!=91 && c!=93 {return -1;}
            q=q+1;
        }
        if p==q || q-p>1023 {return -1;}
        state=shost_merge(state,shost_glob(p,q-p,name,m),negative);
        if q==end {return state==1;}
        p=q+1;
    }
    return -1;
}

// OpenSSH |1| records use HMAC-SHA1 with a 20-byte public salt.
// This private, fixed-purpose hash is never used for keys or signatures.
fn shost_word(w,p,t) {
    let slot=w+8*(t&15);
    let word=0;
    if t<16 {word=cr_load32be(p+4*t);}
    else {
        word=cr_rotl32(load64(slot)^load64(w+8*((t-3)&15))^
            load64(w+8*((t-8)&15))^load64(w+8*((t-14)&15)),1);
    }
    store64(slot,word);
    return word;
}

fn shost_mix(t,b,c,d) {
    if t<20 {return cr_sha2_ch(b,c,d)+0x5a827999;}
    if t<40 {return (b^c^d)+0x6ed9eba1;}
    if t<60 {return cr_sha2_maj(b,c,d)+0x8f1bbcdc;}
    return (b^c^d)+0xca62c1d6;
}

fn shost_padded(n) {return (n+72)&(~63);}

// msg has 384 writable bytes, n is 64 + (1..263), w has 16 words.
// out can overlap the message. Write it only after the final block.
fn shost_sha1(msg,n,w,out) {
    let size=shost_padded(n);
    store8(msg+n,128);
    cr_fill(msg+n+1,0,size-9-n);
    cr_store64be(msg+size-8,8*n);
    let h0=0x67452301;let h1=0xefcdab89;let h2=0x98badcfe;
    let h3=0x10325476;let h4=0xc3d2e1f0;
    let p=msg;
    while p<msg+size {
        let a=h0;let b=h1;let c=h2;let d=h3;let e=h4;
        let t=0;
        while t<80 {
            let next=cr_rotl32(a,5)+shost_mix(t,b,c,d)+e+shost_word(w,p,t);
            e=d;d=c;c=cr_rotl32(b,30);b=a;a=next&0xffffffff;
            t=t+1;
        }
        h0=(h0+a)&0xffffffff;h1=(h1+b)&0xffffffff;h2=(h2+c)&0xffffffff;
        h3=(h3+d)&0xffffffff;h4=(h4+e)&0xffffffff;
        p=p+64;
    }
    cr_store32be(out,h0);cr_store32be(out+4,h1);cr_store32be(out+8,h2);
    cr_store32be(out+12,h3);cr_store32be(out+16,h4);
    return 0;
}

fn shost_hash_form(p,n) {
    return n==60 && load8(p)==124 && load8(p+1)==49 && load8(p+2)==124
        && load8(p+31)==124;
}

// Both tags, the padded salt and message, and the schedule share 576
// bytes of the key decoder's workspace. Use the crypto library's HMAC
// pad transform for the two passes over the same message buffer.
fn shost_hashed(p,n,name,m,w) {
    let msg=w+64;
    if !shost_hash_form(p,n) || crypto_unbase64(p+3,28,msg,20)!=20
        || crypto_unbase64(p+32,28,w,20)!=20 {return -1;}
    cr_fill(msg+20,0,44);
    let i=0;
    while i<64 {cr_hmac_pad_word(msg+i,0);i=i+8;}
    cr_copy(msg+64,name,m);
    shost_sha1(msg,64+m,w+448,msg+64);
    i=0;
    while i<64 {cr_hmac_pad_word(msg+i,1);i=i+8;}
    shost_sha1(msg,84,w+448,w+20);
    return crypto_equal(w,w+20,20);
}

fn shost_space(c) {return c==32 || c==9;}
// Scan either whitespace or one field, stopping at its opposite or EOL.
requires n>=0 && n<=16384 && readable_bytes(p,n);
requires space==0 || space==1;
reads bytes(p,n);
modifies nothing;
ensures result>=0 && result<=n;
ensures result==n || ((load8(p+result)==32 || load8(p+result)==9)!=space);
fn shost_run(p,n,space) {
    let i=0;
    invariant i>=0 && i<=n;
    decreases n-i;
    while i<n && shost_space(load8(p+i))==space {i=i+1;}
    return i;
}
fn shost_skip(p,end) {return p+shost_run(p,end-p,1);}
fn shost_field_end(p,end) {return p+shost_run(p,end-p,0);}

// Return the first CR or LF offset, or the final unterminated line length.
// Reject bare CR, NUL and other controls even in comments.
requires n>=1 && n<=1048576 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>=-1 && result<=n && result<=16384;
ensures result<0 || result==n || load8(p+result)==10 ||
    (result+1<n && load8(p+result)==13 && load8(p+result+1)==10);
fn shost_line_size(p,n) {
    let i=0;
    invariant i>=0 && i<=n && i<=16385;
    decreases n-i;
    while i<n {
        if i>16384 {return -1;}
        let c=load8(p+i);
        if c==10 {return i;}
        if c==13 && i+1<n && load8(p+i+1)==10 {return i;}
        if (c<32 && c!=9) || c==127 {return -1;}
        i=i+1;
    }
    if i>16384 {return -1;}
    return i;
}

// Return the complete decoded blob length or -1. Require the outer and
// wire names to agree even on unrelated keys and revocation lines.
// At most 16384 Base64 characters on one line decode to 12288 bytes.
fn shost_key(p,end,blob) {
    let q=shost_field_end(p,end);
    let alglen=q-p;
    if !alglen || alglen>64 {return -1;}
    let base=shost_skip(q,end);
    let size=shost_field_end(base,end)-base;
    let n=crypto_unbase64(base,size,blob,12288);
    if n<=4+alglen || cr_load32be(blob)!=alglen || !crypto_equal(p,blob+4,alglen) {return -1;}
    if shost_ed_name(p,alglen) {
        if !shost_ed_blob(blob,n) {return -1;}
    }else if shk_key_id(p,alglen) && !shk_valid(blob,n) {return -1;}
    return n;
}

fn shost_record(p,end,name,m,t,w,prior) {
    let marker=0;
    let q=shost_field_end(p,end);
    if load8(p)==64 {
        marker=shost_marker(p,q-p);
        if marker<0 {return -3;}
        p=shost_skip(q,end);
        q=shost_field_end(p,end);
    }
    if p==q || q==end {return -3;}
    let matched=0;
    if load8(p)==124 {matched=shost_hashed(p,q-p,name,m,w);}
    else {matched=shost_patterns(p,q,name,m);}
    let n=shost_key(shost_skip(q,end),end,w);
    return shost_compare(t,w,n,prior,marker,matched);
}

fn shost_store_key(blob,out,valid) {
    if valid!=1 {return 0;}
    cr_copy(out,blob+19,32);
    return 1;
}

// name is zero only in the single public-key loader. This scan does not
// publish that key or validate the candidate point. The caller does both.
fn shost_scan_records(data,n,name,m,t,w) {
    let p=data;let end=data+n;let found=0;
    while p<end {
        let length=shost_line_size(p,end-p);
        if length<0 {return -3;}
        let q=p+length;
        p=shost_skip(p,q);
        if p<q && load8(p)!=35 {
            if name {
                found=shost_record(p,q,name,m,t,w,found);
                if found== -3 {return -3;}
            }else {
                if found || !shost_ed_blob(w,shost_key(p,q,w)) {return -3;}
                found=1;
            }
        }
        p=q;
        if p<end && load8(p)==13 {p=p+1;}
        if p<end {p=p+1;}
    }
    return found;
}

// Raw Ed25519 callers use exactly the same scan as signed wire blobs.
fn shost_scan_status(data,n,name,m,pub,w) {
    if !name {return shost_scan_records(data,n,0,0,0,w);}
    let t=cr_alloc(40+51);
    if !t {return -3;}
    shost_legacy(t,pub);
    let status=shost_scan_records(data,n,name,m,t,w);
    cr_free(t,40+51);
    return status;
}

fn shost_scan(data,n,name,m,pub,w) {
    if shost_scan_status(data,n,name,m,pub,w)!=1 {return 0;}
    if name {return crypto_ed25519_validate(pub);}
    return shost_store_key(w,pub,crypto_ed25519_validate(w+19));
}

fn ssh_known_hosts_check(data,n,host,port,pub) {
    if n<1 || n>1048576 || !cr_span(data,n) || !cr_span(pub,32) {return 0;}
    let w=cr_alloc(12288+263);
    if !w {return 0;}
    let name=w+12288;
    let m=shost_name(host,port,name);
    let ok=m>0 && shost_scan(data,n,name,m,pub,w);
    cr_free(w,12288+263);
    return ok;
}

// Generic K_S input (no outer string length). A signed certificate
// requires its own bare-host principal as well as a CA entry matching
// the port-qualified lookup name. No ordinary pin authorizes a certificate.
fn ssh_known_blob_check(data,n,host,port,blob,bn) {
    if n<1 || n>1048576 || bn<1 || bn>32768 {return 0;}
    if !cr_span(data,n) || !cr_span(blob,bn) {return 0;}
    let size=12288+shost_target_size()+263;
    let w=cr_alloc(size);if !w {return 0;}
    let t=w+12288;let name=t+shost_target_size();
    let m=shost_name(host,port,name);
    let ok=m>0 && shost_target(t,host,blob,bn) && shost_scan_records(data,n,name,m,t,w)==1;
    cr_free(w,size);
    return ok;
}

// Read the fstat size plus a one-byte EOF probe. A short file or appended
// suffix must never turn a truncated prefix into a successful lookup.
fn shost_read_left(left,got) {
    if got==-4 {return left;}
    if got<=0 || got>left {return -1;}
    return left-got;
}
fn shost_read(fd,p,n) {
    let left=n;
    while left>=0 {
        let got=syscall(0,fd,p+n-left,left+1,0,0,0);
        if !got {return left==0;}
        left=shost_read_left(left,got);
    }
    return 0;
}

// Linux x86-64 struct stat has st_mode at 24, size at 48, mtime and ctime
// at 88..119. Check the same open descriptor before and after the read.
fn shost_file_size(st,limit) {
    let n=load64(st+48);
    if (load64(st+24)&0xf000)!=0x8000 || n<1 || n>limit {return 0;}
    return n;
}
fn shost_file_stable(st,n) {
    return load64(st+144+48)==n && crypto_equal(st+88,st+144+88,32);
}

// The returned allocation contains the size, payload and EOF probe.
fn shost_file(path,limit) {
    if !cr_span(path,1) {return 0;}
    let fd=syscall(2,path,0x80900,0,0,0,0); // RDONLY | CLOEXEC | NONBLOCK | NOCTTY
    if fd<0 {return 0;}
    let stat=cr_alloc(288);
    let file=0;let n=0;let ok=0;
    if stat && !syscall(5,fd,stat,0,0,0,0) {
        n=shost_file_size(stat,limit);
        if n {
            file=cr_alloc(n+9);
            ok=file && shost_read(fd,file+8,n) && !syscall(5,fd,stat+144,0,0,0,0)
                && shost_file_stable(stat,n);
        }
    }
    cr_free(stat,288);
    if syscall(3,fd,0,0,0,0,0) || !ok {return cr_free(file,n+9);}
    store64(file,n);
    return file;
}

fn ssh_known_hosts(path,host,port,pub) {
    let file=shost_file(path,1048576);
    if !file {return 0;}
    let n=load64(file);
    let ok=ssh_known_hosts_check(file+8,n,host,port,pub);
    cr_free(file,n+9);
    return ok;
}

fn ssh_known_host_blob(path,host,port,blob,bn) {
    let file=shost_file(path,1048576);if !file {return 0;}
    let n=load64(file);
    let ok=ssh_known_blob_check(file+8,n,host,port,blob,bn);
    cr_free(file,n+9);
    return ok;
}

fn ssh_public_key(path,pub_out) {
    if !cr_span(pub_out,32) {return 0;}
    let file=shost_file(path,65536);
    if !file {return 0;}
    let n=load64(file);
    let w=cr_alloc(12288);
    let ok=w && shost_scan(file+8,n,0,0,pub_out,w);
    cr_free(w,12288);
    cr_free(file,n+9);
    return ok;
}
