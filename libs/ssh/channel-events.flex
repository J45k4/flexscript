import "channel-global.flex";

// The embedded server recognizes no-more-sessions. Unknown global requests
// get a standard failure if the sender requested a reply.
fn sc_global(s,c) {
    let name=sw_field(c);
    let no_more=name && sw_eq(name,sw_length(c),"no-more-sessions@openssh.com");
    let reply=sw_get8(c);
    if !sw_ok(c) {return 0;}
    if st_server(s) && no_more && !sw_left(c) {
        store64(s+136,1);
        return !reply || st_message(s,st_writer(s,81));
    }
    return !reply || st_message(s,st_writer(s,82));
}
fn sc_open_request(s,q,c) {
    let name=sw_field(c);let size=sw_length(c);
    let peer=sw_get32(c);let window=sw_get32(c);let max=sw_get32(c);
    if !sw_ok(c) || !size || !sc_peer_available(s,peer) {return 0;}
    if !st_server(s) && sw_eq(name,size,"forwarded-tcpip") {
        return sg_offer(s,c,peer,window,max);
    }
    if !st_server(s) || !q || !sw_eq(name,size,"session") || load64(s+136)
        || load64(q+16) || sw_left(c) || !max {
        return sg_reject(s,peer);
    }
    return sc_establish(q,peer,window,max) && sg_confirm(s,q);
}
fn sc_open_response(s,q,c,type) {
    if st_server(s) || load64(q+16) {return 0;}
    if type==92 {
        sw_get32(c);sw_field(c);sw_field(c);
        if sw_left(c)!=0 {return 0;}
        store64(q+16,2);return 1;
    }
    if type!=91 {return 0;}
    let peer=sw_get32(c);let window=sw_get32(c);let max=sw_get32(c);
    return sw_left(c)==0 && sc_peer_available(s,peer) && sc_establish(q,peer,window,max);
}
fn sc_response(s,q,reply,success) {
    if !reply || load64(q+88) {return 1;}
    return sc_empty(s,q,100-success);
}
fn sc_no_nul(p,n,limit) {
    if !p || n<0 || n>limit {return 0;}
    let i=0;
    while i<n {if !load8(p+i) {return 0;}i=i+1;}
    return 1;
}
// RFC 4254 section 6.2 ignores zero dimensions. Commit the new geometry
// only after checking the whole request, including the PTY mode string.
fn sc_dimensions(q,c,pty) {
    let cols=sw_get32(c);let rows=sw_get32(c);
    sw_get32(c);sw_get32(c);
    if (pty && !sw_field(c)) || sw_left(c)!=0 {return 0;}
    if cols {store64(q+144,cols);}
    if rows {store64(q+152,rows);}
    return 1;
}
fn sc_pty(q,c) {
    if !load64(q+192) || load64(q+168) || load64(q+128) {return 0;}
    let term=sw_field(c);let n=sw_length(c);
    if !sc_no_nul(term,n,255) || !sc_dimensions(q,c,1) {return 0;}
    cr_copy(q+256,term,n);store8(q+256+n,0);
    store64(q+160,n);store64(q+168,1);
    return 1;
}
// The server returns a request to the embedding application for a decision.
// The request is never interpreted by a local command processor.
fn sc_server_request(s,q,c,name,n,reply) {
    if sw_eq(name,n,"pty-req") {return sc_response(s,q,reply,sc_pty(q,c));}
    if sw_eq(name,n,"window-change") {
        let ok=load64(q+168) && sc_dimensions(q,c,0);
        return sc_response(s,q,reply,ok);
    }
    let kind=0;
    if sw_eq(name,n,"exec") {kind=1;}
    if sw_eq(name,n,"shell") {kind=2;}
    if sw_eq(name,n,"subsystem") {kind=3;}
    if !kind || load64(q+128) || load64(q+88) {return sc_response(s,q,reply,0);}
    let length=0;
    if kind!=2 {
        let command=sw_field(c);length=sw_length(c);
        if !sc_no_nul(command,length,32768) {return sc_response(s,q,reply,0);}
        cr_copy(q+512,command,length);
    }
    if sw_left(c)!=0 {return 0;}
    store8(q+512+length,0);
    store64(q+128,kind);store64(q+136,length);store64(q+176,1);store64(q+184,reply);
    return 1;
}
fn sc_status(s,q,status,left) {
    if load64(q+112) || left!=0 {return 0;}
    store64(q+112,1);store64(q+208,status);
    if load64(s+112)==q {store64(s+128,status);}
    return 1;
}
fn sc_request(s,q,c) {
    let name=sw_field(c);let n=sw_length(c);let reply=sw_get8(c);
    if !name || !n || !sw_ok(c) {return 0;}
    if st_server(s) {return sc_server_request(s,q,c,name,n,reply);}
    if load64(q+120) {return sc_response(s,q,reply,0);}
    if sw_eq(name,n,"exit-status") {
        let status=sw_get32(c);
        return sc_status(s,q,status,sw_left(c)) && sc_response(s,q,reply,1);
    }
    if sw_eq(name,n,"exit-signal") {
        sw_field(c);sw_get8(c);sw_field(c);sw_field(c);
        if load64(q+112) || sw_left(c)!=0 {return 0;}
        store64(q+112,1);store64(q+200,1);
        return sc_response(s,q,reply,1);
    }
    return sc_response(s,q,reply,0);
}
fn sc_route(s,q,c,type) {
    if !load64(q+16) {return sc_open_response(s,q,c,type);}
    if load64(q+16)!=1 || load64(q+96) {return 0;}
    if type==93 {
        let credit=sc_credit(load64(q+24),sw_get32(c));
        if credit<0 || sw_left(c)!=0 {return 0;}
        store64(q+24,credit);return 1;
    }
    if type==94 || type==95 {
        if type==95 && (sw_get32(c)!=1 || st_server(s) || load64(q+120)) {return 0;}
        let data=sw_field(c);
        return data && sw_left(c)==0 && sc_enqueue(q,type==95,data,sw_length(c));
    }
    if type==98 {return sc_request(s,q,c);}
    if sw_left(c)!=0 {return 0;}
    if type==96 {
        if load64(q+80) {return 0;}
        store64(q+80,1);return 1;
    }
    if type==97 {
        store64(q+80,1);store64(q+96,1);
        return sc_close(s,q);
    }
    if (type==99 || type==100) && load64(q+104)==1 {
        store64(q+104,type-97);return 1;
    }
    return 0;
}
fn sc_dispatch(s,n) {
    let type=load8(st_in(s));let c=st_reader(s,n);
    if type==80 {return sc_global(s,c);}
    if type==81 || type==82 {return sg_result(s,c,type==81);}
    if type==90 {return sc_open_request(s,sc_get(s),c);}
    let id=sw_get32(c);
    if !sw_ok(c) {return 0;}
    let q=sc_lookup(s,id);
    if !q || !sc_route(s,q,c,type) {return 0;}
    return !load64(q+216) || sc_retire(s,q);
}
fn ssh_channel_pump(s) {
    if !ssh_authenticated(s) {return 0;}
    let n=st_event(s);if !n {return 0;}
    if n>0 && !sc_dispatch(s,n) {return st_fail(s,"Unexpected SSH channel message");}
    return sg_activity(s) && st_maintain(s);
}
