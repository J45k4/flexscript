// OpenSSH openssh-key-v1 Ed25519 private keys for native Linux x86-64.
// Everything after unarmoring operates on a private, wipeable copy.
import "../crypto/aes.flex";
import "../crypto/base64.flex";
import "../crypto/curve25519.flex";
import "bcrypt.flex";

fn skey_size(n) {return n>0 && n<=65536;}

fn skey_output(pass,pass_n,seed_out) {
    return pass_n<=1048576 && cr_span(pass,pass_n) && cr_span(seed_out,32)
        && !cr_overlap(pass,pass_n,seed_out,32);
}

// Require one complete armor, including the final newline. Accept LF or
// CRLF consistently. All body lines have the same width, except that the
// last can be shorter. The Base64 decoder checks padding and unused bits.
fn skey_unarmor(input,n,w) {
    if n<75 || !crypto_equal(input,"-----BEGIN OPENSSH PRIVATE KEY-----",35) {return -1;}
    let eol=1;
    if load8(input+35)==13 {eol=2;}
    let end=n-eol-33;
    if load8(input+34+eol)!=10 || load8(input+n-1)!=10
       || (eol==2 && load8(input+n-2)!=13)
       || !crypto_equal(input+end,"-----END OPENSSH PRIVATE KEY-----",33) {return -1;}
    let at=35+eol;
    let width=0;
    let used=0;
    while at<end {
        let start=at;
        while at<end && load8(input+at)!=10 && load8(input+at)!=13 {
            store8(w+used,load8(input+at));
            used=used+1;
            at=at+1;
        }
        let len=at-start;
        if !len || end-at<eol || (eol==2 && load8(input+at)!=13)
           || load8(input+at+eol-1)!=10 {return -1;}
        at=at+eol;
        if !width {width=len;}
        if len>width || (at!=end && len!=width) {return -1;}
    }
    return crypto_unbase64(w,used,w,used);
}

// Compare the fixed wire bytes as big-endian words. Overlapping reads
// cover the 15-byte magic "openssh-key-v1" including its terminating NUL.
fn skey_profile(p,n) {
    if n<234 || cr_load64be(p)!=0x6f70656e7373682d || cr_load64be(p+7)!=0x2d6b65792d763100 {return 0;}
    // string("none"), string("none"), empty string.
    if cr_load64be(p+15)==0x000000046e6f6e65 && cr_load64be(p+23)==0x000000046e6f6e65
       && cr_load32be(p+31)==0 {return 8;}
    // string("aes256-ctr"), string("bcrypt"), options carrying a
    // 16-byte salt string and a bounded uint32 cost.
    if n>=274 && cr_load32be(p+15)==10 && cr_load64be(p+19)==0x6165733235362d63
       && cr_load32be(p+25)==0x2d637472 && cr_load32be(p+29)==6
       && cr_load32be(p+33)==0x62637279 && cr_load32be(p+35)==0x72797074
       && cr_load32be(p+39)==24 && cr_load32be(p+43)==16
       && skey_bcrypt_cost(cr_load32be(p+63)) {return 16;}
    return 0;
}

// One public key, serialized as string("ssh-ed25519") || string(pub).
fn skey_public(list) {
    let name="ssh-ed25519";
    return cr_load32be(list)==1 && cr_load32be(list+4)==51
        && cr_load32be(list+8)==11 && load64(list+12)==load64(name)
        && load64(list+15)==load64(name+3)
        && cr_load32be(list+23)==32;
}

// The private section consumes the rest of the file, with 131 bytes
// preceding the comment. Even an empty comment must fit in the frame.
fn skey_private_size(declared,remaining,block) {
    return remaining>=131 && declared==remaining && (remaining&(block-1))==0;
}

// OpenSSH AES-CTR increments the entire 128-bit big-endian IV.
fn skey_counter(iv) {
    let lo=cr_load64be(iv+8);
    let hi=cr_load64be(iv);
    cr_store64be(iv,hi+(lo== -1));
    cr_store64be(iv+8,lo+1);
    return 0;
}

// Caller checked that n is a multiple of 16. The 304-byte workspace
// contains the key and IV, the expanded round keys and one stream block.
fn skey_ctr(w,p,n) {
    let iv=w+32;
    let rk=w+48;
    let stream=w+288;
    cr_aes_expand(rk,w,32);
    let at=0;
    while at<n {
        cr_copy16(stream,iv);
        cr_aes_encrypt(rk,14,stream);
        cr_gcm_xor(stream,p+at,16,p+at);
        skey_counter(iv);
        at=at+16;
    }
    return 1;
}
fn skey_decrypt(p,n,pass,pass_n,salt,rounds) {
    let w=cr_alloc(304);
    if !w {return 0;}
    let ok=skey_bcrypt_pbkdf(pass,pass_n,salt,rounds,w) && skey_ctr(w,p,n);
    cr_free(w,304);
    return ok;
}

// A comment is an SSH cstring (no embedded zero). OpenSSH pads with
// 1,2,... through the next block boundary, with no full padding block.
fn skey_tail_size(comment_n,remaining,block) {
    return comment_n<=remaining && remaining-comment_n<block;
}
// After the size check there are at most 15 padding bytes. Check the
// first eight together when present, then the remaining zero to seven.
fn skey_padding(p,n) {
    let first=1;
    if n>=8 {
        if load64(p)!=0x0807060504030201 {return 0;}
        p=p+8;n=n-8;first=9;
    }
    return (!n || load8(p)==first) && (n<2 || load8(p+1)==first+1)
        && (n<3 || load8(p+2)==first+2) && (n<4 || load8(p+3)==first+3)
        && (n<5 || load8(p+4)==first+4) && (n<6 || load8(p+5)==first+5)
        && (n<7 || load8(p+6)==first+6);
}
fn skey_tail(p,remaining,comment_n,block) {
    if !skey_tail_size(comment_n,remaining,block) {return 0;}
    let i=0;
    while i<comment_n {
        if !load8(p+i) {return 0;}
        i=i+1;
    }
    return skey_padding(p+comment_n,remaining-comment_n);
}

// This is the only write to the caller's seed buffer.
fn skey_release(seed_out,seed,derived,pub) {
    if !crypto_equal(derived,pub,32) {return 0;}
    cr_copy(seed_out,seed,32);
    return 1;
}

// Two checkints, the same 51-byte public blob and string(seed || pub).
fn skey_inner(p,blob) {
    return cr_load32be(p)==cr_load32be(p+4) && crypto_equal(p+8,blob,19)
        && crypto_equal(p+27,blob+19,32) && cr_load32be(p+59)==64
        && crypto_equal(p+95,blob+19,32);
}

// Reuse the checked private copy of pub as scratch for deriving the
// actual public key from the seed.
fn skey_private(p,n,block,blob,seed_out) {
    if !skey_inner(p,blob)
       || !skey_tail(p+131,n-131,cr_load32be(p+127),block) {return 0;}
    return crypto_ed25519_public(p+63,p+95)
        && skey_release(seed_out,p+63,p+95,blob+19);
}

fn skey_binary(p,n,pass,pass_n,seed_out) {
    let block=skey_profile(p,n);
    if !block {return 0;}
    let list=p+35;
    if block==16 {list=p+67;}
    let priv=list+63;
    let size=n-(priv-p);
    if !skey_public(list) || !skey_private_size(cr_load32be(list+59),size,block) {return 0;}
    if block==16 && !skey_decrypt(priv,size,pass,pass_n,p+47,cr_load32be(p+63)) {return 0;}
    return skey_private(priv,size,block,list+8,seed_out);
}

// PATH_MAX includes the terminator. Keep the entire name separate from
// the output, including its terminating zero.
fn skey_path(path,seed_out) {
    if !cr_span(path,4096) {return 0;}
    let n=0;
    while n<4096 && load8(path+n) {n=n+1;}
    return n>0 && n<4096 && !cr_overlap(path,n+1,seed_out,32);
}

// Linux x86-64 struct stat. Require a singly linked regular file owned by
// the effective user with exactly mode 0400 or 0600, even when privileged.
fn skey_file_meta(st,uid) {
    let mode=cr_load32le(st+24);
    return (mode==0x8100 || mode==0x8180) && cr_load32le(st+28)==uid
        && load64(st+16)==1 && skey_size(load64(st+48));
}

// Retry EINTR at the same address. A byte beyond the expected end, or
// any other error, must fail before advancing the cursor.
fn skey_read_count(left,got) {
    if got== -4 {return 0;}
    if got<0 || got>left {return -1;}
    return got;
}

// Check the opened descriptor before and after the read. Read one byte
// beyond the declared length to require EOF. Reject short/long reads and
// changed size, modification time or inode change time.
fn skey_read(fd,st,data) {
    let uid=syscall(107,0,0,0,0,0,0);
    if syscall(5,fd,st,0,0,0,0) || !skey_file_meta(st,uid) {return 0;}
    let n=load64(st+48);
    let at=0;
    let got=1;
    while got {
        got=syscall(0,fd,data+at,n+1-at,0,0,0);
        let count=skey_read_count(n-at,got);
        if count<0 {return 0;}
        at=at+count;
    }
    let after=st+144;
    if at!=n || syscall(5,fd,after,0,0,0,0) || !skey_file_meta(after,uid)
       || load64(after+48)!=n || !crypto_equal(st+88,after+88,32) {return 0;}
    return n;
}

// Parse exactly n armored bytes, no NUL terminator. The 32-byte seed
// destination must be separate from both inputs. A plain key ignores
// the passphrase. Failure returns 0 with the destination untouched.
fn ssh_key_parse(input,n,pass,pass_n,seed_out) {
    if !skey_size(n) || !cr_span(input,n) || !skey_output(pass,pass_n,seed_out)
       || cr_overlap(input,n,seed_out,32) {return 0;}
    let w=cr_alloc(n);
    if !w {return 0;}
    let size=skey_unarmor(input,n,w);
    let ok=size>0 && skey_binary(w,size,pass,pass_n,seed_out);
    cr_free(w,n);
    return ok;
}

// Open only the explicit NUL-terminated path, using O_RDONLY | O_NOCTTY |
// O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC. No prompt or implicit key lookup.
fn ssh_key_load(path,pass,pass_n,seed_out) {
    if !skey_output(pass,pass_n,seed_out) || !skey_path(path,seed_out) {return 0;}
    let size=288+65537;
    let w=cr_alloc(size);
    if !w {return 0;}
    let fd=syscall(2,path,0xa0900,0,0,0,0);
    if fd<0 {return cr_free(w,size);}
    let n=skey_read(fd,w,w+288);
    let closed=syscall(3,fd,0,0,0,0,0);
    let ok=n>0 && !closed && ssh_key_parse(w+288,n,pass,pass_n,seed_out);
    cr_free(w,size);
    return ok;
}
