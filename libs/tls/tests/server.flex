// Two independent state machines sharing no mutable buffers or wire state.
// Exercise small partial drains, handshake barriers, authenticated data,
// key changes, truncation and the lifetime of a retained configuration.
import "../server.flex";
import "../client.flex";
import "../../../tests/https-server/fixtures.flex";

fn ts_pair_pump(client,server,limit) {
    let left=100000;
    while left {
        let c=tls_client_output_size(client);let s=tls_server_output_size(server);
        if !c && !s {return 1;}
        if c && s {return 0;}
        if c {
            if c>limit {c=limit;}
            let used=tls_server_feed(server,tls_client_output(client),c);
            if used<=0 || used>c || !tls_client_drain(client,used) {return 0;}
        }else {
            if tls_server_drain(server,s+1) || tls_server_drain(server,-1) {return 0;}
            if s>limit {s=limit;}
            let used=tls_client_feed(client,tls_server_output(server),s);
            if used<=0 || used>s || !tls_server_drain(server,used) {return 0;}
        }
        left=left-1;
    }
    return 0;
}
fn ts_pair_exchange(c,s,suite,p) {
    if tls_server_client_fingerprint(s) || tls_server_name(s) || tls_server_alpn(s)
        || tls_server_suite(s) || tls_server_version(s) || tls_server_write(s,p,1)
        || tls_server_close(s) || tls_server_consume(s,1) || tls_server_key_update(s,1) {return 1;}
    if !ts_pair_pump(c,s,13) || !tls_server_ready(s) || !tls_client_ready(c) {return 2;}
    let v=nt_suite_version(suite);
    if tls_server_version(s)!=v || tls_server_suite(s)!=suite || tls_client_suite(c)!=suite
        || tls_server_alpn(s)!=2 || tls_client_alpn(c)!=2 || tls_server_client_fingerprint(s)
        || tls_server_resumed(s) || tls_server_name_size(s)!=11
        || !crypto_equal(tls_server_name(s),"server.test",12) {return 3;}
    if v==772 {
        if !tls_server_key_update(s,1) || !ts_pair_pump(c,s,17)
            || !tls_client_key_update(c,1) || !ts_pair_pump(c,s,5) {return 4;}
    }else if tls_server_key_update(s,1) {return 5;}
    let i=0;
    while i<16384 {store8(p+i,i);i=i+1;}
    if !tls_client_write(c,p,16384) || !ts_pair_pump(c,s,257) {return 6;}
    if tls_server_data_size(s)!=16384 || !crypto_equal(tls_server_data(s),p,16384)
        || tls_server_consume(s,16385) || tls_server_feed(s,p,1)!=0 || !tls_server_consume(s,7)
        || tls_server_data_size(s)!=16377 || !crypto_equal(tls_server_data(s),p+7,16377)
        || !tls_server_consume(s,16377) || tls_server_data(s) {return 7;}
    if tls_server_write(s,p,16385) || tls_server_write(s,p,0)
        || !tls_server_write(s,p,16384) || tls_server_write(s,p,1)
        || tls_server_feed(s,p,1)!=0 || !ts_pair_pump(c,s,197)
        || tls_client_data_size(c)!=16384 || !crypto_equal(tls_client_data(c),p,16384)
        || !tls_client_consume(c,16384) {return 8;}
    if !tls_server_close(s) || !ts_pair_pump(c,s,3) || !tls_client_peer_closed(c)
        || !tls_client_close(c) || !ts_pair_pump(c,s,7) || !tls_server_peer_closed(s)
        || !tls_server_eof(s) || !tls_client_eof(c) || tls_server_write(s,p,1) {return 9;}
    return 0;
}
fn ts_pair_run(id,t,suite,group,p) {
    let cfg=tls_server_config(id);
    if !cfg || !tls_server_resumption(cfg,8,90) || !tls_server_add_name(cfg,"server.test",id)
        || !tls_server_require_sni(cfg,1) {return 11;}
    let s=tls_server_new(cfg,1800000000);tls_server_config_free(cfg);
    let c=tls_client_config("server.test",11,t,1800000000,3,771,772,suite,group);
    if !s || !c {return 12;}
    let rc=ts_pair_exchange(c,s,suite,p);
    tls_client_free(c);tls_server_free(s);
    return rc;
}
fn ts_pair_reject(id,t,version,mutual,p) {
    let cfg=tls_server_config(id);
    if !cfg || (mutual && !tls_server_client_auth(cfg,t)) {return 21;}
    let s=tls_server_new(cfg,1800000000);
    let c=tls_client_config("server.test",11,t,1800000000,1,version,version,0,29);
    if !s || !c {return 22;}
    let ok=ts_pair_pump(c,s,211);
    if mutual {
        if ok || !tls_server_failed(s) || tls_server_client_fingerprint(s) || tls_server_ready(s) {return 23;}
    }else {
        if !ok || !tls_server_ready(s) || tls_server_eof(s) || !tls_server_failed(s) {return 24;}
    }
    if tls_server_output_size(s) || tls_server_data_size(s) || tls_server_name(s)
        || tls_server_feed(s,p,1)!= -1 {return 25;}
    tls_server_free(s);tls_client_free(c);tls_server_config_free(cfg);
    return 0;
}
fn main() {
    let p=cr_alloc(16384);if !p {return 30;}
    let id=tsh_identity(p);
    let t=tls_trust_der(p,trace_root(p));
    if !id || !t {return 31;}
    let rc=ts_pair_run(id,t,0x1303,29,p);
    if !rc {rc=ts_pair_run(id,t,0x1301,23,p);}
    if !rc {rc=ts_pair_run(id,t,0x1302,29,p);}
    if !rc {rc=ts_pair_run(id,t,0xcca9,29,p);}
    if !rc {rc=ts_pair_run(id,t,0xc02b,29,p);}
    if !rc {rc=ts_pair_run(id,t,0xc02c,29,p);}
    if !rc {rc=ts_pair_reject(id,t,771,0,p);}
    if !rc {rc=ts_pair_reject(id,t,772,0,p);}
    if !rc {rc=ts_pair_reject(id,t,771,1,p);}
    if !rc {rc=ts_pair_reject(id,t,772,1,p);}
    tls_identity_free(id);tls_trust_free(t);cr_free(p,16384);
    return rc;
}
