// Exercise negotiation, both hybrid components and the trust boundary
// independently from the OpenSSH fixture. Use disposable keys only.
import "../transport.flex";

fn ht_names(s) {
    let list=st_kex_list(s);let names=st_host_list(s);
    let order="curve25519-sha256,mlkem768x25519-sha256";
    let size=sw_len(order);
    if !kx_policy(list,128,order,1) || !kx_policy(names,512,kx_default_host(),2)
        || kx_policy(list,128,"",1) || kx_policy(list,128,"curve25519-sha256,",1)
        || kx_policy(list,128,"curve25519-sha256,curve25519-sha256",1)
        || kx_policy(list,128,"mlkem768x25519-sha256,unknown",1)
        || kx_policy(list,size,order,1) || !sw_eq(list,size,order)
        || kx_policy(names,512,"ssh-rsa",2) || kx_policy(names,512,"ssh-ed25519,ssh-ed25519",2)
        || !sw_eq(names,sw_len(names),kx_default_host()) {return 1;}
    // Clients keep local precedence, servers honor the client's ranking.
    if kx_select(1,kx_default_kex(),order,size,0)!=9 || kx_select(1,kx_default_kex(),order,size,1)!=6
        || kx_select(1,order,kx_default_kex(),size,0)!=5 || kx_select(1,order,kx_default_kex(),size,1)!=10
        || kx_select(1,kx_default_kex(),"curve25519-sha256,",18,0)
        || kx_select(1,"curve25519-sha256","mlkem768x25519-sha256",21,0) {return 2;}
    let id=1;
    while id<=8 {
        let name=shk_name(id);let n=sw_len(name);
        if kx_id(2,name,n)!=id || kx_select(2,names,name,n,0)!=(id<<2)+2
            || kx_id(2,name,n-1) {return 3;}
        id=id+1;
    }
    return 0;
}
fn ht_parts(a,b) {
    if !crypto_random(a+32,32) || !crypto_random(b+32,32) || !kx_public(a,1) {return 4;}
    cr_copy(kx_qc(b,1),kx_qc(a,1),1216);
    if !kx_encaps(b,1) {return 5;}
    cr_copy(kx_qs(a,1),kx_qs(b,1),1120);
    if !kx_decaps(a,1) || !crypto_equal(kx_parts(a),kx_parts(b),64)
        || !crypto_equal(a+128,b+128,32) {return 6;}
    // Recompute the digest from the separate key agreement outputs.
    let p=a+1024;
    if !crypto_mlkem768_decaps(kx_dk(a),kx_qs(a,1),p)
        || !crypto_x25519(a+32,kx_qs(a,1)+1088,p+32)
        || !crypto_sha256(p,64,p+64) || !crypto_equal(p+64,a+128,32) {return 7;}
    // Both roles reject an all-zero X25519 share even alongside a valid KEM.
    cr_fill(kx_qs(a,1)+1088,0,32);cr_fill(kx_qc(b,1)+1184,0,32);
    if kx_decaps(a,1) || kx_encaps(b,1) {return 8;}
    let n=0;
    while n<=1217 {
        if kx_share_size(0,1,n)!=(n==1120) || kx_share_size(1,1,n)!=(n==1216)
            || kx_share_size(0,0,n)!=(n==32) || kx_share_size(1,0,n)!=(n==32) {return 9;}
        n=n+1;
    }
    return 0;
}
// The verification result is supplied here. Hostkey tests exercise the
// signature algorithms. Every rekey must leave the initial evidence intact.
fn ht_continuity(s,w) {
    let key=w;let sig=w+32768;
    cr_fill(key,42,32768);cr_fill(sig,19,2048);
    let id=1;
    while id<=8 {
        let bn=32768;let sn=2048;
        if id==1 {bn=51;sn=83;}
        else if id==2 {bn=104;}
        else if id<5 {bn=279;}
        store64(s+40,0);
        if kx_retain(s,id,key,bn,sig,sn,0) || kx_retain(s,id,key,bn,sig,sn,2)
            || !kx_retain(s,id,key,bn,sig,sn,1) || st_host_id(s)!=id
            || st_host_len(s)!=bn || st_signature_len(s)!=sn
            || !crypto_equal(st_host_blob(s),key,bn) || !crypto_equal(st_signature_blob(s),sig,sn) {return 10;}
        store64(s+40,1);store8(sig,20);
        if !kx_retain(s,id,key,bn,sig,sn,1) || load8(st_signature_blob(s))!=19
            || kx_retain(s,id,key,bn-1,sig,sn,1) || kx_retain(s,id,key,bn+1,sig,sn,1) {return 11;}
        // Try a single changed byte at every offset of each raw key.
        // For maximum-sized certificates, sample both ends and the middle.
        let i=0;let count=bn;
        if id>4 {count=3;}
        while i<count {
            let at=i;
            if id>4 {at=i*(bn-1)/2;}
            store8(key+at,0);
            if kx_retain(s,id,key,bn,sig,sn,1) || load8(st_host_blob(s)+at)!=42 {return 12;}
            store8(key+at,42);i=i+1;
        }
        store8(sig,19);id=id+1;
    }
    return 0;
}
fn ht_compression(s) {
    if !st_zip_install(s,1,1) || !st_zip_install(s,0,1) {return 13;}
    let phase=0;
    while phase<=3 {
        store64(s+32,phase);
        if ssh_compression(s,0)!=(phase==3) || ssh_compression(s,1)!=(phase==3) {return 14;}
        phase=phase+1;
    }
    let receive=load64(st_zip_slot(s,0));
    if !st_zip_install(s,1,0) || !ssh_compression(s,0) || ssh_compression(s,1)
        || load64(st_zip_slot(s,0))!=receive || ssh_compression(s,2) {return 15;}
    st_zip_close(s);
    if ssh_compression(s,0) || load64(s+594272) {return 16;}
    return 0;
}
fn main() {
    let s=cr_alloc(st_size());let a=cr_alloc(kx_work_size());let b=cr_alloc(kx_work_size());
    if !s || !a || !b {return 17;}
    let rc=ht_names(s);
    if !rc {rc=ht_parts(a,b);}
    if !rc {rc=ht_continuity(s,a);}
    if !rc {rc=ht_compression(s);}
    st_zip_close(s);cr_free(s,st_size());cr_free(a,kx_work_size());cr_free(b,kx_work_size());
    return rc;
}
