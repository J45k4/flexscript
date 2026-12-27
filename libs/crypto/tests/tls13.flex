import "fixtures/tls13.flex";

// Exercise partial input and output consumption without sockets.
fn t13_transfer(sender,receiver,chunk) {
    while crypto_tls13_output_size(sender) {
        let n=crypto_tls13_output_size(sender);
        if n>chunk {n=chunk;}
        let accepted=crypto_tls13_feed(receiver,crypto_tls13_output(sender),n);
        if accepted<1 || accepted>n || !crypto_tls13_drain(sender,accepted) {return 0;}
    }
    return 1;
}
fn t13_exchange(c,s,suite,chunk,data) {
    if !s || !c || crypto_tls13_ready(c) || crypto_tls13_ready(s) {return 1;}
    if crypto_tls13_write(c,"x",1) || crypto_tls13_write(s,"x",1) {return 2;}
    if !t13_transfer(c,s,chunk) || crypto_tls13_ready(s) {return 3;}
    if !t13_transfer(s,c,chunk) || !crypto_tls13_ready(c) {return 4;}
    if !t13_transfer(c,s,chunk) || !crypto_tls13_ready(s) {return 5;}
    if crypto_tls13_suite(s)!=suite || crypto_tls13_suite(c)!=suite {return 6;}
    if !crypto_tls13_key_update(c,1) || !t13_transfer(c,s,chunk) || !crypto_tls13_output_size(s) {return 7;}
    if !t13_transfer(s,c,chunk) {return 8;}
    let i=0;
    while i<16384 {store8(data+i,i);i=i+1;}
    if crypto_tls13_write(s,data,16385) || !crypto_tls13_write(s,data,16384) {return 9;}
    if crypto_tls13_write(s,data,1) || !t13_transfer(s,c,chunk) {return 10;}
    if crypto_tls13_data_size(c)!=16384 || !crypto_equal(crypto_tls13_data(c),data,16384) {return 11;}
    if crypto_tls13_consume(c,16385) || !crypto_tls13_consume(c,17) {return 12;}
    if !crypto_tls13_write(c,crypto_tls13_data(c),16367) || !crypto_tls13_consume(c,16367) {return 13;}
    if !t13_transfer(c,s,chunk) || !crypto_equal(crypto_tls13_data(s),data+17,16367) {return 14;}
    if !crypto_tls13_consume(s,16367) || !crypto_tls13_close(c) || !t13_transfer(c,s,chunk) {return 15;}
    if !crypto_tls13_peer_closed(s) || !crypto_tls13_eof(s) || !crypto_tls13_close(s) {return 16;}
    if !t13_transfer(s,c,chunk) || !crypto_tls13_eof(c) || crypto_tls13_write(c,data,1) {return 17;}
    return 0;
}
fn t13_reject(c,s,mode) {
    if !c || !s || !t13_transfer(c,s,4000) {return 0;}
    if mode==1 {
        let p=crypto_tls13_output(s)+crypto_tls13_output_size(s)-1;
        store8(p,load8(p)^1);
    }
    if mode<3 {
        return !t13_transfer(s,c,4000) && crypto_tls13_failed(c) && !crypto_tls13_data_size(c)
            && !crypto_tls13_output_size(c) && !crypto_tls13_ready(c);
    }
    if !t13_transfer(s,c,7) || !t13_transfer(c,s,7) {return 0;}
    if mode==3 {return !crypto_tls13_eof(c) && crypto_tls13_failed(c);}
    if !crypto_tls13_write(s,"authenticated",13) {return 0;}
    let p=crypto_tls13_output(s)+crypto_tls13_output_size(s)-1;
    store8(p,load8(p)^1);
    return !t13_transfer(s,c,3) && crypto_tls13_failed(c) && !crypto_tls13_data_size(c);
}
fn main() {
    let buf=cr_alloc(16384);
    if !buf {return 1;}
    let i=0;
    while i<4 {
        let suite=0x1301;
        if i&1 {suite=0x1303;}
        let scheme=0x0403;
        if i>=2 {scheme=0x0807;}
        let c=trace_client(buf,suite);
        let s=trace_server(buf,scheme);
        let chunk=1;
        if i {chunk=i*199;}
        let r=t13_exchange(c,s,suite,chunk,buf);
        crypto_tls13_free(c);crypto_tls13_free(s);
        if r {return i*20+r;}
        i=i+1;
    }
    i=1;
    while i<=4 {
        let c=0;
        if i==2 {
            let n=trace_root(buf);
            c=crypto_tls13_client("wrong.test",10,buf,n,1800000000);
        }else {c=trace_client(buf,0);}
        let s=trace_server(buf,0x0807);
        let ok=t13_reject(c,s,i);
        crypto_tls13_free(c);crypto_tls13_free(s);
        if !ok {return 80+i;}
        i=i+1;
    }
    let n=trace_root(buf);
    if crypto_tls13_client("bad..test",9,buf,n,1800000000) {return 90;}
    if crypto_tls13_client_suite("server.test",11,buf,n,1800000000,0x1302) {return 91;}
    if crypto_tls13_server(0,0,0,0) || crypto_tls13_feed(0,0,0)!= -1 {return 92;}
    return cr_free(buf,16384);
}
