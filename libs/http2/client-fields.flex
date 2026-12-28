// RFC 9113 section 8 field validation. HPACK values are byte slices.
// Check every byte, including embedded NUL, before exposing C strings.
import "client-wire.flex";
import "hpack.flex";
import "../ssh/dns.flex";

fn h2c_lower(c) {if c>=65 && c<=90 {return c+32;}return c;}
fn h2c_token(c) {
    return (c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122)
        || c==33 || c==35 || c==36 || c==37 || c==38 || c==39 || c==42
        || c==43 || c==45 || c==46 || c==94 || c==95 || c==96 || c==124 || c==126;
}
fn h2c_zlen(z,limit) {
    if z<=0 || z>0x7fffffffffffffff-limit {return -1;}
    let i=0;
    while i<=limit {
        if !load8(z+i) {return i;}
        i=i+1;
    }
    return -1;
}
fn h2c_equal(a,b) {
    let i=0;
    while load8(a+i) && load8(a+i)==load8(b+i) {i=i+1;}
    return load8(a+i)==load8(b+i);
}
fn h2c_matches(name,query) {
    let i=0;
    while load8(name+i) && load8(name+i)==h2c_lower(load8(query+i)) {i=i+1;}
    return !load8(name+i) && !load8(query+i);
}
fn h2c_value_octet(c,edge) {
    if c==9 || c==32 {return !edge;}
    return c>32 && c!=127;
}
fn h2c_value(p,n) {
    let i=0;
    while i<n {
        if !h2c_value_octet(load8(p+i),!i || i==n-1) {return 0;}
        i=i+1;
    }
    return 1;
}
fn h2c_hop(name) {
    return h2c_equal(name,"connection") || h2c_equal(name,"proxy-connection")
        || h2c_equal(name,"keep-alive") || h2c_equal(name,"transfer-encoding")
        || h2c_equal(name,"upgrade") || h2c_equal(name,"http2-settings");
}
// Bound each term before addition. Charge 32 for RFC list size and 2
// for the NUL terminators in our own string arena.
fn h2c_field_end(used,nn,vn,charge) {
    if used<0 || used>65536 || nn<1 || nn>65536 || vn<0 || vn>65536 {return -1;}
    let end=used+nn+vn+charge;
    if end>65536 {return -1;}
    return end;
}
fn h2c_list_size(used,nn,vn) {return h2c_field_end(used,nn,vn,32);}
fn h2c_digit(c) {return c>=48 && c<=57;}

// Share the native URL parser's literal address and DNS label rules.
// The unused trailer arena supplies scratch space for a 16-byte address.
fn h2c_authority(p,n,scratch) {
    if n<1 {return 0;}
    let i=0;
    if load8(p)==91 {
        i=1;
        while i<n && load8(p+i)!=93 {i=i+1;}
        if i==n || !snd_ipv6(p+1,i-1,scratch) {return 0;}
        i=i+1;
    }else {
        while i<n && load8(p+i)!=58 {i=i+1;}
        if snd_hostname(p,i)<0 && !snd_ipv4(p,i,scratch) {return 0;}
    }
    if i==n {return 1;}
    if load8(p+i)!=58 {return 0;}
    let port=0;i=i+1;
    while i<n {
        let c=load8(p+i);
        if !h2c_digit(c) {return 0;}
        port=port*10+c-48;
        if port>65535 {return 0;}
        i=i+1;
    }
    return port>0;
}
fn h2c_target(method,path,n) {
    if n<1 {return 0;}
    if n==1 && load8(path)==42 {return h2c_equal(method,"OPTIONS");}
    if load8(path)!=47 {return 0;}
    let i=1;
    while i<n {
        let c=load8(path+i);
        if c<=32 || c>=127 || c==35 || c==92 {return 0;}
        i=i+1;
    }
    return 1;
}

// A stream reserves two 64 KiB arenas. Before opening, the first holds
// the compressed request block and the second is scratch space. After
// opening they hold independent, owned final and trailer field lists.
fn h2c_fields(s,trailers) {return s+256+65536*trailers;}
fn h2c_encode(s,name,nn,value,vn,sensitive) {
    let used=h2c_list_size(load64(s+96),nn,vn);
    if used<0 {return 0;}
    let at=load64(s+88);
    let n=hpack_encode_field(h2c_fields(s,0)+at,65536-at,name,nn,value,vn,sensitive);
    if n<1 {return 0;}
    store64(s+88,at+n);store64(s+96,used);
    return 1;
}
fn h2c_request_field(s,field) {
    let name=load64(field);let nn=load64(field+8);
    let value=load64(field+16);let vn=load64(field+24);
    if h2c_list_size(load64(s+96),nn,vn)<0 || !cr_span(name,nn) || !cr_span(value,vn) {return 0;}
    let lower=h2c_fields(s,1);let i=0;
    while i<nn {
        let c=load8(name+i);
        if !h2c_token(c) {return 0;}
        store8(lower+i,h2c_lower(c));i=i+1;
    }
    store8(lower+nn,0);
    if h2c_hop(lower) || h2c_equal(lower,"host") || h2c_equal(lower,"content-length")
        || !h2c_value(value,vn) {return 0;}
    if h2c_equal(lower,"te") {
        if vn!=8 {return 0;}
        i=0;
        while i<8 {
            if h2c_lower(load8(value+i))!=load8("trailers"+i) {return 0;}
            i=i+1;
        }
    }
    let secret=h2c_equal(lower,"authorization") || h2c_equal(lower,"proxy-authorization")
        || h2c_equal(lower,"cookie");
    return h2c_encode(s,lower,nn,value,vn,secret);
}
fn h2c_request_fields(s,method,authority,path,headers,count) {
    let mn=h2c_zlen(method,32);let an=h2c_zlen(authority,512);let pn=h2c_zlen(path,65504);
    if mn<1 || h2c_equal(method,"CONNECT") || !h2c_authority(authority,an,h2c_fields(s,1))
        || !h2c_target(method,path,pn) {return 0;}
    let i=0;
    while i<mn {if !h2c_token(load8(method+i)) {return 0;}i=i+1;}
    store64(s+24,h2c_equal(method,"HEAD"));
    // Advertise the stateless encoder's zero dynamic table size. This
    // also satisfies any intervening SETTINGS_HEADER_TABLE_SIZE shrink.
    store8(h2c_fields(s,0),32);store64(s+88,1);
    if !h2c_encode(s,":method",7,method,mn,0) || !h2c_encode(s,":scheme",7,"https",5,0)
        || !h2c_encode(s,":authority",10,authority,an,0) || !h2c_encode(s,":path",5,path,pn,0) {return 0;}
    i=0;
    while i<count {
        if !h2c_request_field(s,headers+32*i) {return 0;}
        i=i+1;
    }
    if load64(s+32) || h2c_equal(method,"POST") || h2c_equal(method,"PUT") || h2c_equal(method,"PATCH") {
        let p=h2c_fields(s,1)+32;let n=load64(s+40);let size=1;
        while n>=10 {store8(p-size,48+n%10);n=n/10;size=size+1;}
        store8(p-size,48+n);
        if !h2c_encode(s,"content-length",14,p-size,size,0) {return 0;}
    }
    return 1;
}

fn h2c_status_value(p,n) {
    if n!=3 {return 0;}
    let a=load8(p);let b=load8(p+1);let c=load8(p+2);
    if a<49 || a>53 || !h2c_digit(b) || !h2c_digit(c) {return 0;}
    let code=(a-48)*100+(b-48)*10+c-48;
    if code==101 {return 0;}
    return code;
}
fn h2c_decimal_step(v,c) {
    if !h2c_digit(c) || v<0 || v>922337203685477580 || (v==922337203685477580 && c>55) {return -1;}
    return v*10+(c-48);
}
fn h2c_decimal(p,n) {
    if n<1 {return -1;}
    let i=0;let v=0;
    while i<n {
        v=h2c_decimal_step(v,load8(p+i));
        if v<0 {return -1;}
        i=i+1;
    }
    return v;
}
fn h2c_no_content(status,head) {
    return head || status==204 || status==205 || status==304;
}
// Content-Length on HEAD or 304 describes a selected representation.
// It neither consumes the body budget nor requires a subsequent DATA.
// Return the RFC error to send, or zero to admit this body transition.
fn h2c_body_error(status,head,expected,used,n,limit,end) {
    if status<200 || status>599 || expected< -1 || used<0 || n<0 {return 1;}
    if status==204 && expected>=0 {return 1;}
    if status==205 && expected>0 {return 1;}
    if h2c_no_content(status,head) {
        if used || n {return 1;}
        return 0;
    }
    if used>67108864 || n>16384 {return 8;}
    let next=used+n;
    if next>limit || expected>limit {return 8;}
    if expected>=0 && (next>expected || (end && next!=expected)) {return 1;}
    return 0;
}
fn h2c_response_name(name,n) {
    let i=0;
    while i<n {
        let c=load8(name+i);
        if !h2c_token(c) || h2c_lower(c)!=c {return 0;}
        i=i+1;
    }
    return n>0 && !h2c_hop(name) && !h2c_equal(name,"te");
}
// Reserve the complete pointer table before copying strings. Nothing
// is published until validation of the whole block succeeds.
fn h2c_copy_field(base,index,at,name,nn,value,vn) {
    let end=h2c_field_end(at,nn,vn,2);
    if end<0 {return -1;}
    let p=base+at;
    store64(base+16*index,p);store64(base+16*index+8,p+nn+1);
    cr_copy(p,name,nn);store8(p+nn,0);
    cr_copy(p+nn+1,value,vn);store8(p+nn+1+vn,0);
    return end;
}
fn h2c_response_fields(s,decoder,end) {
    let count=hpack_count(decoder);
    let status=load64(s+72);let trailers=status!=0;let i=0;
    if trailers {
        if !end || h2c_no_content(status,load64(s+24)) {return 1;}
    }else {
        if !count || hpack_name_size(decoder,0)!=7 || !crypto_equal(hpack_name(decoder,0),":status",7) {return 1;}
        status=h2c_status_value(hpack_value(decoder,0),hpack_value_size(decoder,0));
        if !status || (status<200 && end) {return 1;}
        i=1;
    }
    let expected=load64(s+80);let used=0;let fields=0;let at=16*(count-i);
    while i<count {
        let name=hpack_name(decoder,i);let nn=hpack_name_size(decoder,i);
        let value=hpack_value(decoder,i);let vn=hpack_value_size(decoder,i);
        used=h2c_list_size(used,nn,vn);
        if used<0 || !h2c_response_name(name,nn) || !h2c_value(value,vn) {return 1;}
        if h2c_equal(name,"content-length") {
            if trailers || expected>=0 || status<200 {return 1;}
            expected=h2c_decimal(value,vn);
            if expected<0 {return 1;}
        }
        if trailers && h2c_equal(name,"host") {return 1;}
        if status>=200 {
            at=h2c_copy_field(h2c_fields(s,trailers),fields,at,name,nn,value,vn);
            if at<0 {return 1;}
        }
        fields=fields+1;i=i+1;
    }
    if status<200 {
        if load64(s+144)>=32 {return 11;}
        store64(s+144,load64(s+144)+1);store64(s+152,status);
        return 0;
    }
    let code=h2c_body_error(status,load64(s+24),expected,load64(s+128),0,load64(s+120),end);
    if code {return code;}
    store64(s+72,status);store64(s+80,expected);
    store64(s+104+8*trailers,fields);
    return 0;
}
