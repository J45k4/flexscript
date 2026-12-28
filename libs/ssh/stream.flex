// One synchronous SSH transport per session. A session owns its nonblocking
// descriptor. The caller serializes access and eventually calls ssh_close.
import "packet.flex";
import "compress.flex";
import "net.flex";

// Byte offsets in the session header:
//   0 fd, 8 server, 16 timeout ms, 24 failure message, 32 phase,
//  40 epoch, 48 strict initial KEX, 56 enclosing deadline or zero,
//  64 rekey byte limit, 72 last KEX ms, 80/88 deferred queue read/end,
//  96 destination port, 104 peer version length, 112 selected channel,
// 120 next channel id, 128 last exit status, 136 no-more-sessions,
// 144 deferred queue, 152 reserved.
// Phase 0 handshake, 1 signed host key, 2 trusted peer, 3 authenticated.
// 160 session id, 192 Ed25519 public key, 224 server seed,
// 256 initial host algorithm, 264/272 host and signature blob sizes,
// 280 pending host algorithm, 288 pending KEX, 296 active KEX,
// 304 requested compression, 312/320 pending compression by direction,
// 384 peer version, 640 unbracketed host, 896/928 send and receive cursors.
// 960 optional read-ahead buffer, 968/976 read/end, 984 clock and pollfd.
// 593920/594048 tx/rx, 594176/594184 pending client/server cipher IDs,
// 594192 initial Ed25519 signature, 594256/264 tx/rx compression streams,
// 594272 shared compression scratch, 594944..595199 owned channel pointers.
// 595200 remote listener ports, 595264 listener operation, 595968 timers,
// 596992 authenticated username. See channel-global.flex and auth.flex.
// 598016/598144 client KEX and host algorithm lists, 599040 initial
// server key (possibly a certificate), 631808 initial signature blob.
// Control-message construction is separate from the KEX workspace so a
// rekey can run between constructing a message and sending it.
fn st_size() {return 633856;}
fn st_host_id(s) {return load64(s+256);}
fn st_host_len(s) {return load64(s+264);}
fn st_signature_len(s) {return load64(s+272);}
fn st_kex_list(s) {return s+598016;}
fn st_host_list(s) {return s+598144;}
fn st_host_blob(s) {return s+599040;}
fn st_signature_blob(s) {return s+631808;}
fn st_host_max() {return 32768;}
fn st_signature_max() {return 2048;}
// Allocation and teardown share the same bounds even for transports
// closed while a channel is deselected, opening or draining.
fn sc_table(s) {return s+594944;}
fn sc_limit() {return 32;}
fn sc_size() {return 561152;}
fn st_tx(s) {return s+593920;}
fn st_rx(s) {return s+594048;}
fn st_pending(s,direction) {return s+594176+direction*8;}
fn st_host_signature(s) {return s+594192;}
fn st_sid(s) {return s+160;}
fn st_pub(s) {return s+192;}
fn st_seed(s) {return s+224;}
fn st_raw(s) {return s+1024;}
fn st_in(s) {return st_raw(s)+5;}
fn st_wire(s) {return s+264192;}
fn st_out(s) {return s+528384;}
fn st_writer(s,type) {
    let c=sw_begin(s+896,st_out(s),65536);
    sw_byte(c,type);return c;
}
fn st_reader(s,n) {return sw_begin(s+928,st_in(s)+1,n-1);}
fn st_live(s) {return s>0 && !load64(s+24);}
fn st_server(s) {return load64(s+8);}
fn ssh_error(s) {
    if s<=0 {return "No SSH session";}
    if load64(s+24) {return load64(s+24);}
    return "";
}
fn ssh_fd(s) {if !st_live(s) {return -1;}return load64(s);}
fn ssh_epoch(s) {if !st_live(s) {return 0;}return load64(s+40);}
fn ssh_cipher_tx(s) {
    if !ssh_epoch(s) {return 0;}
    return sp_cipher_name(load64(st_tx(s)+56));
}
fn ssh_cipher_rx(s) {
    if !ssh_epoch(s) {return 0;}
    return sp_cipher_name(load64(st_rx(s)+56));
}
// OpenSSH delayed compression starts after USERAUTH_SUCCESS, never
// while reading unauthenticated application credentials. Each NEWKEYS
// replaces only its own stream. The other direction may still be in use.
fn st_zip_slot(s,sending) {return s+594264-8*sending;}
fn st_zip_enabled(phase,context) {return phase==3 && context>0;}
fn st_zip_install(s,sending,enabled) {
    let slot=st_zip_slot(s,sending);
    sz_free(load64(slot));store64(slot,0);
    if !enabled {return 1;}
    if !load64(s+594272) {store64(s+594272,cr_alloc(262144));}
    if !load64(s+594272) {return 0;}
    store64(slot,sz_new());
    return load64(slot)>0;
}
fn st_zip_close(s) {
    st_zip_install(s,1,0);st_zip_install(s,0,0);
    store64(s+594272,cr_free(load64(s+594272),262144));
    return 0;
}
fn ssh_compression(s,sending) {
    if !st_live(s) || (sending!=0 && sending!=1) {return 0;}
    return st_zip_enabled(load64(s+32),load64(st_zip_slot(s,sending)));
}
fn st_fail(s,why) {
    if st_live(s) {
        store64(s+24,why);store64(s+32,-1);
        st_zip_close(s);
        crypto_wipe(s+160,224);
        crypto_wipe(st_tx(s),336);
        syscall(48,load64(s),2,0,0,0,0);
    }
    return 0;
}
fn st_deadline(s) {
    if load64(s+56) {return load64(s+56);}
    let now=sn_now();
    if now<0 {return -1;}
    return sn_deadline(now,load64(s+16));
}
fn st_new(fd,server,timeout) {
    if !sn_fd(fd) {return 0;}
    let flags=syscall(72,fd,3,0,0,0,0);
    if timeout<=0 || timeout>2147483647 || flags<0
        || syscall(72,fd,4,flags|2048,0,0,0)<0 || syscall(72,fd,2,1,0,0,0)<0 {
        syscall(3,fd,0,0,0,0,0);return 0;
    }
    let s=cr_alloc(st_size());
    if !s {syscall(3,fd,0,0,0,0,0);return 0;}
    store64(s,fd);store64(s+8,server);store64(s+16,timeout);
    store64(s+64,1073741824);store64(s+128,-1);
    return s;
}

// A peer may also be sending an entire channel window. When send would
// block, make space in the socket for its next bytes even if neither
// endpoint has yet returned to its application. Keep ciphertext separate
// from st_in and the rekey queue. Only st_read authenticates and consumes
// these bytes, in order, under the correct receive key.
fn st_ahead_size() {return 262164;}
fn st_buffered(s) {return load64(s+968)<load64(s+976);}
fn st_prefetch(s) {
    let end=load64(s+976);
    if !load64(s+960) {
        store64(s+960,cr_alloc(st_ahead_size()));
        if !load64(s+960) {return 0;}
    }
    let left=st_ahead_size()-end;
    let got=syscall(45,load64(s),load64(s+960)+end,left,64,0,0);
    if got== -4 || got== -11 {return 1;}
    if got<=0 || got>left {return 0;}
    store64(s+976,end+got);
    return 1;
}
fn st_flush(s,p,n,deadline) {
    let fd=load64(s);let poll=s+984;
    while n>0 {
        if !sn_left(sn_clock(poll),deadline) {return 0;}
        let sent=syscall(44,fd,p,n,0x4040,0,0);
        if sent>0 && sent<=n {p=p+sent;n=n-sent;}
        else if sent== -11 {
            let events=4;
            if load64(s+976)<st_ahead_size() {events=5;}
            if !sn_poll(fd,events,deadline,poll) {return 0;}
            let ready=(load64(poll)>>48)&65535;
            if !(ready&4) && (ready&1) && !st_prefetch(s) {return 0;}
        }else if sent!= -4 {return 0;}
    }
    return 1;
}
fn st_send(s,p,n) {
    if !st_live(s) {return 0;}
    if ssh_compression(s,1) {
        let out=load64(s+594272);
        n=sz_encode(load64(st_zip_slot(s,1)),p,n,out,262124);
        if n<1 {return st_fail(s,"SSH compression failed");}
        p=out;
    }
    let total=sp_pack(st_tx(s),st_wire(s),p,n);
    if !total {return st_fail(s,"SSH packet encoding failed");}
    if !st_flush(s,st_wire(s),total,st_deadline(s)) {
        return st_fail(s,"SSH socket write failed");
    }
    return 1;
}
fn st_exact(s,p,n,deadline) {
    if st_buffered(s) {
        let at=load64(s+968);let end=load64(s+976);
        let count=end-at;if count>n {count=n;}
        cr_copy(p,load64(s+960)+at,count);
        if at+count==end {store64(s+968,0);store64(s+976,0);}
        else {store64(s+968,at+count);}
        p=p+count;n=n-count;
    }
    while n>0 {
        let got=sn_read(load64(s),p,n,deadline);
        if got<=0 || got>n {return st_fail(s,"SSH stream ended or timed out");}
        p=p+got;n=n-got;
    }
    return 1;
}
fn st_read(s) {
    if !st_live(s) {return 0;}
    if !sp_available(st_rx(s)) {return st_fail(s,"SSH receive key exhausted");}
    let deadline=st_deadline(s);let raw=st_raw(s);
    if !st_exact(s,raw,4,deadline) {return 0;}
    let total=sp_peek(st_rx(s),raw);
    if !total {return st_fail(s,"Invalid SSH packet length");}
    if !st_exact(s,raw+4,total-4,deadline) {return 0;}
    let n=sp_unpack(st_rx(s),raw,total);
    if !n {return st_fail(s,"Invalid SSH packet");}
    if ssh_compression(s,0) {
        let out=load64(s+594272);
        n=sz_decode(load64(st_zip_slot(s,0)),st_in(s),n,out,262139);
        if n<1 || n>262139 {return st_fail(s,"Invalid compressed SSH packet");}
        cr_copy(st_in(s),out,n);
    }
    if load8(st_in(s))==1 {return st_fail(s,"Peer sent SSH disconnect");}
    return n;
}
fn st_channels_free(s) {
    let i=0;
    while i<sc_limit() {
        let q=load64(sc_table(s)+i*8);
        if q {cr_free(q,sc_size());}
        i=i+1;
    }
    return 0;
}
fn ssh_close(s) {
    if s<=0 {return 0;}
    if st_live(s) && load64(s+40) {
        let c=st_writer(s,1);
        sw_word(c,11);sw_text(c,"Application closed");sw_text(c,"");
        st_send(s,st_out(s),sw_size(c));
    }
    syscall(3,load64(s),0,0,0,0,0);
    st_channels_free(s);st_zip_close(s);
    cr_free(load64(s+144),2097152);
    cr_free(load64(s+960),st_ahead_size());
    return cr_free(s,st_size());
}

// A locally initiated rekey can cross ordinary channel traffic in flight.
// Preserve those packets in arrival order, with authenticated framing, and
// deliver them before any post-NEWKEYS channel data. Bounded to two MiB.
fn st_deferred(s) {return load64(s+80)<load64(s+88);}
fn ssh_channel_queued(s) {return st_live(s) && (st_deferred(s) || st_buffered(s));}
fn st_queue_end(end,n) {
    if n<1 || n>262139 || !sw_fits(end,n+4,2097152) {return -1;}
    return end+4+n;
}
fn st_defer(s,n) {
    let end=load64(s+88);
    let next=st_queue_end(end,n);
    if next<0 {return st_fail(s,"SSH rekey queue full");}
    if !load64(s+144) {
        store64(s+144,cr_alloc(2097152));
        if !load64(s+144) {return st_fail(s,"SSH rekey queue allocation failed");}
    }
    let p=load64(s+144)+end;
    cr_store32be(p,n);cr_copy(p+4,st_in(s),n);
    store64(s+88,next);
    return 1;
}
fn st_pop(s) {
    if !st_deferred(s) {return 0;}
    let at=load64(s+80);let p=load64(s+144)+at;
    let n=cr_load32be(p);cr_copy(st_in(s),p+4,n);
    at=at+n+4;
    store64(s+80,at);
    if at==load64(s+88) {
        store64(s+80,0);store64(s+88,0);
        cr_free(load64(s+144),2097152);store64(s+144,0);
    }
    return n;
}

// RFC 4253 identification. The transcript excludes CRLF. Bound any server
// preamble, reject NULs, and never print pre-authentication peer strings.
fn st_version() {return "SSH-2.0-Flexscript_1.0";}
fn st_identify(s) {
    let deadline=st_deadline(s);let p=s+384;
    let local=st_version();let size=sw_len(local);
    if size<9 || size>253 {return 0;}
    cr_copy(p,local,size);store8(p+size,13);store8(p+size+1,10);
    if !sn_write(load64(s),p,size+2,deadline) {return 0;}
    let lines=0;
    while lines<32 {
        let n=0;
        while n<255 && (!n || load8(p+n-1)!=10) {
            if !st_exact(s,p+n,1,deadline) || !load8(p+n) {return 0;}
            n=n+1;
        }
        if n<1 || load8(p+n-1)!=10 {return 0;}
        n=n-1;
        if n && load8(p+n-1)==13 {n=n-1;}
        if n>=4 && crypto_equal(p,"SSH-",4) {
            if n<=8 || !crypto_equal(p,"SSH-2.0-",8) || load8(p+8)<=32 {return 0;}
            let i=8;
            while i<n {if load8(p+i)<32 || load8(p+i)>126 {return 0;}i=i+1;}
            store64(s+104,n);return 1;
        }
        if st_server(s) {return 0;}
        lines=lines+1;
    }
    return 0;
}
