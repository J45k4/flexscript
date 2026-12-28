// OpenSSH security-key identities, native Linux x86-64. An identity holds
// an opaque credential ID and public data. It never holds a signing scalar.
import "keys.flex";
import "wire.flex";
import "../fido/verify.flex";

fn ssk_name(alg) {
    if alg== -7 {return "sk-ecdsa-sha2-nistp256@openssh.com";}
    if alg== -8 {return "sk-ssh-ed25519@openssh.com";}
    return 0;
}
fn ssk_namespace(p,n) {return n>=4 && n<=255 && cr_load32be(p)==0x7373683a;}
// UP is mandatory. Preserve the optional UV and resident-key bits when
// reading and reserializing an OpenSSH credential.
fn ssk_flags_ok(flags) {return (flags&~0x24)==1;}
fn ssk_id_size(n) {return n>0 && n<=1024;}
fn ssk_blob_size(n) {return n>=74 && n<=378;}

// 48-byte header, 384 bytes for the complete public blob (including
// room for a trailing NUL after the application), then the credential ID.
// The header initially doubles as a wire cursor. The public point and RP
// are views into the owned, validated blob. No caller buffer is retained.
fn ssk_size() {return 1456;}
fn ssk_blob(key) {return key+48;}
fn ssk_id(key) {return key+432;}
fn ssk_point(key) {return load64(key+32);}
fn ssk_valid(key) {
    return cr_span(key,ssk_size()) && ssk_name(load64(key)) && ssk_flags_ok(load64(key+8))
        && ssk_id_size(load64(key+16)) && ssk_blob_size(load64(key+24));
}
fn ssh_sk_free(key) {return cr_free(key,ssk_size());}
fn ssh_sk_rp(key) {
    if !ssk_valid(key) {return 0;}
    return load64(key+40);
}
fn ssh_sk_uv(key) {return ssk_valid(key) && (load64(key+8)&4)!=0;}

// Require both the named curve and the uncompressed SEC1 tag for P-256.
// The application is the last SSH string. An embedded NUL or a trailing
// field would make its C string representation ambiguous.
fn ssk_finish(key,n,flags,id,id_n) {
    if !ssk_blob_size(n) || !ssk_flags_ok(flags) || !ssk_id_size(id_n) {return 0;}
    let c=sw_begin(key,ssk_blob(key),n);
    let name=sw_field(c);
    if !name {return 0;}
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
    let rp=sw_field(c);let rn=sw_length(c);
    // Compare the entire application with its C string length, including
    // when an embedded NUL follows a valid "ssh:" prefix.
    store8(ssk_blob(key)+n,0);
    if !rp || sw_left(c)!=0 || !ssk_namespace(rp,rn) || fido_rp_len(rp)!=rn
       || !fido_pub_valid(alg,point) {return 0;}
    store64(key,alg);store64(key+8,flags);
    store64(key+16,id_n);store64(key+24,n);
    store64(key+32,point);store64(key+40,rp);
    cr_copy(ssk_id(key),id,id_n);
    return 1;
}

fn ssh_sk_new(rp,alg,pub,id,id_n,uv) {
    if !ssk_id_size(id_n) || !ssk_name(alg) || (uv!=0 && uv!=1)
       || !cr_span(id,id_n) || !cr_span(pub,fido_pub_size(alg)) {return 0;}
    let rn=fc_strlen(rp,255);
    if rn<4 {return 0;}
    let key=cr_alloc(ssk_size());if !key {return 0;}
    let c=sw_begin(key,ssk_blob(key),378);
    sw_text(c,ssk_name(alg));
    if alg== -7 {
        sw_text(c,"nistp256");sw_word(c,65);sw_byte(c,4);sw_bytes(c,pub,64);
    }else {sw_string(c,pub,32);}
    if !sw_string(c,rp,rn) || !ssk_finish(key,sw_size(c),1+4*uv,id,id_n) {
        return ssh_sk_free(key);
    }
    return key;
}

fn ssk_output(key,out,cap) {
    return cr_span(out,cap) && !cr_overlap(key,ssk_size(),out,cap);
}
fn ssh_sk_public(key,out,cap) {
    if !ssk_valid(key) || !ssk_output(key,out,cap) || cap<load64(key+24) {return -1;}
    let n=load64(key+24);
    cr_copy(out,ssk_blob(key),n);
    return n;
}
// One complete authorized_keys line with LF, no comment or NUL.
fn ssh_sk_line(key,out,cap) {
    if !ssk_valid(key) || !ssk_output(key,out,cap) {return -1;}
    let name=ssk_name(load64(key));let len=sw_len(name);
    let n=load64(key+24);let size=crypto_base64_size(n);
    if cap<len+size+2 || crypto_base64(ssk_blob(key),n,out+len+1,size)!=size {return -1;}
    cr_copy(out,name,len);store8(out+len,32);store8(out+len+size+1,10);
    return len+size+2;
}

// Security-key records can be shorter than a software Ed25519 record.
// Parse the exact same cipher/KDF profiles without a seed-size minimum.
fn ssk_profile(c) {
    let magic=sw_take(c,15);
    if !magic || !crypto_equal(magic,"openssh-key-v1",15) {return 0;}
    let cipher=sw_field(c);
    if !cipher {return 0;}
    if sw_eq(cipher,sw_length(c),"none") {
        if sw_match(c,"none") && sw_match(c,"") {return 8;}
        return 0;
    }
    if !sw_eq(cipher,sw_length(c),"aes256-ctr") || !sw_match(c,"bcrypt") {return 0;}
    let options=sw_field(c);
    if !options || sw_length(c)!=24 || cr_load32be(options)!=16
       || !skey_bcrypt_cost(cr_load32be(options+20)) {return 0;}
    return 16;
}
// Two checkints, the whole public blob, flags, a nonempty ID, an empty
// reserved string, a comment length, and at most one partial padding block.
fn ssk_private_size(n,bn,block) {
    return ssk_blob_size(bn) && n>=bn+22 && (n&(block-1))==0;
}
fn ssk_inner(c,p,n,blob,bn,block) {
    if !ssk_private_size(n,bn,block) || cr_load32be(p)!=cr_load32be(p+4)
       || !crypto_equal(p+8,blob,bn) {return 0;}
    sw_begin(c,p+8+bn,n-8-bn);
    let flags=sw_get8(c);
    let id=sw_field(c);let id_n=sw_length(c);
    if !ssk_flags_ok(flags) || !id || !ssk_id_size(id_n) || !sw_match(c,"") {return 0;}
    let comment=sw_get32(c);
    if !sw_ok(c) || !skey_tail(p+n-sw_left(c),sw_left(c),comment,block) {return 0;}
    let key=cr_alloc(ssk_size());if !key {return 0;}
    cr_copy(ssk_blob(key),blob,bn);
    if !ssk_finish(key,bn,flags,id,id_n) {return ssh_sk_free(key);}
    return key;
}
fn ssk_binary(c,p,n,pass,pass_n) {
    let block=ssk_profile(sw_begin(c,p,n));
    if !block || sw_get32(c)!=1 {return 0;}
    let blob=sw_field(c);let bn=sw_length(c);
    let priv=sw_field(c);let size=sw_length(c);
    if !blob || !priv || sw_left(c)!=0 || !ssk_private_size(size,bn,block) {return 0;}
    // The exact bcrypt options checked above place the salt at byte 47.
    if block==16 && !skey_decrypt(priv,size,pass,pass_n,p+47,cr_load32be(p+63)) {return 0;}
    return ssk_inner(c,priv,size,blob,bn,block);
}
fn ssh_sk_load(path,pass,pass_n) {
    if pass_n<0 || pass_n>1048576 {return 0;}
    if !cr_span(pass,pass_n) || fc_strlen(path,4095)<1 {return 0;}
    let size=288+65537;
    let w=cr_alloc(size);if !w {return 0;}
    let fd=syscall(2,path,0xa0900,0,0,0,0); // CLOEXEC, NOFOLLOW, NONBLOCK, NOCTTY
    if fd<0 {return cr_free(w,size);}
    let p=w+288;let n=skey_read(fd,w,p);
    let closed=syscall(3,fd,0,0,0,0,0);
    let key=0;
    if !closed && n {
        // The armor reader compacts toward the start before in-place decode.
        n=skey_unarmor(p,n,p);
        if n>0 {key=ssk_binary(w,p,n,pass,pass_n);}
    }
    cr_free(w,size);
    return key;
}

// Writer workspace: cursor, 2048 raw bytes, Base64, 3072 armored bytes.
// The largest record has 378 public bytes and a 1024-byte credential ID.
fn ssk_padding(n) {return (0-n)&7;}
fn ssk_encode(c,key) {
    let blob=ssk_blob(key);let bn=load64(key+24);
    sw_bytes(c,"openssh-key-v1",15);
    sw_text(c,"none");sw_text(c,"none");sw_word(c,0);
    sw_word(c,1);sw_string(c,blob,bn);
    let length=sw_take(c,4);let start=sw_size(c);
    let check=sw_take(c,8);
    if !check || !crypto_random(check,4) {return 0;}
    cr_copy(check+4,check,4);
    sw_bytes(c,blob,bn);sw_byte(c,load64(key+8));
    sw_string(c,ssk_id(key),load64(key+16));
    sw_word(c,0);sw_word(c,0); // reserved, comment
    let pad=ssk_padding(sw_size(c)-start);let i=0;
    while i<pad {i=i+1;sw_byte(c,i);}
    if !sw_ok(c) {return 0;}
    cr_store32be(length,sw_size(c)-start);
    return 1;
}
fn ssk_armor(w,key) {
    let raw=w+32;let body=w+2080;
    if !ssk_encode(sw_begin(w,raw,2048),key) {return 0;}
    let n=crypto_base64(raw,sw_size(w),body,3040);
    if n<=0 {return 0;}
    let c=sw_begin(w,w+5120,3072);
    sw_bytes(c,"-----BEGIN OPENSSH PRIVATE KEY-----\n",36);
    while n>0 {
        let line=70;if n<line {line=n;}
        sw_bytes(c,body,line);sw_byte(c,10);
        body=body+line;n=n-line;
    }
    if !sw_bytes(c,"-----END OPENSSH PRIVATE KEY-----\n",34) {return 0;}
    return sw_size(c);
}

// Stage an unnamed inode in the destination directory. Only link it
// after every byte, the exact permissions and fsync have succeeded.
// linkat(AT_EMPTY_PATH) never replaces an existing name (even a symlink).
fn ssk_write(fd,p,n) {
    while n>0 {
        let k=syscall(1,fd,p,n,0,0,0);
        if k>0 && k<=n {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    let r=syscall(74,fd,0,0,0,0,0);
    while r== -4 {r=syscall(74,fd,0,0,0,0,0);}
    return !r;
}
fn ssk_staged(st,uid,n) {
    return !load64(st+16) && cr_load32le(st+24)==0x8180
        && cr_load32le(st+28)==uid && load64(st+48)==n;
}
fn ssk_publish(w,path,n,data,bytes) {
    let split=n;
    while split && load8(path+split-1)!=47 {split=split-1;}
    let parent=".";
    if split {parent=w;cr_copy(parent,path,split);store8(parent+split,0);}
    let dir=syscall(2,parent,0x290000,0,0,0,0); // O_PATH | O_DIRECTORY | O_CLOEXEC
    if dir<0 {return 0;}
    let fd=syscall(257,dir,".",0x490001,384,0,0); // O_TMPFILE | O_WRONLY | O_CLOEXEC
    let ok=0;
    if fd>=0 {
        // The parent is pinned by dir. Reuse its path buffer for fstat.
        ok=!syscall(91,fd,384,0,0,0,0) && ssk_write(fd,data,bytes)
            && !syscall(5,fd,w,0,0,0,0) && ssk_staged(w,syscall(107,0,0,0,0,0,0),bytes)
            && !syscall(265,fd,"",dir,path+split,4096,0);
        syscall(3,fd,0,0,0,0,0);
    }
    syscall(3,dir,0,0,0,0,0);
    return ok;
}
fn ssh_sk_save(key,path) {
    if !ssk_valid(key) {return 0;}
    let n=fc_strlen(path,4095);
    if n<1 || load8(path+n-1)==47 {return 0;}
    let w=cr_alloc(8192);if !w {return 0;}
    let bytes=ssk_armor(w,key);
    let ok=bytes>0 && ssk_publish(w,path,n,w+5120,bytes);
    cr_free(w,8192);
    return ok;
}
