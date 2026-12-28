// Socket-free server transcripts. Exercise the public byte API, independent
// wire fixtures, the production HTTP/1 parser, and checked object bounds.
import "../server.flex";
import "../../http/request.flex";

global h2st_wire=0;
global h2st_block=0;
global h2st_data=0;
global h2st_decoder=0;

fn h2st_check(ok,label) {
    if !ok {
        m_print(2,"HTTP/2 server test failed at ");m_print(2,label);m_print(2,"\n");
        syscall(60,1,0,0,0,0,0);
    }
    return 1;
}
fn h2st_hex(dst,hex) {
    let n=crypto_unhex(hex,m_len(hex),dst,262144);
    h2st_check(n>=0,"fixture hex");return n;
}
fn h2st_frame(out,kind,flags,id,n) {
    store8(out,n>>16);store8(out+1,n>>8);store8(out+2,n);
    store8(out+3,kind);store8(out+4,flags);cr_store32be(out+5,id);
    return out+9;
}
fn h2st_is(p,kind,flags,id,n) {
    return p && (cr_load32be(p)>>8)==n && load8(p+3)==kind
        && load8(p+4)==flags && cr_load32be(p+5)==id;
}
fn h2st_in(h,kind,flags,id,body,n) {
    cr_copy(h2st_frame(h2st_wire,kind,flags,id,n),body,n);
    return h2_server_feed(h,h2st_wire,n+9);
}
fn h2st_send(h,kind,flags,id,body,n) {
    return h2st_check(h2st_in(h,kind,flags,id,body,n)==n+9,"input frame consumed");
}
fn h2st_raw(h,id,flags,hex) {
    let n=h2st_hex(h2st_block,hex);
    return h2st_send(h,1,flags,id,h2st_block,n);
}
fn h2st_out(h,kind,flags,id,n) {
    let p=h2_server_output(h);
    h2st_check(h2_server_output_size(h)==n+9 && h2st_is(p,kind,flags,id,n),"single outbound frame");
    return p+9;
}
fn h2st_drain(h) {
    let n=h2_server_output_size(h);
    return h2st_check(n && h2_server_drain(h,n),"drain complete offer");
}
fn h2st_empty(h) {
    return h2st_check(!h2_server_output(h) && !h2_server_output_size(h),"no pending output");
}
fn h2st_fresh(limit,budget) {
    let h=h2_server_new(limit,budget);
    h2st_check(h && !h2_server_failed(h) && !h2_server_done(h) && !h2_server_reserved(h),"initial state");
    let n=h2st_hex(h2st_block,"00001e04000000000000010000100000030000001000040000ffff000500004000000600004000");
    let out=h2_server_output(h);
    h2st_check(n==39 && h2_server_output_size(h)==n && crypto_equal(out,h2st_block,n),"server SETTINGS");
    h2st_check(!h2_server_drain(h,40) && !h2_server_drain(h,-1) && h2_server_drain(h,0)
        && h2_server_drain(h,1) && h2_server_output(h)==out+1 && h2_server_output_size(h)==38
        && !h2_server_feed(h,"P",1) && h2_server_drain(h,38),"partial preface output lock");
    return h;
}
fn h2st_start(limit,budget) {
    let h=h2st_fresh(limit,budget);
    cr_copy(h2st_wire,"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n",24);
    h2st_frame(h2st_wire+24,4,0,0,0);h2st_frame(h2st_wire+33,4,1,0,0);
    let i=0;
    while i<42 {
        h2st_check(h2_server_feed(h,h2st_wire+i,1)==1,"bytewise client preface");
        i=i+1;
    }
    h2st_out(h,4,1,0,0);h2st_drain(h);h2st_empty(h);
    return h;
}
fn h2st_reset(h,id,code) {
    h2st_check(!h2_server_failed(h) && cr_load32be(h2st_out(h,3,0,id,4))==code,"stream-local reset");
    return h2st_drain(h);
}
fn h2st_fatal(h,last,code) {
    h2st_check(h2_server_failed(h) && h2_server_error(h)==code && !h2_server_done(h)
        && h2_server_feed(h,"ignored",7)== -1 && !h2_server_next(h),"sticky failure");
    let p=h2st_out(h,7,0,0,8);
    h2st_check(cr_load32be(p)==last && cr_load32be(p+4)==code,"GOAWAY reason and last stream");
    h2st_check(h2_server_drain(h,16) && !h2_server_done(h) && h2_server_drain(h,1)
        && h2_server_done(h),"GOAWAY partial drain closes once");
    h2st_empty(h);return h2_server_free(h);
}
fn h2st_setting(h,key,value) {
    store8(h2st_block,key>>8);store8(h2st_block+1,key);cr_store32be(h2st_block+2,value);
    h2st_send(h,4,0,0,h2st_block,6);
    h2st_out(h,4,1,0,0);return h2st_drain(h);
}
fn h2st_word(h,kind,id,value) {
    cr_store32be(h2st_block,value);
    return h2st_send(h,kind,0,id,h2st_block,4);
}
fn h2st_pair(at,name,nn,value,vn) {
    let n=hpack_encode_field(h2st_block+at,65536-at,name,nn,value,vn,0);
    h2st_check(n>0,"field fixture");return at+n;
}
fn h2st_field(at,name,value) {return h2st_pair(at,name,m_len(name),value,m_len(value));}
fn h2st_begin(method,path) {
    let at=h2st_field(0,":method",method);
    at=h2st_field(at,":scheme","https");
    at=h2st_field(at,":authority","Example.org:443");
    return h2st_field(at,":path",path);
}
fn h2st_get(h,id) {return h2st_raw(h,id,5,"82878401026162");}
fn h2st_post(h,id) {return h2st_raw(h,id,4,"83878401026162");}
fn h2st_next(h,id) {
    let s=h2_server_next(h);
    h2st_check(s && h2_server_id(s)==id,"ready stream id");
    return s;
}
fn h2st_request(s,head,body,n) {
    let p=h2_server_headers(s);let size=h2_server_headers_size(s);
    h2st_check(size==m_len(head) && crypto_equal(p,head,size+1),"exact canonical block");
    let mark=m_mark();let r=http_request_new();
    h2st_check(http_request_parse(r,p,size)==200 && http_request_length(r)==n
        && http_request_header(r,"host") && !http_request_repeated(r,"host")
        && !http_request_repeated(r,"content-length"),"HTTP request parser");
    m_reset(mark);
    h2st_check(h2_server_size(s)==n && crypto_equal(h2_server_body(s),body,n)
        && !load8(h2_server_body(s)+n),"exact binary body");
    return 1;
}
fn h2st_response(h,id,flags,status) {
    let n=h2_server_output_size(h)-9;let p=h2st_out(h,1,flags,id,n);
    h2st_check(n>1 && load8(p)==32 && hpack_decode(h2st_decoder,p,n)
        && m_eq(hpack_name(h2st_decoder,0),":status") && m_eq(hpack_value(h2st_decoder,0),status),"response HPACK status");
    return h2st_drain(h);
}
fn h2st_header(i,name,value) {
    return h2st_check(m_eq(hpack_name(h2st_decoder,i),name) && m_eq(hpack_value(h2st_decoder,i),value),"response field");
}
fn h2st_payload(h,id,flags,body,n) {
    h2st_check(crypto_equal(h2st_out(h,0,flags,id,n),body,n),"response payload bytes");
    return h2st_drain(h);
}
fn h2st_accept(h,s,status) {
    return h2st_check(h2_server_respond(h,s,status,0,0,0,0),"empty response accepted");
}

fn h2st_basic() {
    h2st_check(!h2_server_new(-1,0) && !h2_server_new(1073741825,0) && !h2_server_new(0,-1)
        && h2_server_failed(0) && h2_server_done(0) && !h2_server_next(0) && !h2_server_free(0)
        && !h2_server_headers(0) && !h2_server_headers_size(0) && !h2_server_body(0)
        && !h2_server_size(0) && !h2_server_id(0) && !h2_server_drain(0,0),"invalid arguments");
    let h=h2st_start(16,16);
    h2st_check(!h2_server_feed(h,0,0) && h2_server_feed(h,0,1)== -1
        && h2_server_feed(h,h,1)== -1 && h2_server_feed(h,"",-1)== -1
        && !h2_server_failed(h),"invalid spans");
    let n=h2st_begin("POST","/order/%2f?q=a+b&x=%40");
    n=h2st_field(n,"host","example.ORG:443");n=h2st_field(n,"cookie","a=1");
    n=h2st_field(n,"x-trace","one");n=h2st_field(n,"cookie","b=2");n=h2st_field(n,"te","Trailers");
    // Split a field inside its value. END_STREAM comes on trailing HEADERS.
    store8(h2st_data,3);cr_store32be(h2st_data+1,0x80000003);store8(h2st_data+5,128);
    cr_copy(h2st_data+6,h2st_block,9);cr_fill(h2st_data+15,0,3);
    h2st_send(h,1,40,0x80000001,h2st_data,18);
    h2st_send(h,9,1,1,h2st_block+9,4);
    h2st_send(h,9,4,1,h2st_block+13,n-13);
    h2st_check(!h2_server_next(h),"continuation flags cannot end stream");
    store8(h2st_data,2);cr_copy(h2st_data+1,"a\0b",3);cr_fill(h2st_data+4,0,2);
    h2st_send(h,0,8,1,h2st_data,6);
    h2st_check(h2_server_reserved(h)==3 && !h2_server_next(h),"padding excluded from body budget");
    h2st_get(h,3);
    let s=h2st_next(h,3);
    h2st_request(s,"GET / HTTP/1.1\r\nHost: ab\r\n\r\n",0,0);
    h2st_check(!h2_server_next(h),"dispatch once");
    h2st_accept(h,s,204);h2st_response(h,3,5,"204");
    h2st_check(hpack_count(h2st_decoder)==1,"204 has no Content-Length");
    h2st_send(h,0,0,1,"cd",2);
    n=h2st_field(0,"x-complete","true");
    h2st_send(h,1,1,1,h2st_block,1);h2st_send(h,9,4,1,h2st_block+1,n-1);
    s=h2st_next(h,1);
    h2st_request(s,"POST /order/%2f?q=a+b&x=%40 HTTP/1.1\r\nHost: Example.org:443\r\ncookie: a=1; b=2\r\nx-trace: one\r\nte: Trailers\r\nContent-Length: 5\r\n\r\n","a\0bcd",5);
    cr_copy(h2st_data,"hi\0!!",5);
    h2st_check(h2_server_respond(h,s,201,"text/plain",h2st_data,5,
        "Set-Cookie: x=1\r\nSet-Cookie:\ty=2\t\r\nX-Empty: \r\n"),"owned response copy");
    cr_fill(h2st_data,90,5);
    h2st_check(!h2_server_respond(h,s,200,0,0,0,0) && h2_server_reserved(h)==5,"one final response");
    h2st_response(h,1,4,"201");h2st_header(1,"content-type","text/plain");h2st_header(2,"content-length","5");
    h2st_header(3,"set-cookie","x=1");h2st_header(4,"set-cookie","y=2");h2st_header(5,"x-empty","");
    let out=h2st_out(h,0,1,1,5);
    h2st_check(crypto_equal(out,"hi\0!!",5) && h2_server_drain(h,11) && h2_server_reserved(h)==5
        && h2_server_output_size(h)==3 && h2_server_output(h)==out+2
        && !h2_server_feed(h,"x",1) && h2_server_drain(h,3) && !h2_server_reserved(h),"last DATA partial drain");
    h2st_empty(h);
    h2st_raw(h,5,5,"8287840f1703616263");
    s=h2st_next(h,5);h2st_request(s,"GET / HTTP/1.1\r\nHost: abc\r\n\r\n",0,0);
    h2st_accept(h,s,304);h2st_response(h,5,5,"304");h2st_check(hpack_count(h2st_decoder)==1,"304 metadata");
    h2_server_free(h);
    return 1;
}

fn h2st_invalid_extra(h,s,extra) {
    return h2st_check(!h2_server_respond(h,s,200,"text/plain","ok",2,extra),"invalid extra field rejected");
}
fn h2st_responses() {
    let h=h2st_start(16,16);
    let at=h2st_begin("HEAD","/");
    h2st_send(h,1,5,1,h2st_block,at);
    let s=h2st_next(h,1);
    h2st_check(!h2_server_respond(h,s,199,0,0,0,0) && !h2_server_respond(h,s,600,0,0,0,0)
        && !h2_server_respond(h,s,200,0,0,-1,0) && !h2_server_respond(h,s,200,0,0,1073741825,0)
        && !h2_server_respond(h,s,200,"bad\r\nX: y",0,1,0)
        && !h2_server_respond(h,s,200," bad",0,1,0),"invalid status, length and media type");
    h2st_invalid_extra(h,s,"X: yes\r\n\r\nX: no");h2st_invalid_extra(h,s,"X: one\nY: two");
    h2st_invalid_extra(h,s,"X: yes\r");h2st_invalid_extra(h,s,"X: ok\r\n Y: value");
    h2st_invalid_extra(h,s,"X");h2st_invalid_extra(h,s,"X : y");
    h2st_invalid_extra(h,s,":Status: 200");h2st_invalid_extra(h,s,"TRANSFER-Encoding: chunked");
    h2st_invalid_extra(h,s,"Connection: close");h2st_invalid_extra(h,s,"Upgrade: other");
    h2st_invalid_extra(h,s,"Keep-Alive: timeout=5");h2st_invalid_extra(h,s,"Te: trailers");
    h2st_invalid_extra(h,s,"Trailer: Content-MD5");h2st_invalid_extra(h,s,"content-length: 2");
    h2st_invalid_extra(h,s,"Content-Type: other");h2st_invalid_extra(h,s,"host: example.org");
    h2st_request(s,"HEAD / HTTP/1.1\r\nHost: Example.org:443\r\n\r\n",0,0);
    h2st_check(h2_server_respond(h,s,200,"application/json",0,300,"X-Info: test")
        && !h2_server_reserved(h),"HEAD only needs representation length");
    h2st_response(h,1,5,"200");h2st_header(1,"content-type","application/json");
    h2st_header(2,"content-length","300");h2st_header(3,"x-info","test");
    h2st_empty(h);
    h2st_get(h,3);s=h2st_next(h,3);
    h2st_check(!h2_server_respond(h,s,200,0,0,1,0)
        && h2_server_respond(h,s,205,"text/plain","hi",2,0),"205 suppresses payload");
    h2st_response(h,3,5,"205");h2st_header(1,"content-length","0");h2st_empty(h);
    h2st_get(h,5);s=h2st_next(h,5);
    cr_copy(h2st_data,"X-Large: ",9);cr_fill(h2st_data+9,122,50000);store8(h2st_data+50009,0);
    h2st_check(h2_server_respond(h,s,200,"text/plain",0,0,h2st_data),"large response fields");
    cr_fill(h2st_data,42,50009);
    let p=h2_server_output(h);let total=h2_server_output_size(h);let used=0;let off=0;
    while off<total {
        let n=cr_load32be(p+off)>>8;let kind=9;let flags=0;
        if !off {kind=1;flags=1;}
        if off+9+n==total {flags=4;}
        h2st_check(n && n<=16384 && off+9+n<=total && h2st_is(p+off,kind,flags,5,n),"response continuation sequence");
        cr_copy(h2st_block+used,p+off+9,n);used=used+n;off=off+9+n;
    }
    cr_fill(h2st_data,122,50000);
    h2st_check(total==used+36 && hpack_decode(h2st_decoder,h2st_block,used)
        && hpack_value_size(h2st_decoder,3)==50000 && crypto_equal(hpack_value(h2st_decoder,3),h2st_data,50000)
        && h2_server_drain(h,16390) && !h2_server_feed(h,"x",1)
        && h2_server_drain(h,total-16390),"copied fields and indivisible block");
    h2st_setting(h,6,42);h2st_get(h,7);s=h2st_next(h,7);
    h2st_check(!h2_server_respond(h,s,200,0,0,0,0),"peer header limit includes status and length");
    h2st_accept(h,s,204);h2st_response(h,7,5,"204");
    h2st_get(h,9);s=h2st_next(h,9);h2st_accept(h,s,204);
    h2st_setting(h,6,41);h2st_reset(h,9,7);
    h2st_empty(h);h2_server_free(h);
    return 1;
}

fn h2st_budget() {
    let h=h2st_start(8,8);
    h2st_check(!h2_server_budget(0,8) && !h2_server_budget(h,-1) && h2_server_budget(h,16) && h2_server_budget(h,8),"live budget adjustment");
    h2st_post(h,1);h2st_post(h,3);
    h2st_send(h,0,0,1,"abcde",5);h2st_send(h,0,1,3,"xyz",3);
    let s=h2st_next(h,3);
    h2st_check(!h2_server_budget(h,7) && h2_server_budget(h,8)
        && h2_server_reserved(h)==8 && !h2_server_respond(h,s,200,0,"1234",4,0)
        && h2_server_reserved(h)==8 && m_eq(h2_server_body(s),"xyz"),"aggregate response limit is retryable");
    h2st_check(h2_server_respond(h,s,200,0,h2_server_body(s),3,0)
        && h2_server_reserved(h)==8,"response replaces request at exact cap");
    h2st_send(h,0,1,1,"f",1);h2st_reset(h,1,8);
    h2st_check(h2_server_reserved(h)==3 && !h2_server_next(h),"denied growth releases just that stream");
    h2st_response(h,3,4,"200");h2st_payload(h,3,1,"xyz",3);h2st_empty(h);
    h2st_post(h,5);h2st_send(h,0,0,5,"ab",2);h2st_send(h,0,0,5,"c",1);
    h2st_send(h,0,1,5,"defgh",5);s=h2st_next(h,5);
    h2st_request(s,"POST / HTTP/1.1\r\nHost: ab\r\nContent-Length: 8\r\n\r\n","abcdefgh",8);
    h2st_check(h2_server_respond(h,s,200,0,h2_server_body(s)+1,7,0)
        && h2_server_reserved(h)==7,"owned response copied from request slice");
    h2st_response(h,5,4,"200");h2st_word(h,3,5,8);
    h2st_check(!h2_server_reserved(h) && !h2_server_respond(h,s,200,0,0,0,0),"peer reset releases response");
    h2st_post(h,7);h2st_send(h,0,1,7,"123456789",9);h2st_reset(h,7,8);
    h2st_raw(h,9,4,"838784010261620f0d0139");h2st_reset(h,9,8);
    h2st_post(h,11);h2st_send(h,0,0,11,"abc",3);h2st_word(h,3,11,0);
    h2st_check(!h2_server_next(h) && !h2_server_reserved(h),"peer reset releases pending upload");
    h2_server_free(h);

    h=h2st_start(0,0);h2st_get(h,1);s=h2st_next(h,1);
    h2st_check(!h2_server_respond(h,s,200,0,"!",1,0),"zero budget");
    h2st_accept(h,s,200);h2st_response(h,1,5,"200");h2st_header(1,"content-length","0");
    h2st_post(h,3);h2st_send(h,0,1,3,"!",1);h2st_reset(h,3,8);
    h2_server_free(h);
    return 1;
}
fn h2st_multiplex() {
    let h=h2st_start(16,64);
    let id=1;
    while id<=31 {h2st_post(h,id);id=id+2;}
    // Refused stream inserts x-key: one. In-flight trailing HEADERS
    // insert x-key: two, which the next accepted stream indexes at 62.
    h2st_raw(h,33,4,"828784010261624005782d6b6579036f6e65");h2st_reset(h,33,7);
    h2st_send(h,0,0,33,"late",4);h2st_raw(h,33,5,"7e0374776f");
    h2st_word(h,3,1,8);h2st_raw(h,35,5,"82878401026162be");
    let s=h2st_next(h,35);
    h2st_request(s,"GET / HTTP/1.1\r\nHost: ab\r\nx-key: two\r\n\r\n",0,0);
    h2st_accept(h,s,204);h2st_response(h,35,5,"204");
    h2st_send(h,0,1,31,"abc",3);s=h2st_next(h,31);
    h2st_check(h2_server_respond(h,s,200,0,"abc",3,0),"active before GOAWAY");
    id=3;
    while id<31 {h2st_word(h,3,id,8);id=id+2;}
    h2st_send(h,7,0,0,"\0\0\0\0\0\0\0\0",8);
    h2st_get(h,37);h2st_reset(h,37,7);
    h2st_check(!h2_server_done(h) && !h2_server_next(h),"shutdown refuses new requests");
    h2st_response(h,31,4,"200");h2st_payload(h,31,1,"abc",3);
    let p=h2st_out(h,7,0,0,8);
    h2st_check(cr_load32be(p)==37 && !cr_load32be(p+4) && !h2_server_done(h)
        && h2st_drain(h) && h2_server_done(h) && !h2_server_failed(h),"graceful GOAWAY after live response");
    h2st_empty(h);h2_server_free(h);
    return 1;
}

fn h2st_flow() {
    let h=h2st_start(16,256000);
    h2st_setting(h,1,0);h2st_setting(h,2,1);h2st_setting(h,2,0);
    h2st_setting(h,3,0);h2st_setting(h,4,5);h2st_setting(h,5,32768);h2st_setting(h,0xcafe,0xffffffff);
    h2st_get(h,1);h2st_get(h,3);
    h2st_check(h2_server_respond(h,h2st_next(h,1),200,0,"abcdefghijkl",12,0)
        && h2_server_respond(h,h2st_next(h,3),200,0,"0123456789",10,0),"queue two limited responses");
    h2st_response(h,1,4,"200");h2st_response(h,3,4,"200");
    h2st_payload(h,1,0,"abcde",5);h2st_payload(h,3,0,"01234",5);h2st_empty(h);
    h2st_setting(h,4,2);h2st_word(h,8,1,3);h2st_empty(h);
    h2st_word(h,8,3,8);h2st_payload(h,3,1,"56789",5);
    h2st_word(h,8,1,0x80000007);h2st_payload(h,1,1,"fghijkl",7);
    h2st_setting(h,4,80000);h2st_get(h,5);
    let i=0;
    while i<80000 {store8(h2st_data+i,i>>4);i=i+1;}
    h2st_check(h2_server_respond(h,h2st_next(h,5),200,0,h2st_data,80000,0),"multi-window response");
    h2st_response(h,5,4,"200");h2st_payload(h,5,0,h2st_data,32768);
    h2st_payload(h,5,0,h2st_data+32768,32745);h2st_empty(h);
    h2st_word(h,8,0,14487);h2st_payload(h,5,1,h2st_data+65513,14487);
    h2st_check(!h2_server_reserved(h),"send budget released");
    h2_server_free(h);

    h=h2st_start(80000,80000);
    let n=h2st_begin("PUT","/big");
    n=h2st_field(n,"expect","100-Continue");n=h2st_field(n,"content-length","00080000");
    h2st_send(h,1,4,1,h2st_block,n);h2st_response(h,1,4,"100");
    h2st_send(h,0,0,1,h2st_data,16000);h2st_send(h,0,0,1,h2st_data+16000,16000);h2st_empty(h);
    h2st_send(h,0,0,1,h2st_data+32000,16000);
    let p=h2_server_output(h);
    h2st_check(h2_server_output_size(h)==26 && h2st_is(p,8,0,0,4)
        && cr_load32be(p+9)==48000 && h2st_is(p+13,8,0,1,4)
        && cr_load32be(p+22)==48000 && h2_server_drain(h,13)
        && !h2_server_feed(h,"x",1) && h2_server_drain(h,13),"both receive credits restored after drain");
    h2st_send(h,0,0,1,h2st_data+48000,16000);h2st_send(h,0,1,1,h2st_data+64000,16000);
    let s=h2st_next(h,1);
    h2st_request(s,"PUT /big HTTP/1.1\r\nHost: Example.org:443\r\nexpect: 100-Continue\r\nContent-Length: 80000\r\n\r\n",h2st_data,80000);
    h2st_check(h2_server_reserved(h)==80000,"multi-window upload at budget");
    h2st_accept(h,s,204);h2st_response(h,1,5,"204");h2st_empty(h);h2_server_free(h);

    h=h2st_start(65536,131072);h2st_post(h,1);h2st_post(h,3);
    store8(h2st_data,255);h2st_send(h,0,8,1,h2st_data,16384);h2st_send(h,0,0,3,h2st_data,16384);
    h2st_check(h2_server_reserved(h)==32512 && cr_load32be(h2st_out(h,8,0,0,4))==32768,
        "padding spends connection credit and no body storage");
    h2st_drain(h);i=0;
    while i<3 {h2st_send(h,0,0,1,h2st_data,16384);i=i+1;}
    h2st_reset(h,1,3);
    h2st_check(cr_load32be(h2st_out(h,8,0,0,4))==49152,"stream error spends connection credit");
    h2st_drain(h);h2st_send(h,0,1,3,0,0);
    h2st_check(h2_server_size(h2st_next(h,3))==16384 && h2_server_reserved(h)==16384,"other upload survives");
    h2_server_free(h);

    h=h2st_start(65536,65536);h2st_post(h,1);i=0;
    while i<3 {h2st_send(h,0,0,1,h2st_data,16384);i=i+1;}
    h2st_check(h2st_in(h,0,1,1,h2st_data,16384)== -1,"connection receive credit exceeded");
    h2st_fatal(h,1,3);

    h=h2st_start(8,8);h2st_post(h,1);h2st_word(h,8,1,0);h2st_reset(h,1,1);
    h2st_post(h,3);h2st_word(h,8,3,0x7fffffff);h2st_reset(h,3,3);
    cr_store32be(h2st_block,0);
    h2st_check(h2st_in(h,8,0,0,h2st_block,4)== -1,"zero connection credit");
    h2st_fatal(h,3,1);
    h=h2st_start(8,8);cr_store32be(h2st_block,0xffffffff);
    h2st_check(h2st_in(h,8,0,0,h2st_block,4)== -1,"overflow connection credit");
    h2st_fatal(h,0,3);
    h=h2st_start(8,8);h2st_post(h,1);h2st_word(h,8,1,1);
    h2st_hex(h2st_block,"00047fffffff");
    h2st_check(h2st_in(h,4,0,0,h2st_block,6)== -1,"SETTINGS window adjustment overflow");
    h2st_fatal(h,1,3);
    return 1;
}
fn h2st_backpressure() {
    let h=h2st_start(8,8);
    h2st_send(h,6,1,0,"ignored!",8);h2st_send(h,0xdd,0xff,27,"ignore",6);
    h2st_send(h,2,0,101,"\0\0\0\0!",5);h2st_get(h,1);h2st_next(h,1);h2st_empty(h);
    let i=0;
    while i<5000 {
        store64(h2st_frame(h2st_wire+i*17,6,128,0,8),i);
        i=i+1;
    }
    let at=0;
    while at<85000 {
        let n=h2_server_feed(h,h2st_wire+at,85000-at);
        h2st_check(n>0 && !(n%17) && n<=69632 && h2_server_output_size(h)==n,"bounded PING burst");
        let p=h2_server_output(h);i=0;
        while i<n {
            h2st_check(h2st_is(p+i,6,1,0,8) && load64(p+i+9)==(at+i)/17,"PING order, flags and opaque data");
            i=i+17;
        }
        at=at+n;
        h2st_check(h2_server_drain(h,7) && !h2_server_feed(h,h2st_wire+at,85000-at)
            && h2_server_output(h)==p+7 && h2_server_drain(h,n-7),"retain suffix over short writes");
    }
    h2st_empty(h);h2_server_free(h);return 1;
}

fn h2st_bad_shape(kind,flags,id,n,code) {
    let h=h2st_start(16,16);
    h2st_frame(h2st_wire,kind,flags,id,n);
    h2st_check(h2_server_feed(h,h2st_wire,8)==8 && h2_server_feed(h,h2st_wire+8,1)== -1,
        "illegal frame rejected on header");
    return h2st_fatal(h,0,code);
}
fn h2st_bad_setting(key,value,code) {
    let h=h2st_start(16,16);
    store8(h2st_block,key>>8);store8(h2st_block+1,key);cr_store32be(h2st_block+2,value);
    h2st_check(h2st_in(h,4,0,0,h2st_block,6)== -1,"invalid settings");
    return h2st_fatal(h,0,code);
}
fn h2st_bad_frames() {
    let h=h2st_fresh(0,0);
    h2st_check(h2_server_feed(h,"PRI * HTTP/2.0\r\n\r\nSM\r\n\r!",24)== -1,"bad magic");h2st_fatal(h,0,1);
    h=h2st_fresh(0,0);h2_server_feed(h,"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n",24);
    h2st_check(h2st_in(h,4,1,0,0,0)== -1,"first SETTINGS cannot be ACK");h2st_fatal(h,0,1);
    h=h2st_fresh(0,0);h2_server_feed(h,"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n",24);
    h2st_check(h2st_in(h,6,0,0,"12345678",8)== -1,"first frame must be SETTINGS");h2st_fatal(h,0,1);
    h=h2st_start(0,0);h2st_check(h2st_in(h,4,1,0,0,0)== -1,"duplicate ACK");h2st_fatal(h,0,1);
    h2st_bad_shape(0,0,0,0,1);h2st_bad_shape(1,0,0,0,1);h2st_bad_shape(2,0,0,5,1);
    h2st_bad_shape(3,0,0,4,1);h2st_bad_shape(4,0,1,0,1);h2st_bad_shape(5,4,1,4,1);
    h2st_bad_shape(6,0,1,8,1);h2st_bad_shape(7,0,1,8,1);h2st_bad_shape(9,4,1,0,1);
    h2st_bad_shape(0,0,1,1,1);h2st_bad_shape(1,4,2,1,1);h2st_bad_shape(3,0,1,4,1);
    h2st_bad_shape(8,0,1,4,1);h2st_bad_shape(8,0,2,4,1);
    h2st_bad_shape(0,8,1,0,6);h2st_bad_shape(1,40,1,5,6);h2st_bad_shape(3,0,1,5,6);
    h2st_bad_shape(4,0,0,5,6);h2st_bad_shape(4,1,0,6,6);h2st_bad_shape(6,0,0,9,6);
    h2st_bad_shape(7,0,0,7,6);h2st_bad_shape(8,0,1,3,6);h2st_bad_shape(8,0,0,5,6);
    h2st_bad_shape(1,0,1,16385,6);h2st_bad_shape(211,0,0,0xffffff,6);
    h2st_bad_setting(2,2,1);h2st_bad_setting(4,0x80000000,3);
    h2st_bad_setting(5,16383,1);h2st_bad_setting(5,0x1000000,1);

    h=h2st_start(0,0);h2st_raw(h,1,1,"828784");
    h2st_check(h2st_in(h,6,0,0,"12345678",8)== -1,"interleaved PING");h2st_fatal(h,0,1);
    h=h2st_start(0,0);h2st_raw(h,1,1,"828784");
    h2st_check(h2st_in(h,9,4,3,0,0)== -1,"wrong continuation id");h2st_fatal(h,0,1);
    h=h2st_start(0,0);h2st_raw(h,1,1,"828784");
    let i=1;
    while i<256 {h2st_send(h,9,0,1,0,0);i=i+1;}
    h2st_check(h2st_in(h,9,4,1,0,0)== -1,"too many continuations");h2st_fatal(h,0,11);
    h=h2st_start(0,0);h2st_send(h,1,0,1,h2st_data,16384);i=1;
    while i<16 {h2st_send(h,9,0,1,h2st_data,16384);i=i+1;}
    h2st_check(h2st_in(h,9,4,1,"x",1)== -1,"encoded block overflow");h2st_fatal(h,0,11);
    h=h2st_start(0,0);store8(h2st_data,128);
    h2st_check(h2st_in(h,1,5,1,h2st_data,1)== -1,"invalid HPACK index");h2st_fatal(h,0,9);
    h=h2st_start(0,0);h2st_get(h,3);
    h2st_check(h2st_in(h,1,5,1,0,0)== -1,"descending request id");h2st_fatal(h,3,1);
    h=h2st_start(0,0);h2st_get(h,1);h2st_send(h,0,1,1,0,0);h2st_reset(h,1,5);
    h2st_post(h,3);h2st_send(h,2,0,3,"x",1);h2st_reset(h,3,6);
    h2st_post(h,5);cr_store32be(h2st_data,0x80000005);h2st_send(h,2,0,5,h2st_data,5);h2st_reset(h,5,1);
    cr_store32be(h2st_data,7);h2st_send(h,1,36,7,h2st_data,5);h2st_reset(h,7,1);
    h2st_post(h,9);store8(h2st_data,2);
    h2st_check(h2st_in(h,0,8,9,h2st_data,2)== -1,"bad DATA padding");h2st_fatal(h,9,1);
    h=h2st_start(0,0);store8(h2st_data,2);
    h2st_check(h2st_in(h,1,40,1,h2st_data,7)== -1,"bad HEADERS padding");h2st_fatal(h,0,1);
    h=h2st_start(0,0);h2st_send(h,7,0,0,"\0\0\0\0\0\0\0\0",8);
    cr_store32be(h2st_data,2);h2st_check(h2st_in(h,7,0,0,h2st_data,8)== -1,"increasing GOAWAY");h2st_fatal(h,0,1);
    return 1;
}
fn h2st_bad_block(h,id,n) {
    h2st_send(h,1,5,id,h2st_block,n);
    h2st_check(!h2_server_next(h),"malformed request not dispatched");
    return h2st_reset(h,id,1);
}
fn h2st_bad_raw(h,id,hex) {return h2st_bad_block(h,id,h2st_hex(h2st_block,hex));}
fn h2st_bad_field(h,id,name,value) {
    let at=h2st_begin("GET","/");
    return h2st_bad_block(h,id,h2st_field(at,name,value));
}
fn h2st_bad_path(h,id,path) {return h2st_bad_block(h,id,h2st_begin("GET",path));}
fn h2st_bad_requests() {
    let h=h2st_start(8,16);
    h2st_bad_raw(h,1,"");h2st_bad_raw(h,3,"828784");h2st_bad_raw(h,5,"82868401026162");
    h2st_bad_raw(h,7,"828701026162");h2st_bad_raw(h,9,"878401026162");h2st_bad_raw(h,11,"828401026162");
    h2st_bad_raw(h,13,"8287840100");h2st_bad_raw(h,15,"8287840103614062");h2st_bad_raw(h,17,"8287840103613a30");
    h2st_bad_raw(h,19,"8287840102616282");h2st_bad_raw(h,21,"8287840102616287");h2st_bad_raw(h,23,"8287840102616284");
    h2st_bad_raw(h,25,"8287840102616201026162");h2st_bad_raw(h,27,"8287840102616288");
    h2st_bad_raw(h,29,"8287010261629084");h2st_bad_raw(h,31,"828784010261620f0d01300f0d0130");
    h2st_bad_raw(h,33,"828784010261620f170261620f17026162");
    h2st_bad_block(h,35,h2st_begin("CONNECT","/"));h2st_bad_block(h,37,h2st_begin("M ET","/"));
    h2st_bad_field(h,39,"host","other");h2st_bad_field(h,41,"te","chunked");
    h2st_bad_field(h,43,"connection","close");h2st_bad_field(h,45,"transfer-encoding","chunked");
    h2st_bad_field(h,47,"upgrade","h2c");h2st_bad_field(h,49,"keep-alive","10");
    h2st_bad_field(h,51,"proxy-connection","close");h2st_bad_field(h,53,"http2-settings","value");
    h2st_bad_field(h,55,":protocol","websocket");h2st_bad_field(h,57,"Uppercase","no");
    h2st_bad_field(h,59,"x"," leading");h2st_bad_field(h,61,"x","end\t");
    h2st_bad_field(h,63,"x","x\r\nother");h2st_bad_field(h,65,"bad name","value");
    h2st_bad_field(h,67,"content-length","-1");h2st_bad_field(h,69,"content-length","1, 1");
    h2st_bad_field(h,71,"content-length","");h2st_bad_field(h,73,"content-length","9223372036854775808");
    h2st_bad_field(h,75,"content-length","1");h2st_bad_field(h,77,"expect","unknown");
    h2st_bad_path(h,79,"");h2st_bad_path(h,81,"*");h2st_bad_path(h,83,"https://other/path");
    h2st_bad_path(h,85,"/p#fragment");h2st_bad_path(h,87,"/p q");h2st_bad_path(h,89,"/a\\b");
    h2st_bad_path(h,91,"/%");h2st_bad_path(h,93,"/%0z");
    let n=h2st_begin("GET","/");
    h2st_bad_block(h,95,h2st_pair(n,"x\0x",3,"v",1));
    n=h2st_begin("GET","/");h2st_bad_block(h,97,h2st_pair(n,"x",1,"a\0b",3));
    n=h2st_begin("GET","/");h2st_bad_block(h,99,h2st_pair(n,":path\0",6,"/",1));
    h2st_raw(h,101,4,"838784010261620f0d0132");h2st_send(h,0,1,101,"a",1);h2st_reset(h,101,1);
    h2st_raw(h,103,4,"838784010261620f0d0132");h2st_send(h,0,0,103,"abc",3);h2st_reset(h,103,1);
    h2st_raw(h,105,4,"838784010261620f0d0132");h2st_raw(h,105,5,"");h2st_reset(h,105,1);
    h2st_post(h,107);h2st_raw(h,107,4,"");h2st_reset(h,107,1);
    h2st_post(h,109);h2st_raw(h,109,5,"84");h2st_reset(h,109,1);
    h2st_post(h,111);h2st_raw(h,111,5,"0f0d0130");h2st_reset(h,111,1);
    h2st_post(h,113);h2st_raw(h,113,5,"0f17026162");h2st_reset(h,113,1);
    h2st_check(!h2_server_next(h) && !h2_server_reserved(h),"all failed streams retired");
    h2st_raw(h,115,5,"838784010261620f0d0130");
    h2st_request(h2st_next(h,115),"POST / HTTP/1.1\r\nHost: ab\r\nContent-Length: 0\r\n\r\n",0,0);
    h2_server_free(h);
    return 1;
}
fn h2st_boundary() {
    let h=h2st_start(8,8);
    // 28 bytes for GET, Host and final blank line. Five for "x: \r\n".
    cr_fill(h2st_data,122,16384);
    let at=h2st_hex(h2st_block,"82878401026162");let n=h2st_pair(at,"x",1,h2st_data,8159);
    h2st_send(h,1,5,1,h2st_block,n);let s=h2st_next(h,1);
    let mark=m_mark();let r=http_request_new();
    h2st_check(h2_server_headers_size(s)==8192 && !load8(h2_server_headers(s)+8192)
        && http_request_parse(r,h2_server_headers(s),8192)==200,"8192 exact header limit");
    m_reset(mark);h2st_accept(h,s,204);h2st_response(h,1,5,"204");
    n=h2st_pair(at,"x",1,h2st_data,8160);h2st_send(h,1,5,3,h2st_block,n);h2st_reset(h,3,11);
    n=h2st_pair(at,"x",1,h2st_data,8159);h2st_send(h,1,4,5,h2st_block,n);
    h2st_send(h,0,1,5,"x",1);h2st_reset(h,5,11);
    n=h2st_pair(at,"x",1,h2st_data,16384);h2st_send(h,1,1,7,h2st_block,16384);
    h2st_send(h,9,4,7,h2st_block+16384,n-16384);h2st_reset(h,7,11);
    h2st_check(!h2_server_reserved(h) && !h2_server_next(h),"header limits release all storage");
    h2_server_free(h);return 1;
}

fn main() {
    h2st_wire=cr_alloc(262144);h2st_block=cr_alloc(262144);
    h2st_data=cr_alloc(262144);h2st_decoder=hpack_new(4096);
    h2st_check(h2st_wire && h2st_block && h2st_data && h2st_decoder,"test allocations");
    h2st_basic();h2st_responses();h2st_budget();h2st_multiplex();
    h2st_flow();h2st_backpressure();h2st_bad_frames();h2st_bad_requests();h2st_boundary();
    hpack_free(h2st_decoder);cr_free(h2st_wire,262144);cr_free(h2st_block,262144);cr_free(h2st_data,262144);
    m_print(1,"HTTP/2 server transcripts passed\n");
    return 0;
}
