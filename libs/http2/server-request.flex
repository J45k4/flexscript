// Convert one complete, validated HTTPS request to the exact header block
// consumed by http_request_parse. Keep body bytes out of the header arena.
import "server-state.flex";

fn h2s_token_byte(c,lower) {return h2c_token(c) && (!lower || c==h2c_lower(c));}

requires n>=0 && n<=65504 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==0 || result==1;
ensures !result || n>0;
fn h2s_token(p,n,lower) {
    if n<1 {return 0;}
    let i=0;
    invariant i>=0 && i<=n;
    decreases n-i;
    while i<n {
        if !h2s_token_byte(load8(p+i),lower) {return 0;}
        i=i+1;
    }
    return 1;
}
fn h2s_same(a,b) {
    let i=0;
    while load8(a+i) && h2c_lower(load8(a+i))==h2c_lower(load8(b+i)) {i=i+1;}
    return !load8(a+i) && !load8(b+i);
}
// RFC 3986 pchar, slash, and the query delimiter (also legal in query).
// Percent escapes must be complete and stay encoded for the application.
fn h2s_path_byte(c) {
    return h2c_digit(c) || (c>=65 && c<=90) || (c>=97 && c<=122)
        || c==45 || c==46 || c==95 || c==126 || c==33 || c==36 || c==38
        || c==39 || c==40 || c==41 || c==42 || c==43 || c==44 || c==59
        || c==61 || c==58 || c==64 || c==47 || c==63;
}
fn h2s_escape(p) {return cr_hex_value(load8(p))>=0 && cr_hex_value(load8(p+1))>=0;}

requires n>=0 && n<=65504 && readable_bytes(path,n);
reads bytes(path,n);
modifies nothing;
ensures result==0 || result==1;
ensures !result || (n>=1 && load8(path)==47);
fn h2s_target(path,n) {
    if n<1 || load8(path)!=47 {return 0;}
    let i=1;
    invariant i>=1 && i<=n;
    decreases n-i;
    while i<n {
        let c=load8(path+i);
        if c==37 {
            if i+3>n || !h2s_escape(path+i+1) {return 0;}
        }else if !h2s_path_byte(c) {return 0;}
        i=i+1;
    }
    return 1;
}
fn h2s_digits(end,n) {
    let size=1;
    while n>=10 {store8(end-size,48+n%10);n=n/10;size=size+1;}
    store8(end-size,48+n);
    return size;
}
fn h2s_header_end(at,n) {
    if at<0 || at>8192 || n<0 || n>8192-at {return -1;}
    return at+n;
}
fn h2s_append(s,p,n) {
    let at=load64(s+88);let next=h2s_header_end(at,n);
    if next<0 {return 0;}
    cr_copy(s+256+at,p,n);store64(s+88,next);
    return 1;
}
fn h2s_start(s,d,method,path,authority) {
    let m=hpack_value(d,method);let mn=hpack_value_size(d,method);
    let p=hpack_value(d,path);let pn=hpack_value_size(d,path);
    let a=hpack_value(d,authority);let an=hpack_value_size(d,authority);
    if mn>32 || !h2s_token(m,mn,0) || h2c_equal(m,"CONNECT")
        || !h2s_target(p,pn) || an>512 || !h2c_authority(a,an,s+160) {return 0;}
    store64(s+24,h2c_equal(m,"HEAD"));
    return h2s_append(s,m,mn) && h2s_append(s," ",1) && h2s_append(s,p,pn)
        && h2s_append(s," HTTP/1.1\r\nHost: ",17) && h2s_append(s,a,an) && h2s_append(s,"\r\n",2);
}
// An HTTP/2 sender may split Cookie into several fields for HPACK.
// RFC 9113 requires joining their values with "; " for an HTTP/1 consumer.
fn h2s_cookies(s,d,first) {
    if !h2s_append(s,"cookie: ",8) {return 0;}
    let i=first;
    while i<hpack_count(d) {
        if h2c_equal(hpack_name(d,i),"cookie") {
            if i!=first && !h2s_append(s,"; ",2) {return 0;}
            if !h2s_append(s,hpack_value(d,i),hpack_value_size(d,i)) {return 0;}
        }
        i=i+1;
    }
    return h2s_append(s,"\r\n",2);
}
fn h2s_ordinary(s,d,i) {
    let cookies=0;
    while i<hpack_count(d) {
        let name=hpack_name(d,i);
        if h2c_equal(name,"cookie") {
            if !cookies && !h2s_cookies(s,d,i) {return 0;}
            cookies=1;
        }else if !h2c_equal(name,"host") && !h2c_equal(name,"content-length") {
            if !h2s_append(s,name,hpack_name_size(d,i)) || !h2s_append(s,": ",2)
                || !h2s_append(s,hpack_value(d,i),hpack_value_size(d,i))
                || !h2s_append(s,"\r\n",2) {return 0;}
        }
        i=i+1;
    }
    return load64(s+88)<=8190;
}
// Validate the entire list before using C-string equality. Each name and
// value is length-delimited by HPACK and may initially contain NULs.
fn h2s_initial(s,d) {
    let method=-1;let path=-1;let authority=-1;let host=-1;let scheme=0;
    let count=hpack_count(d);let first=count;let i=0;
    while i<count {
        let name=hpack_name(d,i);let nn=hpack_name_size(d,i);
        let value=hpack_value(d,i);let vn=hpack_value_size(d,i);
        if !nn || !h2c_value(value,vn) {return 1;}
        if load8(name)==58 {
            if first!=count || !h2s_token(name+1,nn-1,1) {return 1;}
            if h2c_equal(name,":method") && method<0 {method=i;}
            else if h2c_equal(name,":scheme") && !scheme && h2c_equal(value,"https") {scheme=1;}
            else if h2c_equal(name,":path") && path<0 {path=i;}
            else if h2c_equal(name,":authority") && authority<0 {authority=i;}
            else {return 1;}
        }else {
            if first==count {first=i;}
            if !h2s_token(name,nn,1) || h2c_hop(name) {return 1;}
            if h2c_equal(name,"host") {
                if host>=0 {return 1;}
                host=i;
            }else if h2c_equal(name,"content-length") {
                if load64(s+80)>=0 {return 1;}
                let expected=h2c_decimal(value,vn);
                if expected<0 {return 1;}
                store64(s+80,expected);
            }else if h2c_equal(name,"te") && !h2s_same(value,"trailers") {return 1;}
            else if h2c_equal(name,"expect") {
                if load64(s+104) || !h2s_same(value,"100-continue") {return 1;}
                store64(s+104,1);
            }
        }
        i=i+1;
    }
    if authority<0 {authority=host;}
    if !scheme || method<0 || path<0 || authority<0 {return 1;}
    if host>=0 && !h2s_same(hpack_value(d,authority),hpack_value(d,host)) {return 1;}
    if !h2s_start(s,d,method,path,authority) {return 1;}
    if !h2s_ordinary(s,d,first) {return 11;}
    return 0;
}
// Trailers are validated and discarded. They can never populate or
// override the headers used for framing, routing or authorization.
fn h2s_trailers(d) {
    let i=0;
    while i<hpack_count(d) {
        let name=hpack_name(d,i);
        if !h2c_response_name(name,hpack_name_size(d,i))
            || !h2c_value(hpack_value(d,i),hpack_value_size(d,i))
            || h2c_equal(name,"content-length") || h2c_equal(name,"host")
            || h2c_equal(name,"expect") || h2c_equal(name,"trailer")
            || h2c_equal(name,"authorization") || h2c_equal(name,"proxy-authorization")
            || h2c_equal(name,"cookie") {return 1;}
        i=i+1;
    }
    return 0;
}
// Return a stream error or zero. Check all three possible END_STREAM
// sites, even when no DATA was sent or no length was declared.
fn h2s_body_error(expected,used,n,limit,end) {
    if expected< -1 || used<0 || used>1073741824 || n<0 || n>16384 {return 1;}
    let next=used+n;
    if next>limit || expected>limit {return 8;}
    if expected>=0 && (next>expected || (end && next!=expected)) {return 1;}
    return 0;
}
fn h2s_finish(s) {
    let size=load64(s+40);
    if size || load64(s+80)>=0 {
        let end=s+160;let n=h2s_digits(end,size);
        if !h2s_append(s,"Content-Length: ",16) || !h2s_append(s,end-n,n)
            || !h2s_append(s,"\r\n",2) {return 11;}
    }
    if !h2s_append(s,"\r\n",2) {return 11;}
    store8(s+256+load64(s+88),0);store64(s+8,1);
    return 0;
}
// Send a stateless HPACK block for :status 100 only when the request
// can actually continue. No application callback is needed for this.
fn h2s_continue(h,id) {
    let p=h2c_frame(h2s_out(h),6,1,4,id);
    store8(p,32);store8(p+1,8);store8(p+2,3);
    store8(p+3,49);store8(p+4,48);store8(p+5,48);
    return h2s_queue(h,15);
}
