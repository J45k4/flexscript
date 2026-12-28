// Pipe-only client for http2.mjs. stdout carries unmodified HTTP/2 bytes.
import "../../libs/http2/client.flex";

fn h2p_flush(h) {
    let n=h2_output_size(h);
    while n {
        if n>397 {n=397;}
        let written=syscall(1,1,h2_output(h),n,0,0,0);
        if written>0 {
            if !h2_drain(h,written) {return 0;}
        }else if written!= -4 {return 0;}
        n=h2_output_size(h);
    }
    return !h2_failed(h);
}
fn h2p_read(h,buf) {
    let n=syscall(0,0,buf,503,0,0,0);
    if n== -4 {return 1;}
    if n<=0 {return 0;}
    let at=0;
    while at<n {
        let k=h2_feed(h,buf+at,n-at);
        if k<=0 || !h2p_flush(h) {return 0;}
        at=at+k;
    }
    return 1;
}
fn h2p_field(p,name,nn,value,vn) {
    store64(p,name);store64(p+8,nn);store64(p+16,value);store64(p+24,vn);
    return p;
}
fn h2p_equal(p,s,n) {return p && crypto_equal(p,s,n) && !load8(p+n);}
fn h2p_run(h,w) {
    let body=w+1024;let large=w+201024;let fields=w+241024;
    let i=0;
    while i<200000 {store8(body+i,i*17+9);i=i+1;}
    cr_fill(large,97,40000);
    h2p_field(fields,"X-Large",7,large,24000);
    h2p_field(fields+32,"Authorization",13,"Bearer test",11);
    h2p_field(fields+64,"TE",2,"trailers",8);
    if !h2p_flush(h) {return 2;}
    while !h2_settings_acked(h) {if !h2p_read(h,w) {return 3;}}
    if !h2_ping(h,"fromFlex")
        || h2_request(h,"POST","example.org","/upload",fields,3,body,200000,200000)!=1
        || h2_request(h,"GET","example.org","/empty",0,0,0,0,0)!=3
        || h2_request(h,"PUT","example.org","/next",0,0,body,100001,100001)!=5 {return 4;}
    if !h2p_flush(h) {return 5;}
    while h2_ping_pending(h) || !h2_done(h,1) || !h2_done(h,3) || !h2_done(h,5) {
        if h2_done(h,1)<0 || h2_done(h,3)<0 || h2_done(h,5)<0 {return 6;}
        if !h2p_read(h,w) {return 7;}
    }
    if h2_done(h,1)!=1 || h2_status(h,1)!=200 || h2_size(h,1)!=200000
        || !h2p_equal(h2_data(h,1),body,200000) || h2_informational_status(h,1)!=103
        || !h2p_equal(h2_header(h,1,"X-Large"),large,40000)
        || !h2p_equal(h2_trailer(h,1,"X-Finished"),"yes",3) {return 8;}
    if h2_done(h,3)!=1 || h2_status(h,3)!=204 || h2_size(h,3) {return 9;}
    if h2_done(h,5)!=1 || h2_status(h,5)!=201 || h2_size(h,5)!=100001
        || !h2p_equal(h2_data(h,5),body,100001) {return 10;}
    if !h2p_equal(h2_header(h,1,"x-shared"),"interleaved",11)
        || !h2p_equal(h2_header(h,3,"x-shared"),"interleaved",11)
        || !h2p_equal(h2_header(h,5,"x-shared"),"interleaved",11) {return 11;}
    if !h2_shutdown(h) || !h2p_flush(h) {return 12;}
    while !h2_goaway(h) {if !h2p_read(h,w) {return 13;}}
    if h2_goaway_error(h) {return 14;}
    return 0;
}
fn main() {
    let h=h2_new();let w=cr_alloc(241120);
    if !h || !w {return 1;}
    let code=h2p_run(h,w);
    h2_free(h);cr_free(w,241120);
    return code;
}
