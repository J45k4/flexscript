// Verified, nonblocking HTTPS connection for an application-owned upgrade.
// The client handles asynchronous DNS, TCP and TLS. No HTTP bytes are sent
// until the caller supplies the upgrade request. Free with http_client_free.
import "client.flex";

fn http_upgrade_open(url,timeout) {
    let options=http_client_options();if !options {return 0;}
    store64(options,timeout);store64(options+8,0);store64(options+24,1);
    let r=http_client_start("GET",url,"",0,0,options);
    http_client_options_free(options);return r;
}
fn http_upgrade_authority(r) {return load64(r+112);}
fn http_upgrade_target(r) {return load64(r+120);}
// 1 ready, 0 pending, -1 failed. After readiness the caller owns deadlines.
fn http_upgrade_step(r) {
    if !r {return -1;}
    if load64(r)<4 && http_client_step(r)<0 {return -1;}
    if load64(r)<4 {return 0;}
    if load64(r)!=4 || !load64(r+16) {return -1;}
    return 1;
}
// Positive byte count, 0 EOF, -1 failure, -2 retry the same operation.
fn http_upgrade_io(r,write,bytes,n) {
    if !r || load64(r)!=4 || !load64(r+16) || !bytes || n<=0 {return -1;}
    if !hc_ready(r,load64(r+8),load64(r+376)) {return -2;}
    if write {return hc_ssl(r,1,bytes,n);}
    return hc_ssl(r,2,bytes,n);
}
// Pending TLS records, unsolicited input or EOF invalidate an idle connection.
fn http_upgrade_quiet(r) {
    if !r || load64(r)!=4 || !load64(r+16) || load64(r+376) {return 0;}
    let pending=ffi_symbol(tls_library,"SSL_has_pending");
    return pending && !ffi_call_i32(pending,load64(r+16),0,0,0,0,0) && !hc_ready(r,load64(r+8),1);
}
