// Blocking facade for the incremental client. Native Linux TCP, DNS, entropy,
// wall time and monotonic deadlines. An owned, nonblocking socket carries
// exactly one TLS connection. No process-global configuration or error state.
import "client.flex";
import "../ssh/net.flex";

// Client handle, failed flag, socket, deadline, pending wire offset and size,
// optionally owned trust store, local close flag, clock, 16 KiB wire input.
fn nt_stream_size() {return 80+16384;}
fn nt_stream_live(c) {return c>0 && !load64(c+8) && !tls_client_failed(load64(c));}
fn nt_stream_left(c) {return sn_left(sn_clock(c+64),load64(c+24));}
fn nt_stream_fail(c) {
    store64(c+8,1);
    tls_client_free(load64(c));store64(c,0);
    if sn_fd(load64(c+16)) {sn_close(load64(c+16));store64(c+16,-1);}
    return -1;
}
fn nt_flush(c) {
    let s=load64(c);
    let n=tls_client_output_size(s);
    if !n {return 1;}
    return sn_write(load64(c+16),tls_client_output(s),n,load64(c+24)) && tls_client_drain(s,n);
}
fn nt_pending_advance(offset,left,used) {
    if offset<0 || offset>=16384 || left<1 || left>16384-offset || used<1 || used>left {return -1;}
    return offset+used;
}
// Preserve pending ciphertext across Finished, application and KeyUpdate
// boundaries. A zero return denotes an authenticated peer close only.
fn nt_next(c,handshake) {
    let s=load64(c);
    while nt_stream_live(c) && nt_stream_left(c) {
        if !nt_flush(c) {return nt_stream_fail(c);}
        if handshake && tls_client_ready(s) {return 1;}
        if tls_client_data_size(s) {return 1;}
        if tls_client_peer_closed(s) {
            if !handshake && !load64(c+40) && tls_client_eof(s) {return 0;}
            return nt_stream_fail(c);
        }
        let left=load64(c+40);
        if !left {
            left=sn_read(load64(c+16),c+80,16384,load64(c+24));
            if left<=0 {
                if !left {tls_client_eof(s);}
                return nt_stream_fail(c);
            }
            store64(c+32,0);
        }
        let offset=load64(c+32);
        let used=tls_client_feed(s,c+80+offset,left);
        let next=nt_pending_advance(offset,left,used);
        if next<0 {return nt_stream_fail(c);}
        store64(c+32,next);store64(c+40,left-used);
    }
    return nt_stream_fail(c);
}
fn tls_stream_version(c) {if !nt_stream_live(c) {return 0;}return tls_client_version(load64(c));}
fn tls_stream_suite(c) {if !nt_stream_live(c) {return 0;}return tls_client_suite(load64(c));}
fn tls_stream_alpn(c) {if !nt_stream_live(c) {return 0;}return tls_client_alpn(load64(c));}
fn tls_stream_timeout(c,timeout_ms) {
    if !nt_stream_live(c) {return 0;}
    let deadline=sn_deadline(sn_clock(c+64),timeout_ms);
    if deadline<0 {return 0;}
    store64(c+24,deadline);
    return 1;
}
fn tls_stream_shutdown(c) {
    if !nt_stream_live(c) {return 0;}
    if load64(c+56) {return 1;}
    if !tls_client_close(load64(c)) || !nt_flush(c) {nt_stream_fail(c);return 0;}
    store64(c+56,1);
    return 1;
}
fn tls_stream_close(c) {
    if c<=0 {return 0;}
    if tls_stream_version(c) {tls_stream_shutdown(c);}
    tls_client_free(load64(c));
    if sn_fd(load64(c+16)) {sn_close(load64(c+16));}
    tls_trust_free(load64(c+48));
    return cr_free(c,nt_stream_size());
}
fn nt_stream_take(n,cap) {
    if cap<1 || n<1 || n>16384 {return -1;}
    if n>cap {return cap;}
    return n;
}
fn tls_stream_read(c,out,capacity) {
    if !nt_stream_live(c) || capacity<1 || !cr_span(out,capacity)
        || cr_overlap(c,nt_stream_size(),out,capacity) {return -1;}
    let result=nt_next(c,0);
    if result<=0 {return result;}
    let s=load64(c);
    let n=nt_stream_take(tls_client_data_size(s),capacity);
    if n<=0 {return nt_stream_fail(c);}
    cr_copy(out,tls_client_data(s),n);
    if !tls_client_consume(s,n) {return nt_stream_fail(c);}
    return n;
}
fn tls_stream_key_update(c,request_peer) {
    if !nt_stream_live(c) || load64(c+56) || !tls_client_key_update(load64(c),request_peer) {return 0;}
    if nt_flush(c) {return 1;}
    nt_stream_fail(c);return 0;
}
fn nt_fragment(left) {
    if left>16384 {return 16384;}
    return left;
}
// A zero result can follow a partial write. Never replay a failed request.
fn tls_stream_write(c,p,n) {
    if !nt_stream_live(c) || load64(c+56) || !cr_span(p,n)
        || cr_overlap(c,nt_stream_size(),p,n) || tls_client_peer_closed(load64(c)) {return 0;}
    let s=load64(c);
    while n>0 {
        if tls_client_key_update_needed(s) && !tls_stream_key_update(c,0) {return 0;}
        let k=nt_fragment(n);
        if !nt_stream_left(c) || !tls_client_write(s,p,k) || !nt_flush(c) {nt_stream_fail(c);return 0;}
        n=n-k;p=p+k;
    }
    return 1;
}

// A supplied fd is consumed on every exit. For a fresh connection, resolve
// and connect under the same deadline as all handshake and application I/O.
fn nt_stream_open(host,port,fd,trust,deadline,alpn,low,high,suite,group) {
    let c=cr_alloc(nt_stream_size());
    if !c {if sn_fd(fd) {sn_close(fd);}return 0;}
    store64(c+16,fd);store64(c+24,deadline);
    let hn=snd_len(host);
    if hn<1 || !trust || !nt_stream_left(c) || (fd<0 && (port<1 || port>65535))
        || syscall(228,0,c+64,0,0,0,0)!=0 {return tls_stream_close(c);}
    let s=tls_client_config(host,hn,trust,load64(c+64),alpn,low,high,suite,group);
    if !s {return tls_stream_close(c);}
    store64(c,s);
    if fd<0 {
        // sn_target needs 624 initially zero bytes. The as-yet unused
        // ciphertext buffer outlives the lookup and is overwritten on read.
        fd=sn_target(host,hn,port,deadline,"/etc/hosts","/etc/resolv.conf",53,c+80);
        store64(c+16,fd);
    }
    if !sn_fd(fd) || nt_next(c,1)!=1 {return tls_stream_close(c);}
    return c;
}
fn tls_stream_attach(fd,host,trust,timeout_ms,alpn) {
    if !sn_fd(fd) {return 0;}
    return nt_stream_open(host,0,fd,trust,sn_deadline(sn_now(),timeout_ms),alpn,0x0303,0x0304,0,29);
}
fn tls_open_config(host,port,trust,timeout_ms,alpn,low,high,suite,group) {
    return nt_stream_open(host,port,-1,trust,sn_deadline(sn_now(),timeout_ms),alpn,low,high,suite,group);
}
fn tls_open_with(host,port,trust,timeout_ms,alpn) {
    return tls_open_config(host,port,trust,timeout_ms,alpn,0x0303,0x0304,0,29);
}
// The convenience call owns its system store. The explicit variants above
// borrow the caller's store so it can be reused across connections.
fn tls_open(host,port,timeout_ms) {
    let deadline=sn_deadline(sn_now(),timeout_ms);
    if deadline<0 {return 0;}
    let t=tls_trust_system();
    if !t {return 0;}
    let c=nt_stream_open(host,port,-1,t,deadline,0,0x0303,0x0304,0,29);
    if !c {return tls_trust_free(t);}
    store64(c+48,t);
    return c;
}
