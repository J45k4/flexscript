// Test peer over stdin/stdout. The test driver supplies two private pipes.
import "../fixtures/tls13.flex";

fn peer_flush(s) {
    while crypto_tls13_output_size(s) {
        let n=syscall(1,1,crypto_tls13_output(s),crypto_tls13_output_size(s),0,0,0);
        if n>0 {crypto_tls13_drain(s,n);}
        else if n!=-4 {return 0;}
    }
    return 1;
}
fn peer_run(s,p) {
    let sent=0;
    let bytes=0;
    while !crypto_tls13_peer_closed(s) {
        if !peer_flush(s) {return 20;}
        let n=syscall(0,0,p,503,0,0,0);
        if n<1 && n!=-4 {return 21;}
        let at=0;
        while at<n {
            let k=crypto_tls13_feed(s,p+at,n-at);
            if k<1 {return 22;}
            at=at+k;
            if !peer_flush(s) {return 23;}
            if !sent && crypto_tls13_ready(s) {
                if !crypto_tls13_key_update(s,1) || !peer_flush(s) {return 24;}
                if !crypto_tls13_write(s,"from flexscript",15) || !peer_flush(s) {return 25;}
                sent=1;
            }
            if crypto_tls13_data_size(s) {
                let size=crypto_tls13_data_size(s);
                let data=crypto_tls13_data(s);
                let i=0;
                while i<size {if load8(data+i)!=((bytes+i)&255) {return 26;}i=i+1;}
                if !crypto_tls13_write(s,data,size) || !peer_flush(s) || !crypto_tls13_consume(s,size) {return 27;}
                bytes=bytes+size;
            }
        }
    }
    if !sent || bytes!=16640 || !crypto_tls13_eof(s) || !crypto_tls13_close(s) || !peer_flush(s) {return 28;}
    return 0;
}
fn main(argc,argv) {
    if argc!=2 {return 1;}
    let mode=load64(argv+8);
    let scheme=0x0403;
    if load8(mode+1)==49 {scheme=0x0807;}
    let suite=0x1301;
    if load8(mode+2)==49 {suite=0x1303;}
    let p=cr_alloc(2048);
    if !p {return 2;}
    let s=0;
    if load8(mode)==49 {s=trace_server(p,scheme);}
    else {s=trace_client(p,suite);}
    if !s {return 3;}
    let result=peer_run(s,p);
    crypto_tls13_free(s);
    cr_free(p,2048);
    return result;
}
