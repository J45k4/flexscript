import "../kex.flex";

fn test_proposal(s,w) {
    let c=w;let p=w+3072;
    let n=kx_propose(c,p,1,1);
    if n<=0 {return 1;}
    store64(st_rx(s)+48,1);
    if kx_negotiate(s,c,p,n)!=1 || !load64(s+48) {return 2;}
    // Strict peers cannot have sent a pre-KEX packet, even IGNORE.
    store64(st_rx(s)+48,2);
    if kx_negotiate(s,c,p,n) {return 3;}
    store64(st_rx(s)+48,1);
    let at=0;
    while at<n {
        if kx_negotiate(s,c,p,at) {return 4;}
        at=at+1;
    }
    if kx_negotiate(s,c,p,n+1) {return 5;}
    store8(p+n-1,1);
    if kx_negotiate(s,c,p,n) {return 6;}
    store8(p+n-1,0);store8(p+n-5,1);
    if kx_negotiate(s,c,p,n)!=1 {return 7;}
    // An optimistic first choice different from ours must be discarded.
    let start=p+21;let len=cr_load32be(p+17);
    let alg="other,curve25519-sha256";
    let size=sw_len(alg);
    cr_copy(start+size,start+len,n-21-len);
    cr_copy(start,alg,size);cr_store32be(p+17,size);
    n=n-len+size;
    if kx_negotiate(s,c,p,n)!=2 || load64(s+48) {return 8;}
    store8(start,44);
    if kx_negotiate(s,c,p,n) {return 9;}
    store8(start,97);store8(start+6,88);
    if kx_negotiate(s,c,p,n) {return 10;}
    if kx_find("one,",4,"one")!= -1 || kx_find("one,,two",8,"two")!= -1
        || kx_find("zero,two",8,"two")!=1 || kx_find("one,two",7,"one")!=2
        || kx_find("one,two",7,"three") || kx_find("x y",3,"x y")!= -1 {return 11;}
    return 0;
}
fn test_mpint(w) {
    let k=w+64;let p=w+160;
    cr_fill(k,0,32);
    if kx_mpint(p,k) {return 12;}
    let i=31;
    while i>=0 {
        let v=1;
        while v<=255 {
            store8(k+i,v);cr_fill(p,0xa5,38);
            let n=kx_mpint(p,k);
            let extra=v>=128;
            if n!=36-i+extra || cr_load32be(p)!=n-4 || load8(p+n)!=0xa5
                || (extra && load8(p+4)!=0) || !crypto_equal(p+4+extra,k+i,32-i) {return 13;}
            v=v+1;
        }
        i=i-1;
    }
    return 0;
}
// Make deterministic byte strings for transcript.py. The interpreted
// address of each key and the two KEXINITs differs between client/server.
fn test_hash(s,w,server,epoch,zeros,high) {
    cr_fill(w,0,4096);store64(s+8,server);store64(s+40,epoch);
    let i=0;
    while i<32 {
        store8(st_pub(s)+i,i);store8(w+64+i,64+i);store8(w+96+i,96+i);
        store8(st_sid(s)+i,224+i);
        if i>=zeros {store8(w+128+i,1+i+high*128);}
        i=i+1;
    }
    let vc="SSH-2.0-Client";let vs="SSH-2.0-Server";
    let peer=vs;if server {peer=vc;}
    cr_copy(s+384,peer,sw_len(peer));store64(s+104,sw_len(peer));
    let local=37+server;let remote=38-server;
    store64(w+240,local);store64(w+248,remote);
    i=0;while i<local {store8(w+2048+i,20+i+server);i=i+1;}
    i=0;while i<remote {store8(w+3072+i,21+i-server);i=i+1;}
    if !kx_hash(s,w) || !kx_derive(s,w) {return 0;}
    return 1;
}
fn test_emit(p,n) {return syscall(1,1,p,n,0,0,0)==n;}
fn test_transcripts(s,w,emit) {
    let i=0;
    while i<256 {
        let epoch=(i>>6)&1;
        if !test_hash(s,w,i>>7,epoch,(i>>1)&31,i&1) {return 14;}
        if !epoch && !crypto_equal(st_sid(s),w+200,32) {return 15;}
        if epoch && load8(st_sid(s))!=224 {return 16;}
        if emit && (!test_emit(w+200,32) || !test_emit(st_sid(s),32) || !test_emit(w+384,128)) {return 17;}
        i=i+1;
    }
    return 0;
}
fn main(argc,argv) {
    let w=cr_alloc(265216);let s=cr_alloc(st_size());
    if !w || !s {return 20;}
    let rc=test_proposal(s,w);
    if !rc {rc=test_mpint(w);}
    if !rc {rc=test_transcripts(s,w,argc==2);}
    cr_free(w,265216);cr_free(s,st_size());return rc;
}
