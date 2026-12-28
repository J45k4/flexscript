import "../kex.flex";

fn test_proposal(s,w) {
    let c=w;let p=w+3072;
    let n=kx_propose(s,c,p,1,1);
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
    let alg="other,curve25519-sha256,kex-strict-s-v00@openssh.com";
    let size=sw_len(alg);
    cr_copy(w+1024,start+len,n-21-len);
    cr_copy(start+size,w+1024,n-21-len);
    cr_copy(start,alg,size);cr_store32be(p+17,size);
    n=n-len+size;
    if kx_negotiate(s,c,p,n)!=2 || !load64(s+48) {return 8;}
    store8(start,44);
    if kx_negotiate(s,c,p,n) {return 9;}
    store8(start,97);store8(start+6,88);
    if kx_negotiate(s,c,p,n) {return 10;}
    if kx_find("one,",4,"one")!= -1 || kx_find("one,,two",8,"two")!= -1
        || kx_find("zero,two",8,"two")!=1 || kx_find("one,two",7,"one")!=2
        || kx_find("one,two",7,"three") || kx_find("x y",3,"x y")!= -1 {return 11;}
    cr_fill(p,97,65);store8(p+65,0);
    if kx_find(p,65,"other")!= -1 || kx_name_size(p,64)!=64 {return 30;}
    store8(p+64,44);store8(p+65,122);
    if kx_find(p,66,"z")!=1 || kx_find(p,65,"z")!= -1 {return 31;}
    store8(p+65,127);if kx_find(p,66,"z")!= -1 {return 32;}
    return 0;
}
fn test_offer(s,w,strict,c2s,s2c) {
    let p=w+3072;
    let c=sw_begin(w,p,1024);sw_byte(c,20);sw_take(c,16);
    kx_put_names(c,kx_default_kex(),!st_server(s),strict);sw_text(c,"ssh-ed25519");
    sw_text(c,c2s);sw_text(c,s2c);
    sw_text(c,"");sw_text(c,"other-mac");
    sw_text(c,"none");sw_text(c,"none");sw_text(c,"");sw_text(c,"");
    sw_byte(c,0);sw_word(c,0);
    return kx_negotiate(s,w,p,sw_size(c));
}
fn test_direction(d,w,id,dir) {
    if load64(d+56)!=id || load64(d+32) || load64(d+40) || load64(d+48) {return 0;}
    if id==3 {return crypto_equal(d+64,kx_key(w,dir),64);}
    return crypto_equal(d+16,w+384+dir*32,12)
        && crypto_equal(sp_gcm_key(d,id),kx_key(w,dir),id*16);
}
fn test_ciphers(s,w,server) {
    store64(s+8,server);store64(s+40,0);
    store64(st_rx(s)+48,1);
    let a="unknown,aes128-gcm@openssh.com,chacha20-poly1305@openssh.com";
    let b="aes128-gcm@openssh.com,aes256-gcm@openssh.com";
    if !test_offer(s,w,1,a,b) || load64(st_pending(s,0))!=3-2*server
        || load64(st_pending(s,1))!=2-server {return 21;}
    // Unknown names, invalid suffixes after a supported cipher, and a
    // missing common cipher in either direction cannot select a fallback.
    if test_offer(s,w,1,"",b) || test_offer(s,w,1,"aes128-ctr",b)
        || test_offer(s,w,1,a,"none") || test_offer(s,w,1,a,"aes256-gcm@openssh.com,")
        || test_offer(s,w,1,"aes128-gcm@openssh.com,,other",b)
        || test_offer(s,w,1,a,"aes128-gcm@openssh.com,x y")
        || test_offer(s,w,1,"aes256-gcm@openssh.comx",b) {return 22;}
    if load64(st_pending(s,0))!=3-2*server || load64(st_pending(s,1))!=2-server {return 23;}
    let chacha=sp_cipher_name(3);
    if test_offer(s,w,0,chacha,b) || test_offer(s,w,0,b,chacha)
        || !test_offer(s,w,0,b,b) || load64(s+48) {return 24;}
    store64(s+40,1);
    if test_offer(s,w,1,chacha,chacha) || load64(s+48) {return 25;}
    // A strict connection keeps its initial policy even on rekeys where
    // neither side sends the strict-KEX marker. Switch both directions.
    store64(s+48,1);
    let i=0;
    while i<2048 {store8(w+i,i*17+1);i=i+1;}
    let tx=st_tx(s);let rx=st_rx(s);
    i=0;
    while i<9 {
        let c2s=i/3+1;let s2c=i%3+1;
        if !test_offer(s,w,0,sp_cipher_name(c2s),sp_cipher_name(s2c)) {return 26;}
        let out=c2s;let in=s2c;
        if server {out=s2c;in=c2s;}
        cr_copy(w+2048,rx,128);
        if !kx_install(s,w,1) || !test_direction(tx,w,out,server)
            || !crypto_equal(w+2048,rx,128) {return 27;}
        cr_copy(w+2048,tx,128);
        if !kx_install(s,w,0) || !test_direction(rx,w,in,!server)
            || !crypto_equal(w+2048,tx,128) {return 28;}
        if !sw_eq(ssh_cipher_tx(s),sw_len(ssh_cipher_tx(s)),sp_cipher_name(out))
            || !sw_eq(ssh_cipher_rx(s),sw_len(ssh_cipher_rx(s)),sp_cipher_name(in)) {return 29;}
        sp_advance(tx,36);sp_advance(rx,36);i=i+1;
    }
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
fn test_hash(s,w,server,epoch,zeros,high,hybrid) {
    cr_fill(w,0,4096);store64(s+288,1+hybrid);store64(s+8,server);store64(s+40,epoch);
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
    if hybrid {
        // These synthetic strings test the transcript separately from the
        // host signature check. Include the maximum accepted host blob.
        let bn=72+zeros;if zeros==31 {bn=st_host_max();}
        i=0;while i<bn {store8(st_out(s)+i,i*5+17);i=i+1;}
        i=0;while i<1216 {store8(kx_qc(w,1)+i,i*7+3);i=i+1;}
        i=0;while i<1120 {store8(kx_qs(w,1)+i,i*13+1);i=i+1;}
        if !kx_transcript(s,w,st_out(s),bn) || load64(w+232)!=36 {return 0;}
    }else if !kx_hash(s,w) {return 0;}
    return kx_derive(s,w);
}
fn test_emit(p,n) {return syscall(1,1,p,n,0,0,0)==n;}
fn test_transcripts(s,w,emit,hybrid) {
    store64(st_pending(s,0),3);store64(st_pending(s,1),3);
    let i=0;
    while i<256 {
        let epoch=(i>>6)&1;
        if !test_hash(s,w,i>>7,epoch,(i>>1)&31,i&1,hybrid) {return 14;}
        if !epoch && !crypto_equal(st_sid(s),w+200,32) {return 15;}
        if epoch && load8(st_sid(s))!=224 {return 16;}
        if (emit&1) && (!test_emit(w+200,32) || !test_emit(st_sid(s),32) || !test_emit(w+384,128)) {return 17;}
        if (emit&2) && !test_emit(kx_key(w,0),128) {return 18;}
        i=i+1;
    }
    return 0;
}
fn main(argc,argv) {
    let w=cr_alloc(kx_work_size());let s=cr_alloc(st_size());
    if !w || !s {return 20;}
    let rc=test_proposal(s,w);
    if !rc {rc=test_ciphers(s,w,0);}
    if !rc {rc=test_ciphers(s,w,1);}
    if !rc {rc=test_mpint(w);}
    if !rc && argc<=3 {rc=test_transcripts(s,w,argc-1,0);}
    if !rc && (argc==1 || argc==4) {rc=test_transcripts(s,w,argc-1,1);}
    cr_free(w,kx_work_size());cr_free(s,st_size());return rc;
}
