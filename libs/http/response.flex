// Incremental HTTP/1.x decoding. Transports own I/O, cancellation and
// redirect policy. Parser states 6, 7 and 8 stop the current response.
import "model.flex";

fn hc_decode_error(r,message) {
    store64(r+40,message);store64(r,7);return -1;
}
fn hc_decode_done(r) {store64(r,6);return 1;}
fn hc_redirect_status(status) {
    return status==301 || status==302 || status==303 || status==307 || status==308;
}
fn hc_status_code(p) {
    let a=load8(p);let b=load8(p+1);let c=load8(p+2);
    if a<49 || a>53 || b<48 || b>57 || c<48 || c>57 {return 0;}
    return 100*(a-48)+10*(b-48)+c-48;
}
fn hc_chunk_digit(c) {
    if c>=48 && c<=57 {return c-48;}
    c=hc_lower(c);
    if c>=97 && c<=102 {return c-87;}
    return -1;
}
fn hc_chunk_step(n,c) {
    let digit=hc_chunk_digit(c);
    if n<0 || n>0x07ffffffffffffff || digit<0 {return -1;}
    return (n<<4)|(digit&15);
}
// 0 means no body, 2 counted, 3 chunked, 7 close-delimited. A negative
// result rejects contradictory framing before considering redirects.
fn hc_body_kind(status,head,length,chunked,strict) {
    if length< -1 || (chunked && length>=0) {return -1;}
    if strict && ((status==204 && (length>=0 || chunked)) || (status==205 && length>0)) {return -1;}
    if head || status==204 || status==304 {return 0;}
    if chunked {return 3;}
    if length>=0 {return 2;}
    return 7;
}
fn hc_line_byte(used,c) {
    return used>=0 && used<8192 && c!=0 && c!=10 && c!=13;
}
// A read is at most 16 KiB. Only a strictly positive remaining count
// enters a counted body state. Zero denotes the end of one such state.
fn hc_body_input(state,remaining,available) {
    if available<=0 || available>16384 {return -1;}
    if state==7 {return available;}
    if (state!=2 && state!=4) || remaining<=0 {return -1;}
    if remaining<available {return remaining;}
    return available;
}
fn hc_body_take(used,limit,n) {
    if used<0 || used>limit || limit>67108864 || n<=0 || n>16384 {return -1;}
    if n>limit-used {return limit-used;}
    return n;
}
fn hc_reset_response(r) {
    store64(r+48,0);store64(r+248,0);store64(r+256,0);
    store64(r+264,0);store64(r+272,-1);store64(r+280,0);
    store64(r+288,0);store64(r+304,0);store64(r+312,0);
    store64(r+320,0);store64(r+464,0);return 0;
}
fn hc_header(r,line,trailer) {
    let at=0;while load8(line+at) && load8(line+at)!=58 {
        if !hc_token(load8(line+at)) {return hc_decode_error(r,"Malformed HTTP header name");}at=at+1;
    }
    if !at || load8(line+at)!=58 {return hc_decode_error(r,"Malformed HTTP header");}
    store8(line+at,0);let value=line+at+1;
    while load8(value)==32 || load8(value)==9 {value=value+1;}
    let n=hc_length(value);while n>0 && (load8(value+n-1)==32 || load8(value+n-1)==9) {n=n-1;}store8(value+n,0);
    let i=0;while i<n {let c=load8(value+i);if (c<32 && c!=9) || c==127 {return hc_decode_error(r,"Malformed HTTP header value");}i=i+1;}
    let content=hc_equal(line,"content-length");let transfer=hc_equal(line,"transfer-encoding");
    if trailer {
        if content || transfer || hc_equal(line,"host") {return hc_decode_error(r,"Forbidden HTTP framing trailer");}return 0;
    }
    if content {
        let count=hc_decimal(value);if load64(r+272)>=0 || count<0 {return hc_decode_error(r,"Duplicate or invalid HTTP Content-Length");}
        store64(r+272,count);
    }else if transfer {
        if load64(r+280) || !hc_equal(value,"chunked") || load64(r+408)==0 {return hc_decode_error(r,"Unsupported HTTP transfer encoding");}
        store64(r+280,1);
    }else if hc_equal(line,"content-encoding") {
        if load64(r+304) || !hc_equal(value,"identity") {return hc_decode_error(r,"Unsupported HTTP content encoding");}
        store64(r+304,1);
    }else if hc_equal(line,"location") {
        if load64(r+288) {return hc_decode_error(r,"Duplicate HTTP Location");}
        let copy=hc_string(r,value,n);if !copy {return hc_decode_error(r,"HTTP metadata limit exceeded");}store64(r+288,copy);
    }
    let count=load64(r+464);if count>=128 {return hc_decode_error(r,"Too many HTTP response headers");}
    let name=hc_string(r,line,at);let copy=hc_string(r,value,n);
    if !name || !copy {return hc_decode_error(r,"HTTP metadata limit exceeded");}
    let pair=load64(r+472)+count*16;store64(pair,name);store64(pair+8,copy);store64(r+464,count+1);return 0;
}
fn hc_headers_done(r) {
    let status=load64(r+48);let length=load64(r+272);let chunked=load64(r+280);
    let kind=hc_body_kind(status,load64(r+416),length,chunked,load64(r+456));
    if kind<0 {return hc_decode_error(r,"Ambiguous or invalid HTTP response framing");}
    if status<200 {
        if status==101 || length>=0 || chunked || load64(r+384)>=8 {return hc_decode_error(r,"Unsupported HTTP informational response");}
        store64(r+384,load64(r+384)+1);hc_reset_response(r);return 0;
    }
    let redirect=hc_redirect_status(status);
    if redirect && load64(r+448)>0 {
        // Stop at the header boundary. The owner chooses how to reconnect.
        store64(r,8);return 0;
    }
    if !kind {return hc_decode_done(r);}
    if !load64(r+80) && length>load64(r+72) {return hc_decode_error(r,"HTTP body exceeds response limit");}
    store64(r+256,kind);
    if kind==2 {store64(r+264,length);if !length {return hc_decode_done(r);}}
    return 0;
}
fn hc_line_done(r) {
    let line=load64(r+240);let n=load64(r+248);let state=load64(r+256);
    store8(line+n,0);store64(r+248,0);
    if state==0 {
        if n<12 || !(hc_prefix(line,"HTTP/1.1 ") || hc_prefix(line,"HTTP/1.0 "))
            || (n>12 && load8(line+12)!=32) {return hc_decode_error(r,"Malformed HTTP status line");}
        let status=hc_status_code(line+9);
        if !status {return hc_decode_error(r,"Invalid HTTP status code");}
        let i=12;while i<n {let c=load8(line+i);if (c<32 && c!=9) || c==127 {return hc_decode_error(r,"Malformed HTTP reason phrase");}i=i+1;}
        store64(r+408,load8(line+7)-48);store64(r+48,status);store64(r+256,1);return 0;
    }
    if state==1 {if !n {return hc_headers_done(r);}return hc_header(r,line,0);}
    if state==6 {if !n {return hc_decode_done(r);}return hc_header(r,line,1);}
    // Chunk extensions are bounded by the line limit and never enter output.
    let i=0;let amount=0;
    while i<n && load8(line+i)!=59 {
        amount=hc_chunk_step(amount,load8(line+i));
        if amount<0 {return hc_decode_error(r,"Invalid HTTP chunk size");}
        i=i+1;
    }
    if !i {return hc_decode_error(r,"Missing HTTP chunk size");}
    if !load64(r+80) && amount>load64(r+72)-load64(r+64) {return hc_decode_error(r,"HTTP chunk exceeds response limit");}
    while i<n {let c=load8(line+i);if c<32 || c==127 {return hc_decode_error(r,"Invalid HTTP chunk extension");}i=i+1;}
    store64(r+264,amount);store64(r+256,4);if !amount {store64(r+256,6);}return 0;
}
fn hc_decode_bytes(r,bytes,n) {
    let i=0;while i<n && load64(r)==5 {
        let c=load8(bytes+i);let state=load64(r+256);
        if state==0 || state==1 || state==3 || state==6 {
            if state!=3 {
                let total=load64(r+296)+1;store64(r+296,total);
                if total>65536 {return hc_decode_error(r,"HTTP headers exceed size limit");}
            }
            if load64(r+312) {
                store64(r+312,0);if c!=10 {return hc_decode_error(r,"HTTP lines require CRLF");}
                if hc_line_done(r)<0 {return -1;}
            }else if c==13 {store64(r+312,1);}
            else {
                let used=load64(r+248);
                if !hc_line_byte(used,c) {return hc_decode_error(r,"Malformed or oversized HTTP line");}
                store8(load64(r+240)+used,c);store64(r+248,used+1);
            }
        }else if state==5 {
            let at=load64(r+320);let expected=13;if at {expected=10;}
            if c!=expected {return hc_decode_error(r,"Missing HTTP chunk terminator");}
            store64(r+320,at+1);if at {store64(r+320,0);store64(r+256,3);}
        }else {
            if load64(r+456) && load64(r+48)==205 {return hc_decode_error(r,"Unexpected HTTP 205 body");}
            let used=load64(r+64);
            let offered=hc_body_input(state,load64(r+264),n-i);
            let take=hc_body_take(used,load64(r+72),offered);
            if take<0 {return hc_decode_error(r,"Invalid HTTP body state");}
            cr_copy(load64(r+56)+used,bytes+i,take);used=used+take;
            store8(load64(r+56)+used,0);store64(r+64,used);
            if take<offered {
                if !load64(r+80) {return hc_decode_error(r,"HTTP body exceeds response limit");}
                store64(r+88,1);return hc_decode_done(r);
            }
            if state==2 || state==4 {
                let left=load64(r+264)-take;store64(r+264,left);
                if !left {if state==2 {return hc_decode_done(r);}store64(r+256,5);}
            }i=i+take-1;
        }i=i+1;
    }return 0;
}
