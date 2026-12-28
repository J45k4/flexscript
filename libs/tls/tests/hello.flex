// Exercise the exact ClientHello bytes and the maximum replay prefix.
// No live clock, DNS, CA files or network required.
import "../probe.flex";
import "../../crypto/tests/fixtures/tls13.flex";

fn hello_test_ext(h,kind) {
    let m=nt_hello_bytes(h);let end=m+nt_hello_size(h);
    let at=m+75+ct13_u16(m+71);
    if at+2>end || ct13_u16(at)!=end-at-2 {return -1;}
    at=at+2;let found=0;
    while at<end {
        if at+4>end || ct13_u16(at+2)>end-at-4 {return -1;}
        if ct13_u16(at)==kind {
            if found {return -1;}
            found=at+4;
        }
        at=at+4+ct13_u16(at+2);
    }
    return found;
}
fn hello_test_offer(h,kind,mask,low,high,pin) {
    if !h || nt_hello_identity(h)!=kind || nt_hello_alpn(h)!=mask {return 1;}
    let m=nt_hello_bytes(h);let n=nt_hello_size(h);
    if load8(m)!=1 || ct13_u24(m+1)!=n-4 || ct13_u16(m+4)!=0x0303 || load8(m+38)!=32
        || !crypto_equal(m+39,nt_hello_sid(h),32) || !crypto_equal(m+6,nt_hello_random(h),32) {return 2;}
    let suites=ct13_u16(m+71);
    let expected=0;
    if high==0x0304 {expected=6;}
    if low==0x0303 {expected=expected+12;}
    if pin {expected=2;}
    if suites!=expected || ct13_u16(m+73+suites)!=256 {return 3;}
    let i=0;
    while i<suites {
        let v=ct13_u16(m+73+i);
        if !nt_hello_offers(h,v) || (pin && pin!=v) {return 4;}
        let j=0;
        while j<i {if v==ct13_u16(m+73+j) {return 5;}j=j+2;}
        i=i+2;
    }
    let sni=hello_test_ext(h,0);
    if kind==1 {
        let hn=nt_hello_host_size(h);
        if sni<=0 || ct13_u16(sni)!=hn+3 || load8(sni+2) || ct13_u16(sni+3)!=hn
            || !crypto_equal(sni+5,nt_hello_host(h),hn) {return 6;}
    }else if sni {return 7;}
    let protocol=hello_test_ext(h,16);
    if !mask {
        if protocol {return 8;}
    }else {
        if protocol<=0 || ct13_u16(protocol)!=3*((mask>>1)&1)+9*(mask&1) {return 9;}
        if mask&2 {
            if load8(protocol+2)!=2 || !crypto_equal(protocol+3,"h2",2) {return 10;}
            protocol=protocol+3;
        }
        if (mask&1) && (load8(protocol+2)!=8 || !crypto_equal(protocol+3,"http/1.1",8)) {return 11;}
    }
    let sigs=hello_test_ext(h,13);
    if sigs<=0 || ct13_u16(sigs)!=20 || ct13_u16(sigs-2)!=22 {return 12;}
    i=2;
    while i<22 {
        if !nt_hello_signature(h,ct13_u16(sigs+i)) {return 13;}
        i=i+2;
    }
    if nt_hello_signature(h,0x0201) || nt_hello_signature(h,0x0203) {return 14;}
    if (hello_test_ext(h,23)>0)!=(low==0x0303) || (hello_test_ext(h,0xff01)>0)!=(low==0x0303) {return 15;}
    let share=hello_test_ext(h,51);
    if high==0x0303 {
        if share || hello_test_ext(h,43) {return 16;}
    }else {
        if share<=0 || hello_test_ext(h,43)<=0 || ct13_u16(share+2)!=nt_hello_group(h) {return 17;}
        if nt_hello_group(h)==29 {
            if ct13_u16(share)!=36 || ct13_u16(share+4)!=32 {return 18;}
        }else if ct13_u16(share)!=69 || ct13_u16(share+4)!=65 || load8(share+6)!=4
            || !crypto_p256_validate(share+7) {return 19;}
    }
    return 0;
}
fn hello_test_retry(t,p) {
    let h=nt_hello_new("server.test",11,t,1800000000,3,771,772,0,29);
    if !h {return 21;}
    cr_copy(p,nt_hello_random(h),96);
    cr_copy(p+96,hello_test_ext(h,51),38);
    cr_fill(p+256,77,4096);
    if nt_hello_retry(h,0,0,0) || nt_hello_retry(h,29,0,0) || nt_hello_retry(h,23,p+256,4097)
        || nt_hello_retry(h,23,h,1) || nt_hello_retry(h,0,0,5) {return 22;}
    if !nt_hello_retry(h,0,p+256,4096) || !crypto_equal(p,nt_hello_random(h),96)
        || !crypto_equal(p+96,hello_test_ext(h,51),38) || nt_hello_retry(h,23,0,0) {return 23;}
    let cookie=hello_test_ext(h,44);
    if cookie<=0 || ct13_u16(cookie)!=4096 || !crypto_equal(cookie+2,p+256,4096)
        || nt_hello_size(h)>nt_hello_bound(11,4096) {return 24;}
    nt_hello_free(h);
    h=nt_hello_new("server.test",11,t,1800000000,3,771,772,0,29);
    if !h {return 25;}
    cr_copy(p,nt_hello_random(h),64);
    if !nt_hello_retry(h,23,0,0) || !crypto_equal(p,nt_hello_random(h),64)
        || hello_test_ext(h,44) || hello_test_offer(h,1,3,771,772,0) || nt_hello_retry(h,29,0,0) {return 26;}
    nt_hello_free(h);
    return 0;
}
// Make every handshake byte its own record. With a 32-byte session
// ID and the leading compatibility record the buffer is exactly full.
fn hello_test_probe(p) {
    let m=p+640;let chunk=p+768;
    store8(m,2);ct13_put16(m+4,771);
    store8(chunk,20);ct13_put16(chunk+1,771);ct13_put16(chunk+3,1);store8(chunk+5,1);
    let sid=0;
    while sid<=32 {
        cr_fill(p,0,nt_probe_size());
        store8(p+nt_probe_size(),91);
        ct13_put24(m+1,40+sid);store8(m+38,sid);ct13_put16(m+39+sid,0x1302);
        let at=0;
        while at<6 {
            if nt_probe_byte(p,load8(chunk+at)) {return 31;}
            at=at+1;
        }
        let i=0;
        while i<41+sid {
            let code=0;
            store8(chunk+at,22);ct13_put16(chunk+at+1,771);ct13_put16(chunk+at+3,1);
            store8(chunk+at+5,load8(m+i));
            let j=0;
            while j<6 {
                code=nt_probe_byte(p,load8(chunk+at));
                if code && (i!=40+sid || j!=5) {return 32;}
                j=j+1;at=at+1;
            }
            if i==40+sid && code!=0x1302 {return 33;}
            i=i+1;
        }
        if at!=load64(p) || !crypto_equal(m,nt_probe_msg(p),41+sid)
            || !crypto_equal(chunk,nt_probe_wire(p),at) || load8(p+nt_probe_size())!=91 {return 34;}
        sid=sid+1;
    }
    if load64(p)!=nt_probe_limit() || nt_probe_byte(p,0)!= -1 || load8(p+nt_probe_size())!=91 {return 35;}
    store8(m+38,33);if nt_prefix_suite(m,39)!= -1 {return 36;}
    store8(m+38,32);ct13_put24(m+1,71);if nt_prefix_suite(m,39)!= -1 {return 37;}
    ct13_put24(m+1,72);ct13_put16(m+71,0);if nt_prefix_suite(m,73)!= -1 {return 38;}
    return 0;
}
fn hello_test(t,p) {
    if nt_hello_new("1.2",3,t,10,3,771,772,0,29) || nt_hello_new("a",1,t,-1,0,771,772,0,29)
        || nt_hello_new("a",1,0,0,0,771,772,0,29) || nt_hello_new("a",1,t,10,3,771,771,0x1301,23)
        || nt_hello_new("a",1,t,10,3,771,772,0x002f,23) {return 41;}
    let mask=0;
    while mask<=3 {
        let h=nt_hello_new("server.test",11,t,1800000000,mask,771,772,0,29);
        let code=hello_test_offer(h,1,mask,771,772,0);
        nt_hello_free(h);
        if code {return code;}
        mask=mask+1;
    }
    let h=nt_hello_new("127.0.0.1",9,t,1800000000,1,771,772,0xc02f,29);
    if hello_test_offer(h,2,1,771,771,0xc02f) || nt_hello_retry(h,23,0,0) {return 42;}
    nt_hello_free(h);
    h=nt_hello_new("::1",3,t,1800000000,2,771,772,0x1302,23);
    if hello_test_offer(h,2,2,772,772,0x1302) {return 43;}
    nt_hello_free(h);
    let result=hello_test_retry(t,p);
    if result {return result;}
    return hello_test_probe(p);
}
fn main() {
    let p=cr_alloc(8192);if !p {return 50;}
    let t=tls_trust_der(p,trace_root(p));if !t {return 51;}
    let result=hello_test(t,p);
    tls_trust_free(t);cr_free(p,8192);
    return result;
}
