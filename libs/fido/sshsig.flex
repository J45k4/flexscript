// OpenSSH PROTOCOL.sshsig version 1 for Git, with a dedicated application.
// Both the signed preamble and the envelope have fixed, checked fields.
import "../ssh/sk.flex";

fn fsg_key(key) {
    return ssk_valid(key) && sw_eq(ssh_sk_rp(key),sw_len(ssh_sk_rp(key)),"ssh:git");
}
// These fields have a fixed layout in both the signed preamble and
// envelope. Reserve their complete extent before writing any bytes.
fn fsg_magic(p) {
    if !p {return 0;}
    cr_store32be(p,0x53534853);store8(p+4,0x49);store8(p+5,0x47); // SSHSIG
    return 1;
}
fn fsg_fields(p) {
    if !p {return 0;}
    cr_store32be(p,3);
    store8(p+4,0x67);store8(p+5,0x69);store8(p+6,0x74); // git
    cr_store32be(p+7,0); // empty reserved field
    cr_store32be(p+11,6);
    cr_store32be(p+15,0x73686135);store8(p+19,0x31);store8(p+20,0x32); // sha512
    return 1;
}
fn fsg_preamble(p) {return fsg_magic(p) && fsg_fields(p+6);}
fn fsg_digest(c,digest) {return sw_string(c,digest,64);}
fn fsg_transcript(c,digest) {return fsg_preamble(sw_take(c,27)) && fsg_digest(c,digest);}
fn fsg_wire_size(pn,sn) {
    if !ssk_blob_size(pn) || sn<57 || sn>121 {return 0;}
    return 39+pn+sn;
}
fn fsg_envelope(c,pub,pn,sig,sn) {
    let size=fsg_wire_size(pn,sn);
    return size>0 && fsg_magic(sw_take(c,6)) && sw_word(c,1) && sw_string(c,pub,pn) && fsg_fields(sw_take(c,21))
        && sw_string(c,sig,sn) && sw_size(c)==size;
}
fn fsg_armor(c,body,n) {
    if n<1 || n>768 || !sw_bytes(c,"-----BEGIN SSH SIGNATURE-----\n",30) {return 0;}
    while n>0 {
        let take=70;if n<take {take=n;}
        if !sw_bytes(c,body,take) || !sw_byte(c,10) {return 0;}
        body=body+take;n=n-take;
    }
    return sw_bytes(c,"-----END SSH SIGNATURE-----\n",28);
}

// Sign SHA-512(message) and return the byte length of a complete LF
// terminated armor or -1. Supply 1024 disjoint bytes for output.
fn fido_git_sign(key,dev,pin,pin_n,digest,out,cap) {
    if !fsg_key(key) || !ssk_inputs(key,dev,pin,pin_n) || !cr_span(digest,64)
        || cap<1024 || !ssk_output(key,out,cap) || cr_overlap(digest,64,out,cap)
        || cr_overlap(dev,fh_size(),out,cap) || cr_overlap(pin,pin_n,out,cap) {return -1;}
    let w=cr_alloc(2624);if !w {return -1;}
    let msg=w+32;let sig=w+128;let binary=w+256;let body=w+832;let text=w+1600;
    let size= -1;
    if fsg_transcript(sw_begin(w,msg,95),digest) {
        let n=ssh_sk_sign(key,dev,pin,pin_n,msg,sw_size(w),sig,128);
        if n>0 && fsg_envelope(sw_begin(w,binary,576),ssk_blob(key),load64(key+24),sig,n) {
            let b=crypto_base64(binary,sw_size(w),body,768);
            if fsg_armor(sw_begin(w,text,1024),body,b) {size=sw_size(w);cr_copy(out,text,size);}
        }
    }
    cr_free(w,2624);return size;
}

fn fsg_unarmor(p,n,out) {
    if n<63 || n>1024 || !crypto_equal(p,"-----BEGIN SSH SIGNATURE-----\n",30)
        || !crypto_equal(p+n-28,"-----END SSH SIGNATURE-----\n",28) {return -1;}
    let i=30;let size=0;let end=n-28;
    while i<end {
        let start=i;
        while i<end && load8(p+i)!=10 {i=i+1;}
        let width=i-start;
        if i==end || width<1 || width>70 || (width<70 && i+1!=end) || width>768-size {return -1;}
        cr_copy(out+size,p+start,width);size=size+width;i=i+1;
    }
    return crypto_unbase64(out,size,out,size);
}
// SSH mpints must be positive, nonzero and minimal. Offset a possible
// sign byte before left padding to the 32-byte P-256 representation.
fn fsg_scalar(c,out) {
    let p=sw_field(c);let n=sw_length(c);
    if !p || n<1 || n>33 || load8(p)>127 {return 0;}
    if !load8(p) {
        if n<2 || load8(p+1)<128 {return 0;}
        p=p+1;n=n-1;
    }
    if n>32 {return 0;}
    cr_fill(out,0,32-n);cr_copy(out+32-n,p,n);return 1;
}
fn fsg_signature(c,alg,raw,uv) {
    if !sw_match(c,ssk_name(alg)) {return 0;}
    let pair=sw_field(c);let n=sw_length(c);
    if !pair || sw_left(c)!=5 {return 0;}
    let flags=sw_get8(c);
    if !fido_flags(flags,0,uv) || (flags&128) {return 0;}
    store8(raw+64,flags);cr_store32be(raw+65,sw_get32(c));cr_fill(raw+69,0,3);
    if alg== -7 {
        sw_begin(c,pair,n);
        return fsg_scalar(c,raw) && fsg_scalar(c,raw+32) && sw_left(c)==0;
    }
    if alg!= -8 || n!=64 {return 0;}
    cr_copy(raw,pair,64);return 1;
}
// The two ssh:git public blobs have fixed sizes. Compare every byte,
// including the algorithm and application, with the caller's trusted pin.
fn fsg_pin_size(n,pn) {return (pn==77 || pn==130) && n==pn;}
fn fsg_match_pin(embedded,n,pub,pn) {
    if !fsg_pin_size(n,pn) || !cr_span(embedded,n) || !cr_span(pub,pn) {return 0;}
    // The last 16-byte block overlaps the preceding 64-byte block.
    let ok=crypto_equal(embedded,pub,64) & crypto_equal(embedded+n-16,pub+n-16,16);
    if pn==130 {ok=ok & crypto_equal(embedded+64,pub+64,64);}
    return ok;
}
fn fsg_check(w,pub,pn,digest,n,uv) {
    let c=sw_begin(w,w+32,n);
    let magic=sw_take(c,6);
    if !magic || !crypto_equal(magic,"SSHSIG",6) || sw_get32(c)!=1 {return 0;}
    let embedded=sw_field(c);
    if !embedded || !fsg_match_pin(embedded,sw_length(c),pub,pn)
        || !sw_match(c,"git") || !sw_match(c,"") || !sw_match(c,"sha512") {return 0;}
    let sig=sw_field(c);let sn=sw_length(c);
    if !sig || sw_left(c)!=0 || fsg_wire_size(pn,sn)!=n {return 0;}
    sw_begin(c,pub,pn);
    let name=sw_field(c);if !name {return 0;}
    let alg= -8;let point=0;
    if sw_eq(name,sw_length(c),ssk_name(-7)) {
        alg= -7;
        if !sw_match(c,"nistp256") {return 0;}
        point=sw_field(c);
        if !point || sw_length(c)!=65 || load8(point)!=4 {return 0;}
        point=point+1;
    }else {
        if !sw_eq(name,sw_length(c),ssk_name(-8)) {return 0;}
        point=sw_field(c);
        if !point || sw_length(c)!=32 {return 0;}
    }
    if !sw_match(c,"ssh:git") || sw_left(c)!=0 {return 0;}
    let raw=w+800;let msg=w+872;let hash=w+968;let rp=w+1000;
    return fsg_signature(sw_begin(c,sig,sn),alg,raw,uv)
        && fsg_transcript(sw_begin(c,msg,95),digest)
        && crypto_sha256(msg,sw_size(c),hash) && crypto_sha256("ssh:git",7,rp)
        && fido_compact_signature(alg,point,rp,hash,raw);
}
fn fido_git_verify(pub,pn,digest,armor,n,uv) {
    if !ssk_blob_size(pn) || !cr_span(pub,pn) || !cr_span(digest,64) || !cr_span(armor,n)
        || (uv!=0 && uv!=1) {return 0;}
    let w=cr_alloc(1032);if !w {return 0;}
    let len=fsg_unarmor(armor,n,w+32);
    let ok=len>0 && fsg_check(w,pub,pn,digest,len,uv);
    cr_free(w,1032);return ok;
}
