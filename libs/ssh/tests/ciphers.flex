// A test peer offers exactly one cipher in each direction on rekey.
// Exercise the ordinary production negotiator as both client and server,
// including mixed directions and transitions to shorter and longer keys.
import "../auth.flex";

fn cipher_offer(s,w,c2s,s2c) {
    let n=kx_peer_init(s);
    if !n || n>262144 {return 0;}
    cr_copy(w+3072,st_in(s),n);store64(w+248,n);
    let c=sw_begin(w,w+3072,n);
    let a=sp_cipher_name(c2s);let b=sp_cipher_name(s2c);
    if sw_get8(c)!=20 || !sw_take(c,16) || kx_choice(c,"curve25519-sha256")<=0
        || kx_choice(c,"ssh-ed25519")<=0 || kx_choice(c,a)<=0 || kx_choice(c,b)<=0 {return 0;}
    sw_begin(c,w+2048,1024);sw_byte(c,20);
    if !crypto_random(sw_take(c,16),16) {return 0;}
    sw_text(c,"curve25519-sha256");sw_text(c,"ssh-ed25519");
    sw_text(c,a);sw_text(c,b);sw_text(c,"");sw_text(c,"");
    sw_text(c,"none");sw_text(c,"none");sw_text(c,"");sw_text(c,"");
    sw_byte(c,0);sw_word(c,0);
    if !sw_ok(c) || !st_send(s,w+2048,sw_size(c)) {return 0;}
    store64(w+240,sw_size(c));
    store64(s+280,1);store64(s+288,1);store64(st_pending(s,0),c2s);store64(st_pending(s,1),s2c);
    return 1;
}
fn cipher_peer(s,w,c2s,s2c) {
    return cipher_offer(s,w,c2s,s2c) && kx_finish(s,w);
}
// Legacy peer omits the strict marker on its initial offer. Only the two
// GCM ciphers are then eligible, and sequence numbers survive each rekey.
fn cipher_legacy(fd,server,keys,w) {
    let s=st_new(fd,server,5000);if !s {return 0;}
    if server {
        cr_copy(st_seed(s),keys,32);
        cr_copy(st_pub(s),keys+64,32);
    }
    if !st_identify(s) || !cipher_peer(s,w,1,2) {return ssh_close(s);}
    store64(s+32,1);return s;
}
fn cipher_change(s,w,peer,legacy) {
    if !ssh_authenticated(s) || load64(s+48)!=1-legacy || ssh_epoch(s)!=1 {return 1;}
    let count=3;let first=3;let second=3;
    if legacy {count=2;first=1+st_server(s);second=2-st_server(s);}
    if load64(st_tx(s)+56)!=first || load64(st_rx(s)+56)!=second {return 15;}
    let i=0;
    while i<count*count {
        let c2s=i%count+1;let s2c=(i/count+i)%count+1;
        let sent=0;let received=0;
        if legacy {
            sent=load64(st_tx(s)+48)+3;received=load64(st_rx(s)+48)+3;
        }
        if peer {
            if !cipher_peer(s,w,c2s,s2c) {return 2;}
        }else if !ssh_rekey(s) {return 3;}
        let tx=c2s;let rx=s2c;
        if st_server(s) {tx=s2c;rx=c2s;}
        if ssh_epoch(s)!=i+2 || load64(st_tx(s)+56)!=tx || load64(st_rx(s)+56)!=rx
            || load64(st_tx(s)+48)!=sent || load64(st_rx(s)+48)!=received {return 4;}
        if !st_server(s) && !crypto_ed25519_verify(st_pub(s),st_sid(s),32,st_host_signature(s)) {return 5;}
        // Check the first authenticated payload and sequence under each
        // new key before the next change of ciphers.
        let c=st_writer(s,2);
        if !sw_word(c,2) || !sw_byte(c,i) || !sw_byte(c,st_server(s))
            || !st_send(s,st_out(s),sw_size(c)) || st_read(s)!=7
            || !crypto_equal(st_in(s),st_out(s),6) || load8(st_in(s)+6)!=1-st_server(s)
            || load64(st_tx(s)+48)!=sent+1 || load64(st_rx(s)+48)!=received+1 {return 6;}
        i=i+1;
    }
    // Neither role may upgrade a non-strict session to ChaCha. Expect a
    // terminal rejection before any further exchange messages are sent.
    if legacy {
        if peer {
            if !cipher_offer(s,w,3,2) || sn_read(ssh_fd(s),w,1,sn_now()+2000)!=0 {return 16;}
        }else if ssh_rekey(s) || ssh_authenticated(s) || ssh_fd(s)>=0 {return 17;}
    }
    return 0;
}
fn cipher_session(fd,server,peer,keys,legacy) {
    let w=cr_alloc(kx_work_size());
    if !w {sn_close(fd);return 9;}
    let s=0;
    if legacy && peer {s=cipher_legacy(fd,server,keys,w);}
    else if server {s=ssh_server_fd(fd,keys,5000);}
    else {s=ssh_client_fd(fd,"fixture",22,5000);}
    let result=0;
    if server {
        if !ssh_server_auth(s,"fixture",keys+96) {result=7;}
    }else if !ssh_verify_key(s,keys+64) || !ssh_auth_seed(s,"fixture",keys+32) {result=8;}
    if !result {result=cipher_change(s,w,peer,legacy);}
    cr_free(w,kx_work_size());ssh_close(s);return result;
}
fn cipher_pair(keys,peer,legacy) {
    let pair=keys+128;
    if syscall(53,1,0x80001,0,pair,0,0) {return 10;}
    let client=cr_load32le(pair);let server=cr_load32le(pair+4);
    let pid=syscall(57,0,0,0,0,0,0);
    if pid<0 {return 11;}
    if !pid {
        sn_close(client);
        let status=cipher_session(server,1,peer,keys,legacy);
        syscall(60,status,0,0,0,0,0);return 12;
    }
    sn_close(server);
    let result=cipher_session(client,0,!peer,keys,legacy);
    if syscall(61,pid,pair,0,0,0,0)!=pid || (cr_load32le(pair)&127) {return 13;}
    if result {return result;}
    return cr_load32le(pair)>>8;
}
fn main() {
    let keys=cr_alloc(144);
    if !keys || !crypto_random(keys,64) || !crypto_ed25519_public(keys,keys+64)
        || !crypto_ed25519_public(keys+32,keys+96) {return 14;}
    let result=cipher_pair(keys,0,0);
    if !result {result=cipher_pair(keys,1,0);}
    if !result {result=cipher_pair(keys,0,1);}
    if !result {result=cipher_pair(keys,1,1);}
    cr_free(keys,144);return result;
}
