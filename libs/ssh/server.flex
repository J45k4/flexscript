// An embedded service, never a system-login daemon. The application
// chooses its host key, authorized user/key, and allowed requests. No
// shell, filesystem, or network access is delegated to the peer.
import "channel.flex";

fn ssh_server_request(s,allow_pty) {
    let q=sc_allocate(s,1);if !q {return 0;}
    store64(q+192,allow_pty!=0);
    if !sc_wait_while(s,q+176,0,q+96) {return 0;}
    if load64(q+96) {sc_release(s);return 0;}
    return load64(q+128); // 1 exec, 2 shell, 3 subsystem
}
fn ssh_server_command(s) {
    let q=sc_get(s);
    if !q || !st_server(s) || !load64(q+128) {return 0;}
    return q+512;
}
fn ssh_server_terminal(s) {
    let q=sc_get(s);if !q || !st_server(s) || !load64(q+168) {return 0;}
    return q+256;
}
fn ssh_server_columns(s) {if !ssh_server_terminal(s) {return 0;}return load64(sc_get(s)+144);}
fn ssh_server_rows(s) {if !ssh_server_terminal(s) {return 0;}return load64(sc_get(s)+152);}
fn ssh_server_reply(s,accept) {
    let q=sc_get(s);
    if !q || !st_server(s) || !load64(q+176) || load64(q+88) {return 0;}
    if !sc_response(s,q,load64(q+184),accept!=0) {return 0;}
    // A client may end the whole connection on a rejected exec request.
    // Send FAILURE and CLOSE without requiring a second round trip here.
    // Call ssh_channel_close to drain the acknowledgement before reuse.
    if !accept {return sc_close(s,q);}
    store64(q+176,0);return 1;
}
fn ssh_server_stderr(s,buf,n) {
    return ssh_authenticated(s) && st_server(s) && sc_write(s,buf,n,1);
}
fn ssh_server_exit(s,code) {
    let q=sc_get(s);
    if !q || !st_server(s) || load64(q+176) || load64(q+88) || code<0 || code>0xffffffff {return 0;}
    let c=sc_request_start(s,q,"exit-status",0);
    return sw_word(c,code) && st_message(s,c) && sc_eof(s,q) && ssh_channel_close(s);
}
