// Serve the same application over HTTP/1.1 and HTTP/2. The default
// address is loopback. Provision your own certificate chain and key.
import "https/server.flex";

fn example_reply(s) {
    let request=https_server_request(s);
    let method=http_request_method(request);
    let path=http_request_path(request);
    if m_eq(path,"/") {
        if m_eq(method,"GET") || m_eq(method,"HEAD") {
            let text="Hello from Flexscript!\n";
            return https_server_reply(s,200,"text/plain; charset=utf-8",text,m_len(text),0);
        }
        return https_server_reply(s,405,0,0,0,"Allow: GET, HEAD");
    }
    if m_eq(path,"/echo") {
        if !m_eq(method,"POST") {return https_server_reply(s,405,0,0,0,"Allow: POST");}
        return https_server_reply(s,200,"application/octet-stream",https_server_body(s),
            https_server_size(s),"Cache-Control: no-store\r\nX-Content-Type-Options: nosniff");
    }
    return https_server_reply(s,404,0,0,0,0);
}
fn example_listen(config,argc,argv) {
    let ip="127.0.0.1";let port=8443;let timeout=30000;
    let body=1048576;let budget=16777216;
    let version=0;let protocol=0;let i=3;
    while i<argc {
        let flag=load64(argv+8*i);i=i+1;
        if m_eq(flag,"--tls12") && !version {version=0x0303;}
        else if m_eq(flag,"--tls13") && !version {version=0x0304;}
        else if m_eq(flag,"--http1") && !protocol {protocol=1;}
        else if m_eq(flag,"--http2") && !protocol {protocol=2;}
        else if m_eq(flag,"--require-sni") {
            if !tls_server_require_sni(config,1) {return 0;}
        }else if m_eq(flag,"--resume") {
            if !tls_server_resumption(config,256,3600) {return 0;}
        }else {
            if i>=argc {return 0;}
            let value=load64(argv+8*i);i=i+1;
            if m_eq(flag,"--port") {port=m_number(value);}
            else if m_eq(flag,"--bind") {ip=value;}
            else if m_eq(flag,"--timeout-ms") {timeout=m_number(value);}
            else if m_eq(flag,"--max-body") {body=m_number(value);}
            else if m_eq(flag,"--budget") {budget=m_number(value);}
            else if m_eq(flag,"--client-ca") {
                if !tls_server_client_ca(config,value) {return 0;}
            }else if m_eq(flag,"--sni") && i+1<argc {
                if !tls_server_add_files(config,value,load64(argv+8*i),load64(argv+8*i+8)) {return 0;}
                i=i+2;
            }else {return 0;}
        }
    }
    if version && !tls_server_versions(config,version,version) {return 0;}
    if protocol && !tls_server_protocols(config,protocol) {return 0;}
    return https_server_bind(config,ip,port,body,budget,timeout);
}
fn example_usage(fd) {
    m_print(fd,"Usage: https-server CHAIN KEY [--bind IP] [--port N] [--tls12|--tls13] [--http1|--http2]\n");
    m_print(fd,"       [--sni NAME CHAIN KEY]... [--require-sni] [--client-ca FILE|--resume]\n");
    m_print(fd,"       [--timeout-ms N] [--max-body N] [--budget N]\n");
    m_print(fd,"Defaults to 127.0.0.1 port 8443. Port 0 selects a free port. Prints the bound port.\n");
    return 0;
}
fn main(argc,argv) {
    if argc==2 && m_eq(load64(argv+8),"--help") {return example_usage(1);}
    if argc<3 {example_usage(2);return 2;}
    let config=tls_server_config_load(load64(argv+8),load64(argv+16));
    if !config {m_print(2,"Could not load a matching certificate chain and private key.\n");return 1;}
    let server=example_listen(config,argc,argv);
    tls_server_config_free(config);
    if !server {m_print(2,"Check server options, credentials and bind address.\n");example_usage(2);return 1;}
    m_print(1,m_cat(m_int(https_server_port(server)),"\n"));
    m_reset(0);
    while https_server_poll(server,1000) {
        while https_server_next(server) {
            if !example_reply(server) && !https_server_reply(server,503,0,0,0,0) {
                https_server_abort(server);
            }
        }
    }
    https_server_stop(server);
    return 1;
}
