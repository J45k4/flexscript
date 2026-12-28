// Native HTTPS application API. See server.md for ownership and limits.
import "server-io.flex";

// Select one complete request. While it is selected the application owns
// a stable view, and must reply or abort before it polls again.
fn https_server_next(s) {
    if s<=0 || nhs_current(s) {return 0;}
    let start=load64(s+72);let i=0;
    while i<https_server_capacity() {
        let index=nhs_index(start,i);
        let c=load64(nhs_slot(s,index));
        if c && load64(c+152) {
            store64(s+64,c);store64(s+72,nhs_index(index,1));
            return 200;
        }
        i=i+1;
    }
    return 0;
}
fn https_server_request(s) {
    let c=nhs_current(s);
    if !c {return 0;}
    return load64(c+64);
}
fn https_server_body(s) {
    let c=nhs_current(s);
    if !c {return 0;}
    if nhs_h2(c) {return h2_server_body(load64(c+80));}
    if !load64(c+88) {return "";}
    return load64(c+88);
}
fn https_server_size(s) {
    let c=nhs_current(s);
    if !c {return 0;}
    if nhs_h2(c) {return h2_server_size(load64(c+80));}
    return load64(c+96);
}
fn https_server_protocol(s) {
    let c=nhs_current(s);
    if !c {return 0;}
    if nhs_h2(c) {return 2;}
    return 1;
}
fn https_server_stream_id(s) {
    let c=nhs_current(s);
    if !c {return 0;}
    return h2_server_id(load64(c+80));
}
fn nhs_selected_tls(s) {
    let c=nhs_current(s);
    if !c {return 0;}
    return nhs_tls(c);
}
fn https_server_version(s) {return tls_server_version(nhs_selected_tls(s));}
fn https_server_suite(s) {return tls_server_suite(nhs_selected_tls(s));}
fn https_server_name(s) {return tls_server_name(nhs_selected_tls(s));}
fn https_server_resumed(s) {return tls_server_resumed(nhs_selected_tls(s));}
fn https_server_client_fingerprint(s) {return tls_server_client_fingerprint(nhs_selected_tls(s));}

// A rejected response leaves the selected request intact. A successful
// response has copied all caller data, including an echoed request body.
fn https_server_reply(s,status,type,p,n,extra) {
    let c=nhs_current(s);
    if !c || !nhs_reply(c,status,type,p,n,extra) {return 0;}
    store64(s+64,0);
    if !nhs_renew(c) {nhs_drop(c);}
    return 1;
}
// Abort the entire selected connection, including any sibling streams.
fn https_server_abort(s) {
    let c=nhs_current(s);
    if !c {return 0;}
    nhs_drop(c);
    return 1;
}
