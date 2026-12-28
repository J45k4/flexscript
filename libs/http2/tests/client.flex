// Native, socket-free HTTP/2 transcripts. Server frame headers and HPACK
// examples are constructed independently of the client's serializers.
import "../client.flex";

global h2t_wire=0;
global h2t_buf=0;
global h2t_large=0;
global h2t_row=0;
fn h2t_len(p) {
    let n=0;
    while load8(p+n) {n=n+1;}
    return n;
}
fn h2t_check(ok,label) {
    if !ok {
        syscall(1,2,"HTTP/2 test failed: ",20,0,0,0);
        syscall(1,2,label,h2t_len(label),0,0,0);syscall(1,2,"\n",1,0,0,0);
        syscall(60,1,0,0,0,0,0);
    }
    return 0;
}
fn h2t_text(p,z) {return p && crypto_equal(p,z,h2t_len(z)+1);}
fn h2t_hex(p,hex) {
    let n=crypto_unhex(hex,h2t_len(hex),p,262144);
    h2t_check(n>=0,"valid fixture hex");
    return n;
}
fn h2t_frame(p,kind,flags,id,n) {
    store8(p,n>>16);store8(p+1,n>>8);store8(p+2,n);
    store8(p+3,kind);store8(p+4,flags);cr_store32be(p+5,id);
    return p+9;
}
fn h2t_is(p,kind,flags,id,n) {
    return p && (cr_load32be(p)>>8)==n && load8(p+3)==kind
        && load8(p+4)==flags && cr_load32be(p+5)==id;
}
fn h2t_in(h,kind,flags,id,p,n) {
    cr_copy(h2t_frame(h2t_wire,kind,flags,id,n),p,n);
    return h2_feed(h,h2t_wire,n+9);
}
fn h2t_send(h,kind,flags,id,p,n) {
    h2t_check(h2t_in(h,kind,flags,id,p,n)==n+9,"input frame consumed");
    return 1;
}
fn h2t_block(h,id,flags,hex) {
    let n=h2t_hex(h2t_buf,hex);
    return h2t_send(h,1,flags,id,h2t_buf,n);
}
fn h2t_out(h,kind,flags,id,n) {
    let size=h2_output_size(h);
    let p=h2_output(h);
    h2t_check(size==9+n && h2t_is(p,kind,flags,id,n),"single outbound frame");
    return p+9;
}
fn h2t_drain(h) {
    let n=h2_output_size(h);
    h2t_check(n>0 && h2_drain(h,n),"drain complete output");
    return n;
}
fn h2t_empty(h) {
    h2t_check(!h2_output_size(h) && !h2_output(h),"no pending output");
    return 1;
}
fn h2t_new() {
    let h=h2_new();
    h2t_check(h && !h2_failed(h) && !h2_error(h),"new connection");
    let p=h2_output(h);
    h2t_check(p && h2_output_size(h)==69 && crypto_equal(p,"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n",24),"client preface");
    let n=h2t_hex(h2t_buf,"00002404000000000000010000100000020000000000030000000000040000ffff000500004000000600010000");
    h2t_check(n==45 && crypto_equal(p+24,h2t_buf,n),"all six client settings");
    h2t_check(!h2_drain(h,70) && !h2_drain(h,-1) && h2_drain(h,1) && h2_output(h)==p+1
        && h2_output_size(h)==68 && h2_drain(h,68),"partial preface and invalid counts");
    return h;
}
fn h2t_start(h) {
    let n=h2t_hex(h2t_wire,"000000040000000000000000040100000000");
    let i=0;
    while i<n {
        h2t_check(h2_feed(h,h2t_wire+i,1)==1,"bytewise server preface");
        i=i+1;
    }
    h2t_check(h2_settings_acked(h),"SETTINGS acknowledgment");
    h2t_out(h,4,1,0,0);h2t_drain(h);
    return 1;
}
fn h2t_get(h,method,id,limit) {
    h2t_check(h2_request(h,method,"example.org","/",0,0,0,0,limit)==id,"GET or HEAD stream");
    let n=h2_output_size(h);
    h2t_check(n>9 && h2t_is(h2_output(h),1,5,id,n-9),"request HEADERS");
    h2t_drain(h);
    return id;
}
fn h2t_begin(limit) {
    let h=h2t_new();
    h2t_get(h,"GET",1,limit);h2t_start(h);
    return h;
}
fn h2t_stream_fail(h,id,code) {
    h2t_check(h2_done(h,id)== -1 && h2_stream_error(h,id)==code && !h2_failed(h),"stream error isolation");
    let p=h2t_out(h,3,0,id,4);
    h2t_check(cr_load32be(p)==code,"RST_STREAM code");
    h2t_drain(h);
    return 1;
}
fn h2t_fatal(h,code) {
    h2t_check(h2_failed(h) && h2_error(h)==code && h2_feed(h,0,0)== -1,"sticky connection error");
    let p=h2t_out(h,7,0,0,8);
    h2t_check(!cr_load32be(p) && cr_load32be(p+4)==code,"GOAWAY reason and last server stream");
    h2t_drain(h);h2t_empty(h);
    return h2_free(h);
}
fn h2t_row_set(p,name,nn,value,vn) {
    store64(p,name);store64(p+8,nn);store64(p+16,value);store64(p+24,vn);
    return p;
}
fn h2t_pair(p,name,value) {return h2t_row_set(p,name,h2t_len(name),value,h2t_len(value));}
fn h2t_field(d,i,name,value) {
    h2t_check(h2t_text(hpack_name(d,i),name) && h2t_text(hpack_value(d,i),value),"request field bytes");
    return 1;
}

fn h2t_bad_field(h,name,value) {
    h2t_pair(h2t_row,name,value);
    h2t_check(!h2_request(h,"GET","example.org","/",h2t_row,1,0,0,0),"reject illegal request field");
    return 0;
}
fn h2t_requests() {
    let h=h2t_new();
    h2t_check(!h2_request(h,"CONNECT","example.org","/",0,0,0,0,0)
        && !h2_request(h,"G ET","example.org","/",0,0,0,0,0)
        && !h2_request(h,"GET","a@b","/",0,0,0,0,0)
        && !h2_request(h,"GET","[:::]","/",0,0,0,0,0)
        && !h2_request(h,"GET","localhost:65536","/",0,0,0,0,0)
        && !h2_request(h,"GET","localhost","*",0,0,0,0,0)
        && !h2_request(h,"GET","localhost","/#fragment",0,0,0,0,0)
        && !h2_request(h,"GET","localhost","/a\rb",0,0,0,0,0)
        && !h2_request(h,"GET","localhost","relative",0,0,0,0,0),"invalid method, authority and path");
    h2t_check(!h2_request(h,"GET","localhost","/",0,0,0,0,-1)
        && !h2_request(h,"GET","localhost","/",0,0,0,0,67108865)
        && !h2_request(h,"POST","localhost","/",0,0,0,1,0)
        && !h2_request(h,"POST","localhost","/",0,0,"",67108865,0)
        && !h2_request(h,"GET","localhost","/",0,1,0,0,0)
        && !h2_request(h,"GET","localhost","/",h2t_row,257,0,0,0),"invalid spans and limits");
    h2t_bad_field(h,":status","200");h2t_bad_field(h,"Host","x");
    h2t_bad_field(h,"Content-Length","1");h2t_bad_field(h,"connection","close");
    h2t_bad_field(h,"Proxy-Connection","keep-alive");h2t_bad_field(h,"Transfer-Encoding","chunked");
    h2t_bad_field(h,"keep-alive","timeout=5");h2t_bad_field(h,"Upgrade","h2c");
    h2t_bad_field(h,"TE","gzip");h2t_bad_field(h,"bad name","x");
    h2t_bad_field(h,"x"," leading");h2t_bad_field(h,"x","trailing\t");h2t_bad_field(h,"x","a\r\nb");
    h2t_row_set(h2t_row,"a\0b",3,"v",1);
    h2t_check(!h2_request(h,"GET","localhost","/",h2t_row,1,0,0,0),"embedded request name NUL");
    h2t_row_set(h2t_row,"x",1,"a\0b",3);
    h2t_check(!h2_request(h,"GET","localhost","/",h2t_row,1,0,0,0),"embedded request value NUL");
    h2t_row_set(h2t_row,"x",1,"a",0x7fffffffffffffff);
    h2t_check(!h2_request(h,"GET","localhost","/",h2t_row,1,0,0,0),"request field length overflow");
    h2t_empty(h);
    h2t_pair(h2t_row,"Accept-Encoding","identity");
    h2t_pair(h2t_row+32,"tE","Trailers");
    h2t_row_set(h2t_row+64,"X-Test?",6,"a\tb?",3);
    h2t_check(h2_request(h,"GET","[::1]:443","/abc?q=1",h2t_row,3,"",0,0)==1,"mixed case and explicit empty body");
    h2t_check(!h2_pending_size(h),"checking pending controls does not open a stream");
    let d=hpack_new(4096);
    let size=h2_output_size(h);let p=h2_output(h);
    h2t_check(h2t_is(p,1,5,1,size-9) && hpack_decode(d,p+9,size-9) && hpack_count(d)==8,"decode request block");
    h2t_field(d,0,":method","GET");h2t_field(d,1,":scheme","https");
    h2t_field(d,2,":authority","[::1]:443");h2t_field(d,3,":path","/abc?q=1");
    h2t_field(d,4,"accept-encoding","identity");h2t_field(d,5,"te","Trailers");
    h2t_field(d,6,"x-test","a\tb");h2t_field(d,7,"content-length","0");
    h2t_check(!h2_release(h,1) && h2_drain(h,7) && h2_pending_size(h)==size-7 && h2_output(h)==p+7
        && !h2_feed(h,"x",1) && h2_drain(h,size-7),"partial request lock");
    h2t_check(h2_request(h,"OPTIONS","127.0.0.1:8080","*",0,0,0,0,0)==3,"asterisk target");
    h2t_drain(h);h2t_empty(h);
    hpack_free(d);h2_free(h);
    return 1;
}

fn h2t_response() {
    let h=h2t_begin(6);h2t_get(h,"GET",3,6);
    // Informational fields are temporary and do not become final fields.
    h2t_block(h,1,4,"08033130330001780179");
    h2t_block(h,1,4,"0803313030");
    h2t_check(h2_informational_count(h,1)==2 && h2_informational_status(h,1)==100
        && !h2_status(h,1) && !h2_header_count(h,1) && !h2_header(h,1,"x"),"100 and 103");
    // PADDED | PRIORITY. The priority depends on stream 3. Split an
    // incremental-indexing literal in the middle of its name.
    let n=h2t_hex(h2t_buf,"0280000003ff884006782d0000");
    h2t_send(h,1,40,0x80000001,h2t_buf,n);
    h2t_check(!h2_status(h,1),"wait for all CONTINUATION frames");
    h2t_send(h,9,0,1,0,0);
    n=h2t_hex(h2t_buf,"74657374036f6e650f0d01360006782d746573740374776f");
    // Ignore unknown flags, including END_STREAM on CONTINUATION.
    cr_copy(h2t_frame(h2t_wire,9,45,1,n),h2t_buf,n);
    let i=0;
    while i<n+9 {
        h2t_check(h2_feed(h,h2t_wire+i,1)==1,"bytewise continuation");
        i=i+1;
    }
    h2t_check(h2_status(h,1)==200 && !h2_done(h,1) && h2_header_count(h,1)==3
        && h2t_text(h2_header_name(h,1,0),"x-test") && h2t_text(h2_header(h,1,"X-Test"),"one")
        && h2t_text(h2_header(h,1,"content-LENGTH"),"6") && h2t_text(h2_header_value(h,1,2),"two")
        && !h2_header(h,1,":status") && !h2_header_name(h,1,-1) && !h2_header_value(h,1,3),"final fields and lookup");
    let saved=h2_header(h,1,"x-test");
    h2t_block(h,3,5,"88be");
    h2t_check(h2_done(h,3)==1 && h2_status(h,3)==200 && h2t_text(h2_header(h,3,"x-test"),"one")
        && h2t_text(saved,"one"),"dynamic index and stable response storage across streams");
    h2t_send(h,0,8,1,"\0abc",4);
    n=h2t_hex(h2t_buf,"020064650102");
    h2t_send(h,0,8,1,h2t_buf,n);
    h2t_check(h2_size(h,1)==6 && crypto_equal(h2_data(h,1),"abc\0de\0",7)
        && !h2_done(h,1),"unpadded binary body and separate terminator");
    h2t_block(h,1,1,"000178");
    n=h2t_hex(h2t_buf,"03656e64");
    h2t_send(h,9,4,1,h2t_buf,n);
    h2t_check(h2_done(h,1)==1 && h2_trailer_count(h,1)==1 && h2t_text(h2_trailer_name(h,1,0),"x")
        && h2t_text(h2_trailer(h,1,"X"),"end") && h2t_text(h2_trailer_value(h,1,0),"end")
        && !h2_header(h,1,"x") && h2t_text(saved,"one"),"END_STREAM belongs to first HEADERS");
    h2t_send(h,3,0,1,"\0\0\0\0",4);
    h2t_check(h2_done(h,1)==1 && h2_release(h,1) && !h2_release(h,1)
        && !h2_data(h,1) && !h2_size(h,1) && h2_done(h,1)== -1 && h2_done(h,3)==1,"late NO_ERROR and release");
    h2t_empty(h);h2_free(h);return 1;
}

fn h2t_ping() {
    let h=h2t_begin(0);
    h2t_send(h,99,255,42,"extension",9);
    h2t_send(h,2,0,9,"\0\0\0\0x",5);
    h2t_empty(h);
    h2t_check(h2_ping(h,"ab\0cdefg") && !h2_ping(h,"second!!") && h2_ping_pending(h),"one outstanding PING");
    h2t_check(crypto_equal(h2t_out(h,6,0,0,8),"ab\0cdefg",8),"PING opaque bytes");h2t_drain(h);
    h2t_send(h,6,1,0,"bad pong",8);
    h2t_check(h2_ping_pending(h),"unmatched PING ACK");h2t_empty(h);
    h2t_send(h,6,1,0,"ab\0cdefg",8);
    h2t_check(!h2_ping_pending(h),"matched PING ACK");h2t_empty(h);
    h2t_send(h,6,128,0,"12345678",8);
    h2t_check(crypto_equal(h2t_out(h,6,1,0,8),"12345678",8),"PING echo");h2t_drain(h);
    // Large input forces control output backpressure. Every distinct
    // opaque suffix is delivered exactly once, despite partial writes.
    let i=0;
    while i<5000 {
        store64(h2t_frame(h2t_wire+17*i,6,0,0,8),i);
        i=i+1;
    }
    let accepted=h2_feed(h,h2t_wire,85000);
    h2t_check(accepted>0 && accepted<85000 && !(accepted%17)
        && !h2_feed(h,h2t_wire+accepted,85000-accepted),"control output backpressure");
    let p=h2_output(h);i=0;
    while i<accepted {
        h2t_check(h2t_is(p+i,6,1,0,8) && load64(p+i+9)==i/17,"queued PING order");
        i=i+17;
    }
    h2t_check(h2_drain(h,5) && h2_output_size(h)==accepted-5 && h2_drain(h,accepted-5),"partial control drain");
    h2t_check(h2_feed(h,h2t_wire+accepted,85000-accepted)==85000-accepted,"retry untouched suffix");
    p=h2_output(h);
    while i<85000 {
        h2t_check(h2t_is(p,6,1,0,8) && load64(p+9)==i/17,"retried PING order");
        p=p+17;i=i+17;
    }
    h2t_drain(h);h2t_empty(h);h2_free(h);return 1;
}

fn h2t_setting(h,key,value) {
    store8(h2t_buf,key>>8);store8(h2t_buf+1,key);cr_store32be(h2t_buf+2,value);
    h2t_send(h,4,0,0,h2t_buf,6);h2t_out(h,4,1,0,0);h2t_drain(h);
    return 1;
}
fn h2t_credit(h,id,value) {
    cr_store32be(h2t_buf,value);
    return h2t_send(h,8,0,id,h2t_buf,4);
}
fn h2t_data(h,id,ptr,n,flags) {
    let p=h2t_out(h,0,flags,id,n);
    h2t_check(crypto_equal(p,ptr,n),"outgoing DATA exact bytes");
    h2t_drain(h);
    return 1;
}
fn h2t_upload() {
    let h=h2t_new();h2t_start(h);
    h2t_setting(h,1,0);h2t_setting(h,2,0);h2t_setting(h,3,2);h2t_setting(h,4,5);
    h2t_setting(h,5,32768);h2t_setting(h,6,65536);h2t_setting(h,0xcafe,0xffffffff);
    h2t_check(h2_request(h,"POST","example.org","/a",0,0,"abcdefghijkl",12,0)==1
        && h2_request(h,"PUT","example.org","/b",0,0,"0123456789",10,0)==3
        && !h2_request(h,"GET","example.org","/",0,0,0,0,0),"peer concurrent-stream limit");
    let d=hpack_new(4096);
    let p=h2_output(h);let n=h2_output_size(h)-9;
    h2t_check(h2t_is(p,1,4,1,n) && hpack_decode(d,p+9,n),"POST HEADERS before DATA");
    h2t_field(d,4,"content-length","12");h2t_drain(h);
    p=h2_output(h);n=h2_output_size(h)-9;
    h2t_check(h2t_is(p,1,4,3,n) && hpack_decode(d,p+9,n),"second POST before upload rotation");
    h2t_field(d,4,"content-length","10");h2t_drain(h);hpack_free(d);
    h2t_data(h,1,"abcde",5,0);h2t_data(h,3,"01234",5,0);h2t_empty(h);
    // Both stream windows are now -3. Zero credit is still blocked.
    h2t_setting(h,4,2);h2t_credit(h,1,3);h2t_empty(h);
    h2t_credit(h,1,0x80000007);h2t_data(h,1,"fghijkl",7,1);
    h2t_credit(h,3,8);h2t_data(h,3,"56789",5,1);
    h2t_block(h,3,5,"88");h2t_block(h,1,5,"89");
    h2t_check(h2_status(h,1)==204 && h2_done(h,3)==1,"reverse response order");
    h2t_setting(h,4,0);
    h2t_check(h2_request(h,"PUT","example.org","/c",0,0,"data",4,0)==5,"zero-window request");
    h2t_drain(h);h2t_empty(h);h2t_block(h,5,5,"0803343133");
    h2t_check(h2_done(h,5)==1 && h2_status(h,5)==413 && h2_pending_size(h)==13 && !cr_load32be(h2t_out(h,3,0,5,4)),
        "early final response closes blocked upload");
    h2t_drain(h);h2t_empty(h);
    h2t_setting(h,6,50);
    h2t_check(!h2_request(h,"GET","example.org","/",0,0,0,0,0),"peer header-list limit includes pseudo-fields");
    h2_free(h);

    h=h2t_new();h2t_start(h);
    let i=0;
    while i<80000 {store8(h2t_large+i,i);i=i+1;}
    h2t_check(h2_request(h,"POST","example.org","/big",0,0,h2t_large,80000,0)==1,"large upload");
    h2t_drain(h);
    h2t_data(h,1,h2t_large,16384,0);h2t_data(h,1,h2t_large+16384,16384,0);
    h2t_data(h,1,h2t_large+32768,16384,0);h2t_data(h,1,h2t_large+49152,16383,0);
    h2t_empty(h);h2t_credit(h,1,14465);h2t_empty(h);
    h2t_credit(h,0,14465);h2t_data(h,1,h2t_large+65535,14465,1);
    h2t_empty(h);h2_free(h);return 1;
}

fn h2t_long_request() {
    let h=h2t_new();h2t_start(h);
    cr_fill(h2t_large,97,50000);
    h2t_row_set(h2t_row,"X-Long",6,h2t_large,50000);
    h2t_check(h2_request(h,"GET","example.org","/",h2t_row,1,0,0,0)==1,"long request");
    let p=h2_output(h);let total=h2_output_size(h);let off=0;let at=0;
    while off<total {
        let n=cr_load32be(p+off)>>8;
        let kind=9;let flags=0;
        if !off {kind=1;flags=1;}
        if off+9+n==total {flags=4;}
        h2t_check(n>0 && n<=16384 && off+9+n<=total && h2t_is(p+off,kind,flags,1,n),"outbound CONTINUATION sequence");
        cr_copy(h2t_buf+at,p+off+9,n);off=off+9+n;at=at+n;
    }
    let d=hpack_new(4096);
    h2t_check(total==at+36 && hpack_decode(d,h2t_buf,at) && hpack_value_size(d,4)==50000
        && crypto_equal(hpack_value(d,4),h2t_large,50000),"four request fragments decode as one block");
    hpack_free(d);
    h2t_check(h2_drain(h,16390) && h2_cancel(h,1) && h2_drain(h,total-16390),"cancel mid-CONTINUATION");
    h2t_stream_fail(h,1,8);h2t_empty(h);h2_free(h);return 1;
}

fn h2t_receive_windows() {
    let h=h2t_begin(70000);h2t_block(h,1,4,"880f0d053730303030");
    let i=0;
    while i<70000 {store8(h2t_large+i,i>>2);i=i+1;}
    h2t_send(h,0,0,1,h2t_large,16000);h2t_send(h,0,0,1,h2t_large+16000,16000);
    h2t_empty(h);
    h2t_send(h,0,0,1,h2t_large+32000,16000);
    let p=h2_output(h);
    h2t_check(h2_output_size(h)==26 && h2t_is(p,8,0,0,4) && cr_load32be(p+9)==48000
        && h2t_is(p+13,8,0,1,4) && cr_load32be(p+22)==48000,"both advertised windows restored");
    h2t_check(h2_drain(h,13) && !h2_feed(h,"x",1) && h2_drain(h,13),"credit locks until fully drained");
    h2t_send(h,0,0,1,h2t_large+48000,11000);h2t_send(h,0,1,1,h2t_large+59000,11000);
    h2t_check(h2_done(h,1)==1 && h2_size(h,1)==70000 && crypto_equal(h2_data(h,1),h2t_large,70000)
        && !load8(h2_data(h,1)+70000),"multi-window binary response");
    h2t_empty(h);h2_free(h);

    h=h2t_begin(32512);h2t_block(h,1,4,"88");
    store8(h2t_large,255);h2t_send(h,0,8,1,h2t_large,16384);h2t_send(h,0,0,1,h2t_large,16384);
    p=h2_output(h);
    h2t_check(h2_size(h,1)==32512 && h2_output_size(h)==26 && cr_load32be(p+9)==32768
        && cr_load32be(p+22)==32768,"padding spends credit but not body budget");
    h2t_drain(h);h2t_send(h,0,1,1,0,0);h2t_check(h2_done(h,1)==1,"empty END_STREAM");h2_free(h);

    h=h2t_begin(65536);h2t_block(h,1,4,"88");i=0;
    while i<3 {h2t_send(h,0,0,1,h2t_large,16384);i=i+1;}
    h2t_check(h2t_in(h,0,1,1,h2t_large,16384)== -1,"exceeded connection receive credit");
    h2t_fatal(h,3);

    h=h2t_begin(65536);h2t_get(h,"GET",3,16384);h2t_block(h,1,4,"88");h2t_block(h,3,4,"88");
    h2t_send(h,0,0,1,h2t_large,16384);h2t_send(h,0,0,3,h2t_large,16384);
    h2t_check(cr_load32be(h2t_out(h,8,0,0,4))==32768,"only connection crossed refill threshold");
    h2t_drain(h);i=0;
    while i<3 {h2t_send(h,0,0,1,h2t_large,16384);i=i+1;}
    h2t_stream_fail(h,1,3);
    h2t_check(cr_load32be(h2t_out(h,8,0,0,4))==49152,"stream violation still debits connection");
    h2t_drain(h);h2t_send(h,0,1,3,0,0);
    h2t_check(h2_done(h,3)==1,"other stream survives receive violation");
    h2_free(h);return 1;
}

// A bad frame header is enough to reject an illegal shape. Supplying
// no payload checks that the receiver never waits for the claimed size.
fn h2t_bad_shape(kind,flags,id,n,code) {
    let h=h2t_begin(0);
    h2t_frame(h2t_wire,kind,flags,id,n);
    h2t_check(h2_feed(h,h2t_wire,8)==8 && h2_feed(h,h2t_wire+8,1)== -1,"reject invalid frame header");
    return h2t_fatal(h,code);
}
fn h2t_bad_settings(key,value,code) {
    let h=h2t_begin(0);
    store8(h2t_buf,key>>8);store8(h2t_buf+1,key);cr_store32be(h2t_buf+2,value);
    h2t_check(h2t_in(h,4,0,0,h2t_buf,6)== -1,"invalid settings value");
    return h2t_fatal(h,code);
}
fn h2t_bad_frames() {
    let h=h2t_new();
    h2t_check(h2t_in(h,6,0,0,"12345678",8)== -1,"server SETTINGS must be first");h2t_fatal(h,1);
    h=h2t_new();
    h2t_check(h2t_in(h,4,1,0,0,0)== -1,"server preface cannot be ACK");h2t_fatal(h,1);
    h2t_bad_shape(0,0,0,0,1);h2t_bad_shape(1,0,0,0,1);h2t_bad_shape(2,0,0,5,1);
    h2t_bad_shape(3,0,0,4,1);h2t_bad_shape(4,0,1,0,1);h2t_bad_shape(5,4,1,4,1);
    h2t_bad_shape(6,0,1,8,1);h2t_bad_shape(7,0,1,8,1);h2t_bad_shape(9,4,1,0,1);
    h2t_bad_shape(0,0,3,1,1);h2t_bad_shape(1,4,2,1,1);h2t_bad_shape(1,4,3,1,1);
    h2t_bad_shape(3,0,3,4,1);h2t_bad_shape(8,0,2,4,1);h2t_bad_shape(8,0,3,4,1);
    h2t_bad_shape(0,8,1,0,6);h2t_bad_shape(1,40,1,5,6);h2t_bad_shape(3,0,1,5,6);
    h2t_bad_shape(4,0,0,5,6);h2t_bad_shape(4,1,0,6,6);h2t_bad_shape(6,0,0,9,6);
    h2t_bad_shape(7,0,0,7,6);h2t_bad_shape(8,0,1,3,6);h2t_bad_shape(8,0,0,5,6);
    h2t_bad_shape(0,0,1,16385,6);h2t_bad_shape(99,0,0,0xffffff,6);
    h2t_bad_settings(2,1,1);h2t_bad_settings(2,2,1);h2t_bad_settings(4,0x80000000,3);
    h2t_bad_settings(5,16383,1);h2t_bad_settings(5,0x1000000,1);
    h=h2t_begin(0);
    h2t_check(h2t_in(h,4,1,0,0,0)== -1,"unsolicited second SETTINGS ACK");h2t_fatal(h,1);
    h=h2t_begin(0);
    h2t_send(h,2,0,1,"1234",4);h2t_stream_fail(h,1,6);h2_free(h);
    h=h2t_begin(0);
    h2t_block(h,1,0,"88");
    h2t_check(h2t_in(h,6,0,0,"12345678",8)== -1,"PING inside field block");h2t_fatal(h,1);
    h=h2t_begin(0);
    h2t_block(h,1,0,"88");
    h2t_check(h2t_in(h,9,4,3,0,0)== -1,"wrong continuation stream");h2t_fatal(h,1);
    h=h2t_begin(0);
    h2t_block(h,1,0,"88");
    h2t_check(h2t_in(h,55,0,0,0,0)== -1,"extension interleaved with continuation");h2t_fatal(h,1);
    h=h2t_begin(0);
    store8(h2t_buf,1);
    h2t_check(h2t_in(h,0,8,1,h2t_buf,1)== -1,"invalid DATA padding");h2t_fatal(h,1);
    h=h2t_begin(0);store8(h2t_buf,1);
    h2t_check(h2t_in(h,1,44,1,h2t_buf,6)== -1,"padding overlaps priority prefix");h2t_fatal(h,1);
    h=h2t_begin(0);store8(h2t_buf,128);
    h2t_check(h2t_in(h,1,4,1,h2t_buf,1)== -1,"HPACK index zero");h2t_fatal(h,9);
    h=h2t_begin(0);
    h2t_block(h,1,0,"88");
    let i=1;
    while i<256 {h2t_send(h,9,0,1,0,0);i=i+1;}
    h2t_check(h2t_in(h,9,4,1,0,0)== -1,"bounded empty continuation chain");h2t_fatal(h,11);
    h=h2t_begin(0);
    h2t_send(h,1,0,1,h2t_large,16384);i=1;
    while i<16 {h2t_send(h,9,0,1,h2t_large,16384);i=i+1;}
    h2t_check(h2t_in(h,9,4,1,"a",1)== -1,"bounded compressed block");h2t_fatal(h,11);
    return 1;
}

fn h2t_bad_window() {
    let h=h2t_begin(0);
    h2t_credit(h,1,0x80000000);h2t_stream_fail(h,1,1);h2_free(h);
    h=h2t_begin(0);
    h2t_credit(h,1,0x7fffffff);h2t_stream_fail(h,1,3);h2_free(h);
    h=h2t_begin(0);cr_store32be(h2t_buf,0);
    h2t_check(h2t_in(h,8,0,0,h2t_buf,4)== -1,"connection WINDOW_UPDATE zero");h2t_fatal(h,1);
    h=h2t_begin(0);cr_store32be(h2t_buf,0xffffffff);
    h2t_check(h2t_in(h,8,0,0,h2t_buf,4)== -1,"connection WINDOW_UPDATE overflow");h2t_fatal(h,3);
    h=h2t_begin(0);
    h2t_credit(h,1,0x7fff0000);
    let n=h2t_hex(h2t_buf,"00040001000000040000ffff");
    h2t_check(h2t_in(h,4,0,0,h2t_buf,n)== -1,"intermediate SETTINGS resize overflows before later entry");
    h2t_fatal(h,3);
    return 1;
}

fn h2t_lifecycle() {
    let h=h2t_begin(0);h2t_get(h,"GET",3,0);
    h2t_check(h2_cancel(h,1) && !h2_cancel(h,1),"one local reset");
    h2t_stream_fail(h,1,8);
    // Both late blocks and DATA for a locally reset stream still affect
    // the connection. The next live stream reuses the dynamic entry.
    h2t_block(h,1,4,"884001780179");
    h2t_send(h,0,0,1,h2t_large,16384);
    h2t_check(h2_release(h,1),"release cancelled stream");
    h2t_send(h,0,1,1,h2t_large,16384);
    h2t_check(cr_load32be(h2t_out(h,8,0,0,4))==32768,"late DATA restores connection credit");
    h2t_drain(h);
    h2t_block(h,3,5,"88be");
    h2t_check(h2_done(h,3)==1 && h2t_text(h2_header(h,3,"x"),"y"),"late header block updated HPACK");
    h2t_credit(h,3,1);h2t_empty(h);
    h2t_check(h2t_in(h,0,1,3,0,0)== -1,"DATA after peer END_STREAM");
    h2t_fatal(h,5);

    h=h2t_begin(0);h2t_get(h,"GET",3,0);h2t_get(h,"GET",5,0);
    cr_store32be(h2t_buf,0x12345678);h2t_send(h,3,0,3,h2t_buf,4);
    h2t_check(h2_done(h,3)== -1 && h2_stream_error(h,3)==0x12345678,"peer reset reason retained");
    h2t_empty(h);
    h2t_check(h2_request(h,"GET","example.org","/",0,0,0,0,0)==7,"queued before GOAWAY");
    cr_store32be(h2t_buf,0xffffffff);cr_store32be(h2t_buf+4,0);
    h2t_send(h,7,0,0,h2t_buf,8);
    h2t_check(h2_goaway(h) && h2_last_stream(h)==0x7fffffff && !h2_goaway_error(h)
        && !h2_request(h,"GET","example.org","/",0,0,0,0,0)
        && h2_done(h,7)== -1 && h2_stream_error(h,7)==7 && !h2_done(h,5),"graceful GOAWAY stops new streams");
    cr_store32be(h2t_buf,1);cr_store32be(h2t_buf+4,2);
    h2t_send(h,7,0,0,h2t_buf,10);
    h2t_check(h2_last_stream(h)==1 && h2_goaway_error(h)==2 && h2_done(h,5)== -1
        && h2_stream_error(h,5)==7 && !h2_done(h,1),"decreasing GOAWAY last id");
    h2t_block(h,1,5,"88");h2t_check(h2_done(h,1)==1,"included stream completed");
    cr_store32be(h2t_buf,3);
    h2t_check(h2t_in(h,7,0,0,h2t_buf,8)== -1,"GOAWAY cannot increase last id");h2t_fatal(h,1);

    h=h2t_new();h2t_start(h);
    let i=0;
    while i<16 {
        h2t_check(h2_request(h,"GET","example.org","/",0,0,0,0,0)==2*i+1,"allocate all stream slots");
        i=i+1;
    }
    h2t_check(!h2_request(h,"GET","example.org","/",0,0,0,0,0) && h2_cancel(h,1) && h2_release(h,1)
        && h2_request(h,"GET","example.org","/",0,0,0,0,0)==33,"slot reuse preserves monotonic ids");
    h2t_setting(h,3,1);
    i=3;
    while i<=33 {
        let n=h2_output_size(h);
        h2t_check(h2t_is(h2_output(h),1,5,i,n-9),"queued openings sorted by stream id");
        h2t_drain(h);h2t_empty(h);h2t_block(h,i,5,"88");i=i+2;
    }
    h2t_check(h2_shutdown(h) && !h2_shutdown(h) && !h2_request(h,"GET","example.org","/",0,0,0,0,0),
        "local shutdown blocks new requests");
    h2t_check(!load64(h2t_out(h,7,0,0,8)),"client GOAWAY last id zero");
    h2t_drain(h);h2t_empty(h);h2_free(h);
    h=h2t_begin(0);
    h2t_check(h2_request(h,"POST","example.org","/",0,0,"body",4,0)==3
        && h2_shutdown(h) && !h2_done(h,1) && h2_done(h,3)== -1 && h2_stream_error(h,3)==7,
        "local shutdown immediately releases the queued upload");
    h2t_drain(h);h2t_empty(h);h2t_block(h,1,5,"88");
    h2t_check(h2_done(h,1)==1,"local shutdown permits open requests to finish");
    h2_free(h);return 1;
}

fn h2t_reject(hex,flags,limit,code) {
    let h=h2t_begin(limit);
    h2t_block(h,1,flags,hex);h2t_stream_fail(h,1,code);
    h2t_check(!h2_header_count(h,1) && !h2_status(h,1),"no partial fields on malformed response");
    return h2_free(h);
}
fn h2t_reject_field(name,nn,value,vn) {
    let h=h2t_begin(0);
    store8(h2t_buf,136);
    let n=hpack_encode_field(h2t_buf+1,65536,name,nn,value,vn,0);
    h2t_check(n>0,"malformed field fixture");
    h2t_send(h,1,4,1,h2t_buf,n+1);
    h2t_stream_fail(h,1,1);
    return h2_free(h);
}
fn h2t_bad_messages() {
    h2t_reject("",5,0,1);                      // missing :status
    h2t_reject("82",5,0,1);                    // request pseudo-field
    h2t_reject("8888",5,0,1);                  // duplicate :status
    h2t_reject("88000178017988",5,0,1);        // pseudo after regular
    h2t_reject("08023130",5,0,1);
    h2t_reject("0803303939",5,0,1);
    h2t_reject("0803313031",4,0,1);            // 101 is not used in h2
    h2t_reject("0803363030",5,0,1);
    h2t_reject("0803326130",5,0,1);
    h2t_reject("0803313033",5,0,1);            // informational END_STREAM
    h2t_reject("08033130330f0d0130",4,0,1);    // interim length
    h2t_reject("890f0d0130",5,0,1);            // 204 must omit Content-Length
    h2t_reject("08033230350f0d0131",5,0,1);    // 205 has no content
    h2t_reject("880f0d01300f0d0130",5,0,1);    // multiple lengths
    h2t_reject("880f0d0131",5,1,1);            // short at HEADERS
    h2t_reject("880f0d0131",4,0,8);            // over declared budget
    h2t_reject_field("X",1,"v",1);h2t_reject_field("",0,"v",1);
    h2t_reject_field("a:b",3,"v",1);h2t_reject_field("a\0b",3,"v",1);
    h2t_reject_field("x",1,"a\0b",3);h2t_reject_field("x",1,"a\nb",3);
    h2t_reject_field("x",1,"a\rb",3);h2t_reject_field("x",1,"\ta",2);
    h2t_reject_field("x",1,"a ",2);h2t_reject_field("x",1,"\t",1);
    h2t_reject_field("connection",10,"close",5);h2t_reject_field("keep-alive",10,"",0);
    h2t_reject_field("proxy-connection",16,"keep-alive",10);
    h2t_reject_field("transfer-encoding",17,"chunked",7);h2t_reject_field("te",2,"trailers",8);
    h2t_reject_field("upgrade",7,"h2c",3);
    h2t_reject_field("content-length",14,"",0);h2t_reject_field("content-length",14,"+1",2);
    h2t_reject_field("content-length",14,"1,1",3);
    h2t_reject_field("content-length",14,"9223372036854775808",19);
    let h=h2t_begin(8);
    h2t_send(h,0,1,1,"abc",3);h2t_stream_fail(h,1,1);h2_free(h);
    h=h2t_begin(8);h2t_block(h,1,4,"0803313030");
    h2t_send(h,0,0,1,0,0);h2t_stream_fail(h,1,1);h2_free(h);
    h=h2t_begin(8);h2t_block(h,1,4,"880f0d0134");
    h2t_send(h,0,1,1,"abc",3);h2t_stream_fail(h,1,1);h2_free(h);
    h=h2t_begin(8);h2t_block(h,1,4,"880f0d0132");
    h2t_send(h,0,0,1,"abc",3);h2t_stream_fail(h,1,1);h2_free(h);
    h=h2t_begin(3);h2t_block(h,1,4,"88");h2t_send(h,0,0,1,"abc",3);
    h2t_send(h,0,1,1,"x",1);h2t_stream_fail(h,1,8);
    h2t_check(h2_size(h,1)==3 && h2t_text(h2_data(h,1),"abc"),"over-limit frame cannot append");h2_free(h);
    h=h2t_begin(8);h2t_block(h,1,4,"88");h2t_block(h,1,4,"0001780179");
    h2t_stream_fail(h,1,1);h2_free(h);         // trailers must be final
    h=h2t_begin(8);h2t_block(h,1,4,"88");h2t_block(h,1,5,"88");
    h2t_stream_fail(h,1,1);h2_free(h);         // pseudo in trailers
    h=h2t_begin(8);h2t_block(h,1,4,"88");h2t_block(h,1,5,"0f0d0130");
    h2t_stream_fail(h,1,1);h2_free(h);         // Content-Length in trailers
    h=h2t_begin(8);h2t_block(h,1,4,"880f0d0131");h2t_block(h,1,5,"");
    h2t_stream_fail(h,1,1);h2_free(h);         // mismatch at trailers
    h=h2t_begin(0);
    let i=0;
    while i<33 {h2t_block(h,1,4,"0803313033");i=i+1;}
    h2t_stream_fail(h,1,11);h2_free(h);
    return 1;
}

fn h2t_bodyless() {
    let h=h2t_new();h2t_start(h);
    h2t_get(h,"HEAD",1,0);h2t_get(h,"GET",3,0);h2t_get(h,"GET",5,0);h2t_get(h,"HEAD",7,8);
    h2t_block(h,1,5,"880f0d1339323233333732303336383534373735383037");
    h2t_block(h,3,5,"8b0f0d03313233");
    h2t_block(h,5,5,"08033230350f0d0130");
    h2t_check(h2_done(h,1)==1 && h2_done(h,3)==1 && h2_done(h,5)==1
        && !h2_size(h,1) && !h2_size(h,3) && !h2_size(h,5)
        && h2t_text(h2_header(h,1,"content-length"),"9223372036854775807")
        && h2_status(h,3)==304 && h2_status(h,5)==205,"HEAD and 304 metadata lengths, zero-length 205");
    h2t_block(h,7,4,"88");h2t_send(h,0,1,7,"a",1);h2t_stream_fail(h,7,1);
    h2t_get(h,"GET",9,1);h2t_block(h,9,4,"89");h2t_send(h,0,1,9,"a",1);h2t_stream_fail(h,9,1);
    h2_free(h);return 1;
}

fn h2t_max_fields() {
    let h=h2t_begin(0);
    // :status costs 42, then 'x' costs 33 plus its value.
    cr_fill(h2t_large,122,65461);store8(h2t_buf,136);
    let length=1+hpack_encode_field(h2t_buf+1,65535,"x",1,h2t_large,65461,0);
    h2t_check(length>49152 && length<=65536,"large response fixture");
    h2t_send(h,1,1,1,h2t_buf,16384);
    h2t_send(h,9,0,1,h2t_buf+16384,16384);h2t_send(h,9,0,1,h2t_buf+32768,16384);
    h2t_send(h,9,4,1,h2t_buf+49152,length-49152);
    let value=h2_header(h,1,"x");
    h2t_check(h2_done(h,1)==1 && h2_header_count(h,1)==1 && value
        && crypto_equal(value,h2t_large,65461) && !load8(value+65461),"exactly full response list");
    h2t_get(h,"GET",3,0);store8(h2t_buf,136);cr_fill(h2t_buf+1,143,256);
    h2t_send(h,1,4,3,h2t_buf,256);h2t_send(h,1,5,3,h2t_buf+1,256);
    h2t_check(h2_done(h,3)==1 && h2_header_count(h,3)==255 && h2_trailer_count(h,3)==256
        && h2t_text(h2_header_name(h,3,254),"accept-charset") && h2t_text(h2_trailer_value(h,3,255),"")
        && !h2_header_name(h,3,255) && !h2_trailer_name(h,3,256),"maximum indexed field and trailer counts");
    h2t_get(h,"GET",5,0);
    h2t_check(h2t_in(h,1,5,5,h2t_buf,257)== -1,"HPACK field count cap");
    h2t_fatal(h,9);return 1;
}

fn main() {
    h2t_wire=cr_alloc(262144);h2t_buf=cr_alloc(262144);h2t_large=cr_alloc(262144);h2t_row=cr_alloc(8192);
    h2t_check(h2t_wire && h2t_buf && h2t_large && h2t_row,"test allocation");
    h2t_requests();h2t_response();h2t_ping();h2t_upload();h2t_long_request();h2t_receive_windows();
    h2t_bad_frames();h2t_bad_window();h2t_lifecycle();h2t_bad_messages();h2t_bodyless();h2t_max_fields();
    cr_free(h2t_wire,262144);cr_free(h2t_buf,262144);cr_free(h2t_large,262144);cr_free(h2t_row,8192);
    let out="HTTP/2 client transcripts passed\n";
    syscall(1,1,out,h2t_len(out),0,0,0);
    return 0;
}
