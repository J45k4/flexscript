// Native HTTPS client. Only the completed response goes to standard output.
import "../libs/https.flex";

fn fh_write(fd,p,n) {
    while n>0 {
        let written=syscall(1,fd,p,n,0,0,0);
        if written>0 {p=p+written;n=n-written;}
        else if written!= -4 {return 0;}
    }
    return 1;
}
fn fh_text(fd,s) {return fh_write(fd,s,hc_length(s));}
fn fh_error(msg) {
    fh_text(2,"flexhttps: ");fh_text(2,msg);fh_text(2,"\n");
    return 1;
}
fn fh_usage(fd) {
    fh_text(fd,"Usage: flexhttps [options] https://HOST[:PORT]/path\n");
    fh_text(fd,"  --ca PATH        Use only this PEM bundle, DER file or CA directory\n");
    fh_text(fd,"  --http1          Offer HTTP/1.1 only\n");
    fh_text(fd,"  --http2          Require HTTP/2 via ALPN\n");
    fh_text(fd,"  --tls12          Require TLS 1.2\n");
    fh_text(fd,"  --tls13          Require TLS 1.3\n");
    fh_text(fd,"  --timeout-ms N   Total network deadline, default 30000\n");
    fh_text(fd,"  --max-bytes N    Maximum response size, default 8388608\n");
    fh_text(fd,"  --redirects N    Follow up to N redirects (0..10), default 5 for GET and HEAD\n");
    fh_text(fd,"  --header FIELD   Add one request header, e.g. 'Accept: application/json'\n");
    fh_text(fd,"  --head           Request and print only status and headers\n");
    fh_text(fd,"  --post           Read a binary POST body from stdin (up to 64 MiB)\n");
    fh_text(fd,"  --verbose        Print TLS, cipher, HTTP protocol and status to stderr\n");
    return 2;
}
fn fh_protocol(r) {
    if https_protocol(r)==2 {return "HTTP/2";}
    if !load64(r+408) {return "HTTP/1.0";}
    return "HTTP/1.1";
}
fn fh_status(r,fd,tmp) {
    let code=https_status(r);
    store8(tmp,48+code/100);store8(tmp+1,48+(code/10)%10);store8(tmp+2,48+code%10);
    return fh_text(fd,fh_protocol(r)) && fh_text(fd," ") && fh_write(fd,tmp,3) && fh_text(fd,"\n");
}
fn fh_result(r,head,verbose,tmp) {
    if verbose {
        if https_tls_version(r)==0x0304 {fh_text(2,"TLS 1.3 ");}
        else {fh_text(2,"TLS 1.2 ");}
        ct13_put16(tmp,https_cipher(r));
        crypto_hex(tmp,2,tmp+2,4);
        fh_text(2,"0x");fh_write(2,tmp+2,4);fh_text(2," ");
        fh_status(r,2,tmp);
    }
    if head {
        if !fh_status(r,1,tmp) {return 1;}
        let i=0;
        while i<https_header_count(r) {
            if !fh_text(1,https_header_name(r,i)) || !fh_text(1,": ")
                || !fh_text(1,https_header_value(r,i)) || !fh_text(1,"\n") {return 1;}
            i=i+1;
        }
    }else if !fh_write(1,https_data(r),https_size(r)) {return 1;}
    if https_status(r)<200 || https_status(r)>=300 {return 22;}
    return 0;
}
fn fh_input(p) {
    let used=0;
    while used<=67108864 {
        let n=syscall(0,0,p+used,67108865-used,0,0,0);
        if n>0 {used=used+n;}
        else if !n {return used;}
        else if n!= -4 {return -1;}
    }
    return -1;
}
fn fh_header(p,used,field) {
    let n=h2c_zlen(field,65534);
    if n<1 || used>65534-n {return -1;}
    let i=0;
    while i<n {
        if load8(field+i)==13 || load8(field+i)==10 {return -1;}
        i=i+1;
    }
    cr_copy(p+used,field,n);
    store8(p+used+n,13);store8(p+used+n+1,10);store8(p+used+n+2,0);
    return used+n+2;
}
fn fh_run(argc,argv,o,tmp) {
    let url=0;let path=0;let mode=0;let verbose=0;
    let version=0;let protocol=0;let headers=tmp+16;let count=0;
    let timeout=30000;let limit=8388608;let follow=5;let explicit=0;
    let i=1;
    while i<argc {
        let a=load64(argv+8*i);i=i+1;
        if h2c_equal(a,"--help") {fh_usage(1);return 0;}
        else if h2c_equal(a,"--verbose") {verbose=1;}
        else if h2c_equal(a,"--head") && !mode {mode=1;}
        else if h2c_equal(a,"--post") && !mode {mode=2;}
        else if h2c_equal(a,"--http1") && !protocol {protocol=1;}
        else if h2c_equal(a,"--http2") && !protocol {protocol=2;}
        else if h2c_equal(a,"--tls12") && !version {version=0x0303;}
        else if h2c_equal(a,"--tls13") && !version {version=0x0304;}
        else if load8(a)!=45 && !url {url=a;}
        else {
            if i>=argc {return fh_usage(2);}
            let v=load64(argv+8*i);i=i+1;
            if h2c_equal(a,"--ca") && !path {path=v;}
            else if h2c_equal(a,"--max-bytes") {limit=hc_decimal(v);}
            else if h2c_equal(a,"--timeout-ms") {timeout=hc_decimal(v);}
            else if h2c_equal(a,"--redirects") {follow=hc_decimal(v);explicit=1;}
            else if h2c_equal(a,"--header") {
                count=fh_header(headers,count,v);
                if count<0 {return fh_usage(2);}
            }else {return fh_usage(2);}
        }
    }
    if mode==2 && !explicit {follow=0;}
    if !url || !https_options_limits(o,timeout,limit,follow)
        || (version && !https_options_tls(o,version,version,0,29))
        || (protocol && !https_options_protocol(o,protocol)) {return fh_usage(2);}
    if path && !https_options_ca(o,path) {return fh_error(https_error(o));}
    let method="GET";let body=0;let size=0;
    if mode==1 {method="HEAD";}
    else if mode==2 {
        method="POST";body=cr_alloc(67108865);
        if !body {return fh_error("Cannot allocate POST input");}
        size=fh_input(body);
        if size<0 {cr_free(body,67108865);return fh_error("Cannot read POST input or 64 MiB exceeded");}
    }
    let r=https_request(method,url,headers,body,size,o);
    if body {crypto_wipe(body,size);syscall(11,body,67108865,0,0,0,0);}
    if !r {return fh_error(https_error(o));}
    let result=fh_result(r,mode==1,verbose,tmp);
    https_response_free(r);
    return result;
}
fn main(argc,argv) {
    let o=https_options();let tmp=cr_alloc(65553);let code=1;
    if o && tmp {code=fh_run(argc,argv,o,tmp);}
    cr_free(tmp,65553);
    https_options_free(o);
    return code;
}
