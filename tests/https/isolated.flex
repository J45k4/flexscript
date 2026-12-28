// Test-only TLS peer in a private loopback namespace. The launcher supplies
// /client, /etc/hosts and the public fixture CA. No host files are changed.
import "ssh/net.flex";
import "crypto/tests/fixtures/tls13.flex";

fn isolated_flush(fd,s,deadline) {
    let n=crypto_tls13_output_size(s);
    return !n || (sn_write(fd,crypto_tls13_output(s),n,deadline) && crypto_tls13_drain(s,n));
}
fn isolated_reply(fd,s,deadline) {
    // Split a chunk delimiter between authenticated records.
    let a="HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n6\r\nnative\r";
    let b="\n4\r\n TLS\r\n0\r\n\r\n";
    return crypto_tls13_key_update(s,1) && isolated_flush(fd,s,deadline)
        && crypto_tls13_write(s,a,snd_len(a)) && isolated_flush(fd,s,deadline)
        && crypto_tls13_write(s,b,snd_len(b)) && isolated_flush(fd,s,deadline);
}
fn isolated_serve(fd,s,mode,p) {
    let expected="GET /check?x=1 HTTP/1.1\r\nHost: server.test:8443\r\nConnection: close\r\nAccept-Encoding: identity\r\n\r\n";
    let total=snd_len(expected);let have=0;let sent=0;
    let deadline=sn_deadline(sn_now(),10000);
    while !crypto_tls13_peer_closed(s) {
        let n=sn_read(fd,p,257,deadline);
        // A name mismatch must stop after the server flight, before the
        // client's Finished and before the server sees any application data.
        if n<=0 {return !n && mode==2 && sent && !crypto_tls13_ready(s) && !have;}
        let at=0;
        while at<n {
            let used=crypto_tls13_feed(s,p+at,n-at);
            if used<=0 {return 0;}
            at=at+used;
            if crypto_tls13_output_size(s) {
                if !isolated_flush(fd,s,deadline) {return 0;}
                sent=1;
            }
            let k=crypto_tls13_data_size(s);
            if k {
                if mode || k>total-have || !crypto_equal(crypto_tls13_data(s),expected+have,k)
                    || !crypto_tls13_consume(s,k) {return 0;}
                have=have+k;
                if have==total && !isolated_reply(fd,s,deadline) {return 0;}
            }
        }
    }
    return crypto_tls13_eof(s) && ((mode==0 && have==total) || (mode==1 && !have));
}
fn isolated_launch(mode,p) {
    store64(p,"/client");store64(p+16,0);store64(p+24,0);
    store64(p+8,"https://server.test:8443/check?x=1");
    if mode==1 {store64(p+8,"server.test");store64(p+16,"8443");}
    if mode==2 {store64(p+8,"https://mismatch.test:8443/check?x=1");}
    let pid=syscall(57,0,0,0,0,0,0);
    if !pid {
        // The listener has CLOEXEC. The child receives an empty environment.
        syscall(59,load64(p),p,p+24,0,0,0);
        syscall(60,127,0,0,0,0,0);
    }
    return pid;
}
fn main(argc,argv) {
    if argc!=2 {return 2;}
    let arg=load64(argv+8);
    let p=cr_alloc(2048);if !p {return 3;}
    if snd_len(arg)==2 && crypto_equal(arg,"ca",2) {
        let n=trace_root(p);
        return !n || syscall(1,1,p,n,0,0,0)!=n;
    }
    if snd_len(arg)!=1 || load8(arg)<48 || load8(arg)>50 {return 2;}
    let mode=load8(arg)-48;
    let listener=ssh_tcp_listen(8443,1);if listener<0 {return 4;}
    let pid=isolated_launch(mode,p);if pid<=0 {return 5;}
    let fd=ssh_tcp_accept(listener,10000);sn_close(listener);
    let s=trace_server(p,0x0807);
    let ok=fd>=0 && s && isolated_serve(fd,s,mode,p);
    if fd>=0 {sn_close(fd);}
    crypto_tls13_free(s);
    let got=syscall(61,pid,p,0,0,0,0);
    while got== -4 {got=syscall(61,pid,p,0,0,0,0);}
    if got!=pid || cr_load32le(p)!=((mode==2)<<8) {return 6;}
    cr_free(p,2048);
    return !ok;
}
