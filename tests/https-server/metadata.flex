// Loopback-only test application. Return the selected peer's leaf digest
// to an authenticated test client, or report a fresh/resumed handshake.
import "https/server.flex";

fn metadata_run(s,mutual) {
    let done=0;
    while https_server_poll(s,100) {
        while https_server_next(s) {
            let req=https_server_request(s);
            let path=http_request_path(req);
            let digest=https_server_client_fingerprint(s);
            let resumed=https_server_resumed(s);
            if !https_server_active(s) || !https_server_suite(s) || !https_server_version(s)
                || !m_eq(https_server_name(s),"localhost") || (digest!=0)!=mutual
                || (mutual && resumed) || (https_server_stream_id(s)>0)!=(https_server_protocol(s)==2) {
                return 3;
            }
            if m_eq(path,"/abort") {
                if !https_server_abort(s) || https_server_abort(s) {return 4;}
            }else {
                done=m_eq(path,"/finish");
                if mutual {
                    if !https_server_reply(s,200,"application/octet-stream",digest,32,0) {return 5;}
                }else {
                    let state="fresh";
                    if resumed {state="resumed";}
                    if !https_server_reply(s,200,"text/plain",state,m_len(state),0) {return 6;}
                }
            }
            if https_server_request(s) || https_server_client_fingerprint(s) || https_server_name(s)
                || https_server_version(s) || https_server_suite(s) || https_server_resumed(s) {return 7;}
        }
        if done && !https_server_active(s) {return https_server_reserved(s)!=0;}
    }
    return 8;
}

fn main(argc,argv) {
    if argc!=4 {return 1;}
    let config=tls_server_config_load(load64(argv+8),load64(argv+16));
    if !config {return 1;}
    let ca=load64(argv+24);let mutual=!m_eq(ca,"--resume");
    let ok=0;
    if mutual {ok=tls_server_client_ca(config,ca);}
    else {ok=tls_server_resumption(config,8,120);}
    let s=0;
    if ok {s=https_server_listen(config,0,4096,4096,10000);}
    tls_server_config_free(config);
    if !s {return 2;}
    m_print(1,m_cat(m_int(https_server_port(s)),"\n"));
    m_reset(0);
    let rc=metadata_run(s,mutual);
    if !https_server_stop(s) {return 9;}
    return rc;
}
