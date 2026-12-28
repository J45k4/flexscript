// Contracts over the live security-key codec and SSH login decisions.
// No external verifier, device, syscall or crypto operation is trusted.
import "../sk.flex";

// Neither the username, key, device nor PIN needs to be readable before
// host trust. A pre-trust session cannot reach an authenticator request.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8),bytes(4120,16);
ensures !result && load64(4128)==1 && !load64(4104) && !load64(4120);
fn ssk_prove_no_credentials(user,key,dev,pin,n,mfa) {
    store64(4104,0);store64(4120,0);store64(4128,1);
    return ssh_auth_sk(4096,user,key,dev,pin,n,mfa);
}

reads nothing;
modifies nothing;
ensures result==(reply==2 && mfa==1);
fn ssk_prove_continue(reply,mfa) {return ssk_continue(reply,mfa);}

// Distinguish the three identity flags from the authenticatorData bits.
// Only an explicit success with UP can release a signature. A supplied
// PIN or the identity's verification bit independently makes UV required.
reads nothing;
modifies nothing;
ensures result==(flags==1 || flags==5 || flags==33 || flags==37);
fn ssk_prove_flags(flags) {return ssk_flags_ok(flags);}

// Field bounds and all four bytes of the mandatory SSH application
// namespace. UTF-8 validation and the embedded-NUL check follow this gate.
requires n>=0 && n<=65536 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n>=4 && n<=255 && load8(p)==115 && load8(p+1)==115
    && load8(p+2)==104 && load8(p+3)==58);
fn ssk_prove_namespace(p,n) {return ssk_namespace(p,n);}

requires n>=0 && n<=63;
reads nothing;
modifies nothing;
ensures result==(ok==1 && (stored==1 || stored==5 || stored==33 || stored==37)
    && (flags==1 || flags==5 || flags==9 || flags==13 || flags==25 || flags==29)
    && ((n==0 && (stored==1 || stored==33)) || (flags&4)!=0));
fn ssk_prove_approval(ok,stored,flags,n) {
    return ssk_flags_ok(stored) && ssk_approved(ok,flags,ssk_require_uv(stored,n));
}

requires n<=0 || n>1024;
reads nothing;
modifies nothing;
ensures !result;
fn ssk_prove_bad_id(rp,alg,pub,id,n,uv) {return ssh_sk_new(rp,alg,pub,id,n,uv);}

requires n<0 || n>1048576;
reads nothing;
modifies nothing;
ensures !result;
fn ssk_prove_bad_pass(path,pass,n) {return ssh_sk_load(path,pass,n);}

// All record lengths, including the minimum one-byte Ed25519 handle
// and the maximum uncompressed P-256 point, application and ID.
requires n>=0 && n<=65536 && (block==8 || block==16);
reads nothing;
modifies nothing;
ensures result==(bn>=74 && bn<=378 && n>=bn+22
    && ((block==8 && n%8==0) || (block==16 && n%16==0)));
ensures !result || (n>=96 && n-8-bn>=14);
fn ssk_prove_extent(n,bn,block) {return ssk_private_size(n,bn,block);}

requires bn>=74 && bn<=378 && id_n>=1 && id_n<=1024;
reads nothing;
modifies nothing;
ensures result>=217 && result<=1849;
fn ssk_prove_storage(bn,id_n) {
    let payload=8+bn+1+4+id_n+4+4;
    let padded=payload+ssk_padding(payload);
    let bytes=47+bn+padded;
    let encoded=crypto_base64_size(bytes);
    assert padded%8==0 && padded>=payload && padded-payload<8;
    assert bytes<=2048 && encoded>0 && encoded<=3040;
    assert 36+encoded+(encoded+69)/70+34<=3072;
    let blob=ssk_blob(4096);let id=ssk_id(4096);let end=4096+ssk_size();
    assert blob+bn+1<=id;
    assert id+id_n<=end;
    return bytes;
}

// All output capacities, including signed overflow at the end of a span.
requires key>0 && key<=0x7fffffffffffffff-1456;
reads nothing;
modifies nothing;
ensures result==(n>=0 && out>=0 && out<=0x7fffffffffffffff-n
    && (n==0 || (out>0 && (out+n<=key || key+1456<=out))));
fn ssk_prove_output(key,out,n) {return ssk_output(key,out,n);}

// Only an unlinked, regular, exact-mode 0600 inode of the intended size
// and owner is eligible for publication.
requires readable_bytes(st,56);
reads bytes(st,56);
modifies nothing;
ensures result==(load64(st+16)==0 && (load64(st+24)&0xffffffff)==0x8180
    && ((load64(st+24)>>32)&0xffffffff)==uid && load64(st+48)==n);
fn ssk_prove_staged(st,uid,n) {return ssk_staged(st,uid,n);}

// Two positive mpints have 1..33 data bytes apiece. The SSH header adds
// 38 bytes for the algorithm, four for the signature field and five for
// the flags and counter. All encodings fit the allocated staging buffers.
requires r>=5 && r<=37 && s>=5 && s<=37;
reads nothing;
modifies nothing;
ensures result>=57 && result<=121;
fn ssk_prove_pair_space(r,s) {
    let n=38+4+r+s+5;
    let enough=ssk_capacity(-7,n);
    assert enough && 32+n<=160 && 160+r+s<=240;
    return n;
}
reads nothing;
modifies nothing;
ensures result==((alg== -7 && n>=57) || (alg== -8 && n>=103));
fn ssk_prove_capacity(alg,n) {return ssk_capacity(alg,n);}

// The literals include the complete OpenSSH suffix and a terminating NUL.
reads nothing;
modifies nothing;
fn ssk_prove_names() {
    let a=ssk_name(-7);let b=ssk_name(-8);
    assert load64(a)==0x61736463652d6b73 && load64(a+8)==0x696e2d326168732d;
    assert load64(a+16)==0x6f40363532707473 && load64(a+24)==0x632e6873736e6570;
    assert load64(a+27)==0x006d6f632e687373;
    assert load64(b)==0x652d6873732d6b73 && load64(b+8)==0x6f40393135353264;
    assert load64(b+16)==0x632e6873736e6570 && load64(b+19)==0x006d6f632e687373;
    return 0;
}

// All bytes following the Ed25519 algorithm name, including the five
// bytes outside the 64-byte signature string. Data bytes are arbitrary.
requires writable_bytes(4096,105) && readable_bytes(8192,69);
reads bytes(4096,105),bytes(8192,69);
modifies bytes(4096,105);
ensures result==1 && load64(4112)==73;
ensures load8(4128)==0 && load8(4129)==0 && load8(4130)==0 && load8(4131)==64;
ensures forall i in 0..64: load8(4132+i)==old(load8(8192+i));
ensures forall j in 0..5: load8(4196+j)==old(load8(8256+j));
fn ssk_prove_ed_signature() {
    return ssk_signature_fields(sw_begin(4096,4128,73),-8,8192,0);
}
