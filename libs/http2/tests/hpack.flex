import "../hpack.flex";

fn hpt_len(s) {
    let n=0;
    while load8(s+n) {n=n+1;}
    return n;
}
fn hpt_wire(p,hex) {return crypto_unhex(hex,hpt_len(hex),p,262144);}
fn hpt_decode(h,p,hex) {
    let n=hpt_wire(p,hex);
    return n>=0 && hpack_decode(h,p,n);
}
fn hpt_bytes(h,i,name,nn,value,vn) {
    let a=hpack_name(h,i);let b=hpack_value(h,i);
    return a && b && hpack_name_size(h,i)==nn && hpack_value_size(h,i)==vn
        && !load8(a+nn) && !load8(b+vn)
        && crypto_equal(a,name,nn) && crypto_equal(b,value,vn);
}
fn hpt_field(h,i,name,value) {return hpt_bytes(h,i,name,hpt_len(name),value,hpt_len(value));}
fn hpt_bad(p,hex) {
    let h=hpack_new(4096);
    if !h {return 0;}
    let rejected=!hpt_decode(h,p,hex) && !hpack_count(h) && !hpack_name(h,0)
        && !hpack_value(h,0) && !hpt_decode(h,p,"82");
    hpack_free(h);
    return rejected;
}

fn hpt_integer(p,mask,x) {
    let tag=255-mask;
    let n=hpk_write_int(p,6,tag,mask,x);
    if n<1 || n>6 || (load8(p)&tag)!=tag || hpk_read_int(p,n,mask)!=x*8+n {return 0;}
    let i=0;
    while i<n {
        if hpk_read_int(p,i,mask)!= -1 || hpk_write_int(p,i,tag,mask,x)!= -1 {return 0;}
        i=i+1;
    }
    return hpk_read_int(p,n,mask)==x*8+n;
}
fn hpt_integers(p) {
    // Appendix C.1, followed by every prefix width and continuation boundary.
    if hpk_write_int(p,1,0,31,10)!=1 || load8(p)!=10
        || hpk_write_int(p,3,0,31,1337)!=3 || load8(p)!=31 || load8(p+1)!=154 || load8(p+2)!=10
        || hpk_write_int(p,1,0,255,42)!=1 || load8(p)!=42 {return 0;}
    let mask=1;
    while mask<=255 {
        if !hpt_integer(p,mask,0) || !hpt_integer(p,mask,mask-1) || !hpt_integer(p,mask,mask)
            || !hpt_integer(p,mask,0x7fffffff) {return 0;}
        let shift=7;
        while shift<=28 {
            let x=mask+(1<<shift);
            if !hpt_integer(p,mask,x-1) || !hpt_integer(p,mask,x) {return 0;}
            shift=shift+7;
        }
        mask=mask*2+1;
    }
    if hpk_write_int(p,6,1,31,1)!= -1 || hpk_write_int(p,6,0,15,0x80000000)!= -1
        || hpk_write_int(p,6,0,15,-1)!= -1 || hpk_write_int(p,6,0,30,1)!= -1
        || hpk_read_int(p,6,0)!= -1 || hpk_read_int(0,1,127)!= -1 {return 0;}
    // 2^31, a sixth continuation octet, and a permitted non-minimal zero suffix.
    if hpt_wire(p,"7f81ffffff07")!=6 || hpk_read_int(p,6,127)!= -1 {return 0;}
    if hpt_wire(p,"7f808080808000")!=7 || hpk_read_int(p,7,127)!= -1 {return 0;}
    return hpt_wire(p,"7f8000")==3 && hpk_read_int(p,3,127)==127*8+3;
}

// Appendix C.2, including both forms of literal without insertion.
fn hpt_representations(p) {
    let h=hpack_new(4096);
    if !h || !hpt_decode(h,p,"400a637573746f6d2d6b65790d637573746f6d2d686561646572")
        || !hpt_field(h,0,"custom-key","custom-header") {return 0;}
    if !hpt_decode(h,p,"040c2f73616d706c652f70617468") || !hpt_field(h,0,":path","/sample/path")
        || !hpt_decode(h,p,"100870617373776f726406736563726574") || !hpt_field(h,0,"password","secret")
        || !hpt_decode(h,p,"82be") || hpack_count(h)!=2 || !hpt_field(h,0,":method","GET")
        || !hpt_field(h,1,"custom-key","custom-header") {return 0;}
    if hpack_name(h,-1) || hpack_value(h,2) || hpack_name_size(h,2) || hpack_value_size(h,-1)
        || !hpack_decode(h,0,0) || hpack_count(h) || hpack_name(h,0) {return 0;}
    // HPACK supports arbitrary octets. HTTP/2 validates field syntax later.
    if !hpt_decode(h,p,"400361006203630064be") || !hpt_bytes(h,0,"a\0b",3,"c\0d",3)
        || !hpt_bytes(h,1,"a\0b",3,"c\0d",3) || !hpt_decode(h,p,"008080")
        || !hpt_field(h,0,"","") {return 0;}
    hpack_free(h);return 1;
}

// Appendices C.3 and C.4 use the same three requests and table history.
fn hpt_requests(p,first,second,third) {
    let h=hpack_new(4096);
    if !h || !hpt_decode(h,p,first) || hpack_count(h)!=4 || load64(h+16)!=57
        || !hpt_field(h,0,":method","GET") || !hpt_field(h,1,":scheme","http")
        || !hpt_field(h,2,":path","/") || !hpt_field(h,3,":authority","www.example.com") {return 0;}
    if !hpt_decode(h,p,second) || hpack_count(h)!=5 || load64(h+16)!=110
        || !hpt_field(h,0,":method","GET") || !hpt_field(h,1,":scheme","http")
        || !hpt_field(h,2,":path","/") || !hpt_field(h,3,":authority","www.example.com")
        || !hpt_field(h,4,"cache-control","no-cache") {return 0;}
    if !hpt_decode(h,p,third) || hpack_count(h)!=5 || load64(h+16)!=164
        || !hpt_field(h,0,":method","GET") || !hpt_field(h,1,":scheme","https")
        || !hpt_field(h,2,":path","/index.html") || !hpt_field(h,3,":authority","www.example.com")
        || !hpt_field(h,4,"custom-key","custom-value") {return 0;}
    hpack_free(h);return 1;
}

// Appendices C.5 and C.6 force eviction with a 256-byte table.
fn hpt_response(h,status,date) {
    return hpt_field(h,0,":status",status) && hpt_field(h,1,"cache-control","private")
        && hpt_field(h,2,"date",date) && hpt_field(h,3,"location","https://www.example.com");
}
fn hpt_responses(p,first,second,third) {
    let h=hpack_new(256);
    if !h || !hpt_decode(h,p,first) || hpack_count(h)!=4 || load64(h+16)!=222
        || !hpt_response(h,"302","Mon, 21 Oct 2013 20:13:21 GMT") {return 0;}
    if !hpt_decode(h,p,second) || hpack_count(h)!=4 || load64(h+16)!=222
        || !hpt_response(h,"307","Mon, 21 Oct 2013 20:13:21 GMT") {return 0;}
    if !hpt_decode(h,p,third) || hpack_count(h)!=6 || load64(h+16)!=215
        || !hpt_response(h,"200","Mon, 21 Oct 2013 20:13:22 GMT")
        || !hpt_field(h,4,"content-encoding","gzip")
        || !hpt_field(h,5,"set-cookie","foo=ASDJKHQKBZXOQWEOPIUAXQWEOIU; max-age=3600; version=1") {return 0;}
    hpack_free(h);return 1;
}

fn hpt_eviction(p) {
    let h=hpack_new(68);
    // Refer to the oldest name during the insertion that evicts it.
    if !h || !hpt_decode(h,p,"400161016240016301647f000165bebf") || hpack_count(h)!=5
        || !hpt_field(h,0,"a","b") || !hpt_field(h,1,"c","d") || !hpt_field(h,2,"a","e")
        || !hpt_field(h,3,"a","e") || !hpt_field(h,4,"c","d") {return 0;}
    // Shrink to one entry and expand again. Evicted fields stay evicted.
    if !hpt_decode(h,p,"3f033f25be") || !hpt_field(h,0,"a","e") || hpt_decode(h,p,"bf") {return 0;}
    hpack_free(h);
    h=hpack_new(34);
    if !h || !hpt_decode(h,p,"4001610162400161026364") || !hpt_field(h,1,"a","cd")
        || hpt_decode(h,p,"be") {return 0;}
    hpack_free(h);
    h=hpack_new(0);
    if !h || !hpt_decode(h,p,"20400000") || !hpt_field(h,0,"","") || hpt_decode(h,p,"be") {return 0;}
    hpack_free(h);
    // A non-power-of-two ring forces both split writes and split reads.
    h=hpack_new(103);let i=0;
    if !h || hpt_wire(p,"4001610100be")!=6 {return 0;}
    while i<260 {
        store8(p+4,i);
        if !hpack_decode(h,p,6) || !hpt_bytes(h,1,"a",1,p+4,1) {return 0;}
        i=i+1;
    }
    if !hpt_decode(h,p,"bebfc0") || hpack_count(h)!=3 || load8(hpack_value(h,0))!=3
        || load8(hpack_value(h,1))!=2 || load8(hpack_value(h,2))!=1 || hpt_decode(h,p,"c1") {return 0;}
    hpack_free(h);return 1;
}

fn hpt_invalid(p) {
    return hpt_bad(p,"80") && hpt_bad(p,"be") && hpt_bad(p,"ff00") && hpt_bad(p,"7e00")
        && hpt_bad(p,"ff") && hpt_bad(p,"7f") && hpt_bad(p,"1f") && hpt_bad(p,"3f")
        && hpt_bad(p,"4001") && hpt_bad(p,"04022f") && hpt_bad(p,"0080")
        && hpt_bad(p,"0181ff") && hpt_bad(p,"0181fe") && hpt_bad(p,"01811e")
        && hpt_bad(p,"018100") && hpt_bad(p,"01821fff") && hpt_bad(p,"0184ffffffff")
        && hpt_bad(p,"01851fffffffff") && hpt_bad(p,"0081ff00")
        && hpt_bad(p,"8220") && hpt_bad(p,"3fe21f") && hpt_bad(p,"202020")
        && hpt_bad(p,"2120") && hpt_bad(p,"82ff808080808000")
        && hpt_bad(p,"047f81ffffff07") && hpt_bad(p,"04ff00");
}

fn hpt_encode(p) {
    let h=hpack_new(4096);
    if !h || hpack_encode_field(p,1,":method",7,"GET",3,0)!=1 || load8(p)!=130
        || hpack_encode_field(p,5,":method",7,"GET",3,1)!=5 || load8(p)!=18
        || !hpack_decode(h,p,5) || !hpt_field(h,0,":method","GET") {return 0;}
    if hpack_encode_field(p,3,"authorization",13,0,0,0)!=3 || load8(p)!=31 || load8(p+1)!=8
        || hpack_encode_field(p,32,"Proxy-Authorization",19,"s",1,0)!=23 || load8(p)!=16
        || hpack_encode_field(p,4,"cookie",6,"s",1,0)!=4 || load8(p)!=31 || load8(p+1)!=17
        || hpack_encode_field(p,4,"set-cookie",10,"s",1,0)!=4 || load8(p)!=31 || load8(p+1)!=40
        || hpack_encode_field(p,5,"x",1,"y",1,0)!=5 || load8(p)!=0
        || !hpack_decode(h,p,5) || !hpt_field(h,0,"x","y") {return 0;}
    cr_fill(p,42,16);
    if hpack_encode_field(p,4,"x",1,"y",1,1)!= -1 || hpack_encode_field(p,16,p,1,p+10,1,0)!= -1
        || hpack_encode_field(p,16,"x",1,p+2,1,0)!= -1 || hpack_encode_field(p,16,0,1,"y",1,0)!= -1
        || hpack_encode_field(p,16,"x",1,0,-1,0)!= -1 || hpack_encode_field(0,0,"x",1,0,0,0)!= -1
        || load64(p)!=0x2a2a2a2a2a2a2a2a {return 0;}
    hpack_free(h);return 1;
}

fn hpt_limits(p) {
    if hpack_new(-1) || hpack_new(65537) || hpack_decode(0,p,0) || hpack_count(0) {return 0;}
    let h=hpack_new(65536);
    let data=cr_fill(p+131072,97,65504);
    let n=hpack_encode_field(p,131072,"x",1,data,65503,0);
    if !h || n!=65510 || hpack_encode_field(p,131072,"x",1,data,65504,0)!= -1 {return 0;}
    store8(p,64);
    if !hpack_decode(h,p,n) || !hpt_bytes(h,0,"x",1,data,65503) || load64(h+16)!=65536 {return 0;}
    store8(p,190);store8(p+1,130);
    if !hpack_decode(h,p,1) || !hpt_bytes(h,0,"x",1,data,65503)
        || hpack_decode(h,p,2) || hpack_count(h) {return 0;}
    hpack_free(h);
    // The next insertion starts at offset 65535. Its first octet is at
    // the end of the ring and its value is at the beginning.
    h=hpack_new(65536);
    n=hpack_encode_field(p,131072,"x",1,data,65502,0);
    store8(p,64);
    if !h || n!=65509 || !hpack_decode(h,p,n) || !hpt_decode(h,p,"7e0162be")
        || !hpt_field(h,0,"x","b") || !hpt_field(h,1,"x","b") {return 0;}
    hpack_free(h);
    h=hpack_new(4096);
    cr_fill(p,130,257);
    if !h || !hpack_decode(h,p,256) || hpack_count(h)!=256 || !hpt_field(h,255,":method","GET")
        || hpack_decode(h,p,257) || hpack_count(h) {return 0;}
    hpack_free(h);
    h=hpack_new(4096);
    // Five zero bits encode '0'. The first string fits exactly. One
    // additional group of five bytes would expand to eight extra symbols.
    cr_fill(p,0,41000);
    if !h || hpk_write_int(p+2,4,128,127,40940)!=4 || !hpack_decode(h,p,40946)
        || hpack_value_size(h,0)!=65504 || load8(hpack_value(h,0)+65503)!=48
        || hpk_write_int(p+2,4,128,127,40945)!=4 || hpack_decode(h,p,40951) {return 0;}
    hpack_free(h);
    h=hpack_new(4096);
    cr_fill(p,0,65511);
    if !h || hpk_write_int(p+1,4,0,127,65505)!=4 || hpack_decode(h,p,65511) {return 0;}
    hpack_free(h);return 1;
}

fn hpt_full_table(p) {
    // At the maximum capacity, even 2048 empty entries must fit. Index
    // 2109 is then the oldest. Index 2110 does not exist.
    let h=hpack_new(65536);
    if !h {return 0;}
    cr_fill(p,0,768);
    let i=0;
    while i<768 {store8(p+i,64);i=i+3;}
    i=0;
    while i<8 {
        if !hpack_decode(h,p,768) || hpack_count(h)!=256 {return 0;}
        i=i+1;
    }
    if load64(h+16)!=65536 || load64(h+24)!=2048
        || hpk_write_int(p,3,128,127,2109)!=3 || !hpack_decode(h,p,3) || !hpt_field(h,0,"","")
        || hpk_write_int(p,3,128,127,2110)!=3 || hpack_decode(h,p,3) {return 0;}
    hpack_free(h);return 1;
}

fn hpt_spans(p) {
    let h=hpack_new(4096);
    if !h || hpack_decode(h,0,1) {return 0;}
    hpack_free(h);
    h=hpack_new(4096);
    if !h || hpack_decode(h,p,-1) {return 0;}
    hpack_free(h);
    h=hpack_new(4096);
    if !h || hpack_decode(h,0x7ffffffffffffffe,2) {return 0;}
    hpack_free(h);
    h=hpack_new(4096);
    if !h || hpack_decode(h,p,262145) {return 0;}
    hpack_free(h);
    h=hpack_new(4096);
    if !h || !hpt_decode(h,p,"82") || hpack_decode(h,hpack_value(h,0),3) || hpack_count(h) {return 0;}
    hpack_free(h);return 1;
}

fn main() {
    let p=cr_alloc(262144);
    if !p {return 1;}
    if !hpt_integers(p) {return 2;}
    if !hpt_representations(p) {return 3;}
    if !hpt_requests(p,"828684410f7777772e6578616d706c652e636f6d","828684be58086e6f2d6361636865",
        "828785bf400a637573746f6d2d6b65790c637573746f6d2d76616c7565") {return 4;}
    if !hpt_requests(p,"828684418cf1e3c2e5f23a6ba0ab90f4ff","828684be5886a8eb10649cbf",
        "828785bf408825a849e95ba97d7f8925a849e95bb8e8b4bf") {return 5;}
    if !hpt_responses(p,
        "4803333032580770726976617465611d4d6f6e2c203231204f637420323031332032303a31333a323120474d546e1768747470733a2f2f7777772e6578616d706c652e636f6d",
        "4803333037c1c0bf",
        "88c1611d4d6f6e2c203231204f637420323031332032303a31333a323220474d54c05a04677a69707738666f6f3d4153444a4b48514b425a584f5157454f50495541585157454f49553b206d61782d6167653d333630303b2076657273696f6e3d31") {return 6;}
    if !hpt_responses(p,
        "488264025885aec3771a4b6196d07abe941054d444a8200595040b8166e082a62d1bff6e919d29ad171863c78f0b97c8e9ae82ae43d3",
        "4883640effc1c0bf",
        "88c16196d07abe941054d444a8200595040b8166e084a62d1bffc05a839bd9ab77ad94e7821dd7f2e6c7b335dfdfcd5b3960d5af27087f3672c1ab270fb5291f9587316065c003ed4ee5b1063d5007") {return 7;}
    if !hpt_eviction(p) {return 8;}
    if !hpt_invalid(p) {return 9;}
    if !hpt_encode(p) {return 10;}
    if !hpt_limits(p) {return 11;}
    if !hpt_full_table(p) {return 12;}
    if !hpt_spans(p) {return 13;}
    return cr_free(p,262144);
}
