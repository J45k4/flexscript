// Response validation and framing. Encode in connection scratch first so
// even the last invalid field leaves a handed-out request retryable.
import "server-state.flex";
import "server-request.flex";

fn h2s_extra_name(name) {
    return !h2c_hop(name) && !h2c_equal(name,"te") && !h2c_equal(name,"trailer")
        && !h2c_equal(name,"content-length") && !h2c_equal(name,"content-type")
        && !h2c_equal(name,"host");
}
fn h2s_ows(c) {return c==9 || c==32;}
fn h2s_extra(t,p,n,count) {
    let lower=h2c_fields(t,1);let at=0;
    while at<n {
        if count>=256 {return 0;}
        let start=at;
        while at<n && load8(p+at)!=58 {
            let c=load8(p+at);
            if !h2c_token(c) {return 0;}
            store8(lower+at-start,h2c_lower(c));at=at+1;
        }
        let nn=at-start;
        if !nn || at==n {return 0;}
        store8(lower+nn,0);
        if !h2s_extra_name(lower) {return 0;}
        at=at+1;
        while at<n && h2s_ows(load8(p+at)) {at=at+1;}
        start=at;
        while at<n && load8(p+at)!=13 {at=at+1;}
        let end=at;
        while end>start && h2s_ows(load8(p+end-1)) {end=end-1;}
        if !h2c_value(p+start,end-start) || !h2c_encode(t,lower,nn,p+start,end-start,0) {return 0;}
        if at<n {
            if n-at<2 || load8(p+at+1)!=10 {return 0;}
            at=at+2;
        }
        count=count+1;
    }
    return 1;
}
fn h2s_encode(t,status,type,n,extra) {
    let tn=0;let en=0;
    if type {tn=h2c_zlen(type,8192);}
    if extra {en=h2c_zlen(extra,65504);}
    if tn<0 || en<0 || !h2c_value(type,tn) {return 0;}
    // Our encoder never inserts dynamic entries. Announce size zero even
    // after a peer table-limit reduction while the request was in flight.
    store8(h2c_fields(t,0),32);store64(t+88,1);store64(t+96,0);
    let end=t+160;
    h2s_digits(end,status);
    if !h2c_encode(t,":status",7,end-3,3,0) {return 0;}
    let count=1;
    if status!=204 && status!=304 {
        if status==205 {n=0;}
        else if tn {
            if !h2c_encode(t,"content-type",12,type,tn,0) {return 0;}
            count=count+1;
        }
        let digits=h2s_digits(end,n);
        if !h2c_encode(t,"content-length",14,end-digits,digits,0) {return 0;}
        count=count+1;
    }
    return h2s_extra(t,extra,en,count);
}
fn h2s_payload(status,head,n) {
    if status<200 || status>599 || n<0 || n>1073741824 {return -1;}
    if h2c_no_content(status,head) {return 0;}
    return n;
}
fn h2_server_respond(h,s,status,type,body,n,extra) {
    if h2_server_failed(h) || !h2s_slot_for(h,s) || load64(s+8)!=2 {return 0;}
    let size=h2s_payload(status,load64(s+24),n);
    if size<0 || (size && !cr_span(body,size)) {return 0;}
    let t=h2s_encoder(h);
    if !h2s_encode(t,status,type,n,extra) || load64(t+96)>load64(h+104) {return 0;}
    if !h2s_replace(h,s,size,body,size) {return 0;}
    let bytes=load64(t+88);
    cr_copy(s+256,h2c_fields(t,0),bytes);
    store64(s+88,bytes);store64(s+96,load64(t+96));store64(s+8,3);
    return 1;
}

// A complete block fits in a single offer, including at most four frame
// headers. A PING or a second stream can never interleave its fragments.
fn h2s_send_headers(h,s) {
    if load64(s+96)>load64(h+104) {return h2s_reset(h,s,load64(s),7);}
    let left=load64(s+88);let at=0;let body=load64(s+40);
    while left {
        let out=h2s_out(h);
        let n=h2c_header_frame(out,load64(s),!at,body,left,load64(h+96));
        cr_copy(out+9,s+256+at,n);
        h2s_queue(h,9+n);at=at+n;left=left-n;
    }
    store64(s+88,0);
    if !body {store64(h+208,s);}
    return 1;
}
fn h2s_spend(h,s,n) {
    let sent=load64(s+48)+n;
    store64(h+72,load64(h+72)-n);store64(s+56,load64(s+56)-n);
    store64(s+48,sent);
    if sent==load64(s+40) {store64(h+208,s);return 1;}
    return 0;
}
fn h2s_send_data(h,s) {
    let sent=load64(s+48);
    let n=h2c_send_size(load64(s+40)-sent,load64(h+96),load64(h+72),load64(s+56));
    if !n {return 0;}
    let end=h2s_spend(h,s,n);
    let out=h2c_frame(h2s_out(h),n,0,end,load64(s));
    cr_copy(out,load64(s+32)+sent,n);
    return h2s_queue(h,n+9);
}
// First return spent receive credit, then rotate one complete field block
// or DATA frame at a time. Skip blocked streams without starving peers.
fn h2s_schedule(h) {
    if load64(h+32) && !load64(h+224) && !load64(h+136) {return h2s_goaway(h,0);}
    h2s_queue(h,h2c_refill(h2s_out(h),h+120,0));
    let i=0;
    while i<16 {
        let s=load64(h2s_slot(h,i));
        if s && !load64(s+8) {
            h2s_queue(h,h2c_refill(h2s_out(h),s+64,load64(s)));
        }
        i=i+1;
    }
    if load64(h+184) {return 1;}
    i=0;
    while i<16 {
        let index=(load64(h+192)+i)&15;
        let s=load64(h2s_slot(h,index));
        if s && load64(s+8)==3 {
            if load64(s+88) || h2s_send_data(h,s) {
                store64(h+192,(index+1)&15);
                if load64(s+88) {return h2s_send_headers(h,s);}
                return 1;
            }
        }
        i=i+1;
    }
    return 0;
}
fn h2_server_output_size(h) {
    if !h {return 0;}
    if !load64(h+184) && !load64(h+216) {h2s_schedule(h);}
    if load64(h+184) {store64(h+200,1);}
    return load64(h+184)-load64(h+176);
}
fn h2_server_output(h) {
    if !h2_server_output_size(h) {return 0;}
    return h+512+load64(h+176);
}
// The shared drain routine only touches the three common output words.
// Keep the body and its budget charge until the last byte actually leaves.
fn h2_server_drain(h,n) {
    if !h2_drain(h,n) {return 0;}
    if !load64(h+184) && load64(h+208) {
        h2s_drop(h,load64(h+208));store64(h+208,0);
    }
    return 1;
}
