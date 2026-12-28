// Test-only server and launcher for an empty Bubblewrap root. The only
// executable it starts is the separately compiled native Flexscript client.
import "https/server.flex";
import "fixtures.flex";

fn pair_launch(p,version,protocol,post,wrong) {
    store64(p,"/client");store64(p+8,version);store64(p+16,protocol);
    if post {
        store64(p+24,"--post");store64(p+32,"https://server.test:8443/echo");
    }else if wrong {
        store64(p+24,"https://mismatch.test:8443/");store64(p+32,0);
    }else {
        store64(p+24,"https://server.test:8443/?ok=true");store64(p+32,0);
    }
    store64(p+40,0);
    let pid=syscall(57,0,0,0,0,0,0);
    if !pid {
        syscall(59,load64(p),p,p+40,0,0,0);
        syscall(60,127,0,0,0,0,0);
    }
    return pid;
}
fn pair_reply(s,v,h,post) {
    let r=https_server_request(s);
    if !r || https_server_version(s)!=v || https_server_protocol(s)!=h || !https_server_suite(s)
        || !m_eq(https_server_name(s),"server.test") || https_server_client_fingerprint(s)
        || https_server_resumed(s) || https_server_stream_id(s)!=h-1
        || !m_eq(http_request_header(r,"Host"),"server.test:8443")
        || https_server_next(s) || https_server_poll(s,0) {return 0;}
    if post {
        if !m_eq(http_request_method(r),"POST") || !m_eq(http_request_path(r),"/echo")
            || !https_server_size(s) || http_request_length(r)!=https_server_size(s)
            || https_server_reserved(s)<https_server_size(s) {return 0;}
        return https_server_reply(s,200,"application/octet-stream",https_server_body(s),https_server_size(s),0);
    }
    if !m_eq(http_request_method(r),"GET") || !m_eq(http_request_path(r),"/")
        || !m_eq(http_request_query(r),"ok=true") || https_server_size(s) {return 0;}
    return https_server_reply(s,200,"text/plain","native HTTPS",12,0);
}
fn pair_run(s,pid,p,v,h,post,wrong) {
    let end=sn_deadline(sn_now(),15000);
    let count=0;let done=0;
    while sn_left(sn_now(),end) {
        if !https_server_poll(s,20) {return 10;}
        while https_server_next(s) {
            if count || wrong || !pair_reply(s,v,h,post) {return 11;}
            count=count+1;
        }
        if !done {
            let got=syscall(61,pid,p,1,0,0,0);
            if got==pid {
                if cr_load32le(p)!=(wrong<<8) {return 12;}
                done=1;
            }else if got<0 && got!= -4 {return 13;}
        }
        if done && !https_server_active(s) {
            if count!=!wrong || https_server_reserved(s) || https_server_request(s) {return 14;}
            return 0;
        }
    }
    return 15;
}
fn main(argc,argv) {
    let p=cr_alloc(2048);if !p {return 1;}
    if argc==2 && m_eq(load64(argv+8),"ca") {
        let n=trace_root(p);
        return !n || syscall(1,1,p,n,0,0,0)!=n;
    }
    if argc!=4 {return 2;}
    let version=load64(argv+8);let protocol=load64(argv+16);let method=load64(argv+24);
    let v=771+m_eq(version,"--tls13");let h=1+m_eq(protocol,"--http2");
    let post=m_eq(method,"post");let wrong=m_eq(method,"mismatch");
    let id=tsh_identity(p);
    let config=tls_server_config(id);
    if !id || !config {return 3;}
    let s=https_server_listen(config,8443,1048576,1048576,10000);
    tls_server_config_free(config);
    if !s || https_server_port(s)!=8443 {return 4;}
    let pid=pair_launch(p,version,protocol,post,wrong);
    if pid<=0 {return 5;}
    let rc=pair_run(s,pid,p,v,h,post,wrong);
    https_server_stop(s);tls_identity_free(id);cr_free(p,2048);
    return rc;
}
