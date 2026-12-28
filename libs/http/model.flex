// Shared bounded storage and byte operations. This module owns no sockets.
import "../crypto/common.flex";

// Request (512 bytes), private to the implementation:
// 0 state; 8 fd; 16 SSL; 24 SSL_CTX; 32 deadline; 40 error; 48 status;
// 56 output; 64 output size; 72 limit; 80 allow truncation; 88 truncated;
// 96 URL; 104 host; 112 authority; 120 target; 128 TLS; 136 service;
// 144 method; 152 request headers; 160 upload; 168 upload size; 176 sent;
// 184 redirects left; 192 ever TLS; 200 arena; 208 arena used;
// 216 wire headers; 224 wire size; 232 input; 240 line; 248 line size;
// 256 parser state; 264 remaining; 272 Content-Length; 280 chunked;
// 288 Location; 296 header bytes; 304 Content-Encoding seen; 312 line CR;
// 320 chunk CRLF; 328 resolver pid; 336 resolver pipe; 344 resolver bytes;
// 352 addresses; 360 address count; 368 next address; 376 wanted events;
// 384 interim responses; 392 CA file; 400 scratch; 408 HTTP minor version;
// 416 HEAD; 424 request credentials; 432 request body present;
// 440 HTTPS only; 448 redirect budget; 456 strict response framing;
// 464 response header count; 472 response headers (128 name/value pairs).
// States: 1 resolving, 2 connecting, 3 TLS, 4 sending, 5 receiving,
// 6 complete, 7 failed, 8 redirect pending. Each request owns all storage until free().

fn hc_length(text) {
    let n=0;
    while load8(text+n) {n=n+1;}
    return n;
}
fn hc_arena_end(used,n) {
    if used<0 || used>1048576 || n<1 || n>1048576-used {return -1;}
    return used+n;
}
fn hc_alloc(r,n) {
    let used=load64(r+208);
    let end=hc_arena_end(used,n);
    if end<0 {return 0;}
    store64(r+208,end);return load64(r+200)+used;
}
fn hc_string(r,text,n) {
    if !text {return 0;}
    let p=hc_alloc(r,n+1);if !p {return 0;}
    cr_copy(p,text,n);store8(p+n,0);return p;
}
fn hc_join(r,a,b,c) {
    if !a || !b || !c {return 0;}
    let an=hc_length(a);let bn=hc_length(b);let cn=hc_length(c);
    if an+bn+cn>131072 {return 0;}
    let p=hc_alloc(r,an+bn+cn+1);if !p {return 0;}
    cr_copy(p,a,an);cr_copy(p+an,b,bn);cr_copy(p+an+bn,c,cn);
    store8(p+an+bn+cn,0);return p;
}
fn hc_lower(c) {if c>=65 && c<=90 {return c+32;}return c;}
fn hc_equal(a,b) {
    let i=0;while load8(a+i) && hc_lower(load8(a+i))==hc_lower(load8(b+i)) {i=i+1;}
    return hc_lower(load8(a+i))==hc_lower(load8(b+i));
}
fn hc_prefix(a,b) {
    let i=0;while load8(b+i) {if load8(a+i)!=load8(b+i) {return 0;}i=i+1;}return 1;
}
fn hc_token(c) {
    return (c>=65 && c<=90)||(c>=97 && c<=122)||(c>=48 && c<=57)
        || c==33 || c==35 || c==36 || c==37 || c==38 || c==39
        || c==42 || c==43 || c==45 || c==46 || c==94 || c==95
        || c==96 || c==124 || c==126;
}
fn hc_decimal_step(n,c) {
    if c<48 || c>57 || n<0 || n>922337203685477580 || (n==922337203685477580 && c>55) {return -1;}
    return n*10+(c-48);
}
fn hc_decimal(text) {
    let i=0;let n=0;if !load8(text) {return -1;}
    while load8(text+i) {
        n=hc_decimal_step(n,load8(text+i));if n<0 {return -1;}
        i=i+1;
    }return n;
}
fn hc_number(r,n) {
    let tmp=hc_alloc(r,32);if !tmp {return 0;}let at=30;store8(tmp+31,0);
    store8(tmp+at,48+n%10);n=n/10;
    while n {at=at-1;store8(tmp+at,48+n%10);n=n/10;}return tmp+at;
}
