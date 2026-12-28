// Request validation and HTTP/1.1 wire formatting shared by both transports.
import "url.flex";

fn hc_field_offset(index,capacity) {
    if index<0 || index>=capacity || capacity>256 {return -1;}
    return index*32;
}
fn hc_terminate_field(p,used,limit) {
    if used<0 || used>limit || limit>65536 {return -1;}
    store8(p+used,13);store8(p+used+1,10);store8(p+used+2,0);
    return used+2;
}

// With a non-null field table, also expose bounded (name, length, value,
// length) rows from the same validation pass. Only the HTTP/1.1 wire image
// retains optional leading/trailing whitespace. Values can be empty.
fn hc_collect_fields(r,headers,fields,capacity) {
    let n=hc_length(headers);if n>65536 {return -1;}
    let at=0;let owned=hc_alloc(r,n+3);if !owned {return -1;}let used=0;let rows=0;
    while at<n {
        let start=at;while at<n && hc_token(load8(headers+at)) {at=at+1;}
        if at==start || load8(headers+at)!=58 {return -1;}
        let nn=at-start;
        let name=hc_string(r,headers+start,nn);if !name {return -1;}
        // The library owns connection and message framing.
        if hc_equal(name,"host") || hc_equal(name,"content-length") || hc_equal(name,"transfer-encoding")
            || hc_equal(name,"connection") || hc_equal(name,"accept-encoding") || hc_equal(name,"expect")
            || hc_equal(name,"upgrade") || hc_equal(name,"proxy-connection") {return -1;}
        if hc_equal(name,"authorization") || hc_equal(name,"proxy-authorization") || hc_equal(name,"cookie") {store64(r+424,1);}
        at=at+1;while at<n && load8(headers+at)!=13 {
            let c=load8(headers+at);if (c<32 && c!=9) || c==127 {return -1;}at=at+1;
        }
        let count=at-start;cr_copy(owned+used,headers+start,count);
        if fields {
            let offset=hc_field_offset(rows,capacity);
            if offset<0 || hc_equal(name,"keep-alive") || hc_equal(name,"te")
                || hc_equal(name,"trailer") || hc_equal(name,"http2-settings") {return -1;}
            let lo=used+nn+1;let hi=used+count;
            while lo<hi && (load8(owned+lo)==32 || load8(owned+lo)==9) {lo=lo+1;}
            while hi>lo && (load8(owned+hi-1)==32 || load8(owned+hi-1)==9) {hi=hi-1;}
            let row=fields+offset;
            store64(row,name);store64(row+8,nn);store64(row+16,owned+lo);store64(row+24,hi-lo);
        }
        rows=rows+1;used=hc_terminate_field(owned,used+count,n);
        if used<0 {return -1;}
        if at<n {if at+1>=n || load8(headers+at+1)!=10 {return -1;}at=at+2;}
    }
    store8(owned+used,0);store64(r+152,owned);return rows;
}
fn hc_request_headers(r,headers) {return hc_collect_fields(r,headers,0,0)>=0;}
fn hc_wire(r) {
    let line=hc_join(r,load64(r+144)," ",load64(r+120));if !line {return 0;}
    line=hc_join(r,line," HTTP/1.1\r\nHost: ",load64(r+112));if !line {return 0;}
    line=hc_join(r,line,"\r\nConnection: close\r\nAccept-Encoding: identity\r\n",load64(r+152));if !line {return 0;}
    if load64(r+432) {
        let number=hc_number(r,load64(r+168));if !number {return 0;}
        line=hc_join(r,line,"Content-Length: ",number);if !line {return 0;}
        line=hc_join(r,line,"\r\n","");if !line {return 0;}
    }
    line=hc_join(r,line,"\r\n","");if !line {return 0;}
    store64(r+216,line);store64(r+224,hc_length(line));return 1;
}
