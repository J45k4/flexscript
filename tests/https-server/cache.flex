// Private test pipes only. An independent peer can supply disposable key
// schedule inputs and a full ClientHello to the real parser/cache, or
// drive the entire TLS server with an OpenSSL memory BIO.
import "tls/server.flex";
import "fixtures.flex";

fn tcache_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn tcache_reply(p,result,n) {
    cr_store32be(p,result);
    cr_store32be(p+4,n);
    return tcache_io(1,p,n+8);
}
fn tcache_offer(c,op,now,msg,n,p) {
    let extra=0;
    if op==1 {extra=96;} // two 48-byte slots for master and transcript hash
    let h=nts_hello_new(c,now);
    if !h {return 0;}
    let result=-2;
    let size=0;
    if n>=extra && nts_parse(h,msg+extra,n-extra) && nts_version(h)==0x0304 {
        if op==1 {
            result=nts_ticket13(h,msg,msg+48,p+8,256);
            if result>0 {size=result;}
        }else {
            cr_fill(p+8,0xda,48);
            result=nts_resume13(h,p+8);
            if result>0 {size=ntsc_width(nts_version(h),nts_suite(h));}
            let i=size;
            while i<48 {
                if load8(p+8+i)!=0xda {result=-3;}
                i=i+1;
            }
        }
    }
    nts_hello_free(h);
    return tcache_reply(p,result,size);
}

// The small fixture chain fits in a single flight. Drain all server
// output, echo application data, and complete clean shutdown in memory.
fn tcache_wire(s,msg,n,p) {
    let out=0;
    while n>0 {
        let used=tls_server_feed(s,msg,n);
        if used<=0 {return tcache_reply(p,-1,0);}
        msg=msg+used;n=n-used;
        let size=tls_server_data_size(s);
        if size && (!tls_server_write(s,tls_server_data(s),size) || !tls_server_consume(s,size)) {return 0;}
        if tls_server_peer_closed(s) && (!tls_server_eof(s) || !tls_server_close(s)) {return 0;}
        size=tls_server_output_size(s);
        if size {
            if size>65536-out {return 0;}
            cr_copy(p+8+out,tls_server_output(s),size);
            if !tls_server_drain(s,size) {return 0;}
            out=out+size;
        }
    }
    return tcache_reply(p,tls_server_ready(s)+tls_server_resumed(s),out);
}
fn tcache_run(c,off,msg,p) {
    if !tcache_reply(p,0,trace_root(p+8)) {return 1;}
    let s=0;
    let ok=1;
    while ok {
        if !tcache_io(0,msg,9) {return 2;}
        let op=load8(msg);
        let now=cr_load32be(msg+1);
        let n=cr_load32be(msg+5);
        if !op {tls_server_free(s);return 0;}
        if n>65632 || !tcache_io(0,msg,n) {return 3;}
        if op==1 || op==2 {ok=tcache_offer(c,op,now,msg,n,p);}
        else if op==3 {ok=tcache_offer(off,op,now,msg,n,p);}
        else if op==4 || op==5 {
            if op==4 {
                tls_server_free(s);
                s=tls_server_new(c,now);
            }
            ok=s && tcache_wire(s,msg,n,p);
        }else {ok=0;}
    }
    tls_server_free(s);
    return 4;
}
fn main() {
    let buf=cr_alloc(131200);
    if !buf {return 5;}
    let id=tsh_identity(buf);
    let c=tls_server_config(id);
    let off=tls_server_config(id);
    if !id || !off || !c || !tls_server_resumption(c,4,120) {return 6;}
    let result=tcache_run(c,off,buf,buf+65632);
    tls_server_config_free(off);
    tls_server_config_free(c);
    tls_identity_free(id);
    cr_free(buf,131200);
    return result;
}
