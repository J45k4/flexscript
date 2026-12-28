import "../hello.flex";

// Every wire suite here has one and only one protocol engine. Unsupported
// values, including all CBC and static RSA suites, have no dispatch target.
ensures (result==0x0304)==(s==0x1301 || s==0x1302 || s==0x1303);
ensures (result==0x0303)==(s==0xc02b || s==0xc02f || s==0xc02c || s==0xc030 || s==0xcca8 || s==0xcca9);
ensures result==0 || result==0x0303 || result==0x0304;
fn nt_prove_suite_version(s) {return nt_suite_version(s);}

ensures !result || (low>=0x0303 && high<=0x0304 && low<=high);
ensures !result || (alpn>=0 && alpn<=3 && (group==23 || group==29));
ensures !result || !suite || (suite>=0x1301 && suite<=0x1303 && high==0x0304)
    || (suite>=0xc02b && suite<=0xcca9 && low==0x0303);
fn nt_prove_offer_policy(alpn,low,high,suite,group) {
    return nt_policy_ok(alpn,low,high,suite,group);
}

requires low>=0x0303 && high<=0x0304 && low<=high;
ensures !result || pin==0 || pin==suite;
ensures !result || (high==0x0304 && suite>=0x1301 && suite<=0x1303)
    || (low==0x0303 && (suite==0xc02b || suite==0xc02c || suite==0xc02f
                           || suite==0xc030 || suite==0xcca8 || suite==0xcca9));
fn nt_prove_pinned_suite(low,high,pin,suite) {return nt_suite_allowed(low,high,pin,suite);}

requires first==23 || first==29;
ensures result==(maximum==0x0304 && !retried && n>=0 && n<=4096 &&
    ((!group && n>0) || (group==23 && first==29) || (group==29 && first==23)));
fn nt_prove_retry_once(maximum,retried,first,group,n) {
    return nt_retry_ok(maximum,retried,first,group,n);
}

ensures (result>0)==(hn>=1 && hn<=253 && cn>=0 && cn<=4096);
ensures result==0 || (result==263+hn+cn && result<=5120 && result+5<=16384);
fn nt_prove_hello_bound(hn,cn) {return nt_hello_bound(hn,cn);}

requires writable_bytes(h,5632);
reads nothing;
modifies nothing;
ensures result==5632;
fn nt_prove_hello_layout(h) {
    let random=nt_hello_random(h);
    let sid=nt_hello_sid(h);
    let secret=nt_hello_secret(h);
    let host=nt_hello_host(h);
    let msg=nt_hello_bytes(h);
    let cap=nt_hello_capacity();
    let size=nt_hello_alloc_size();
    assert random+32==sid && sid+32==secret && secret+32==host;
    assert host+254<=msg-5 && msg+cap==h+size;
    return size;
}

requires writable_bytes(p,4) && type>=0 && type<=65535 && n>=0 && n<=65535;
reads bytes(p,4);
modifies bytes(p,4);
ensures result==p+4;
ensures load8(p)==type>>8 && load8(p+1)==(type&255);
ensures load8(p+2)==n>>8 && load8(p+3)==(n&255);
fn nt_prove_extension_header(p,type,n) {return nt_ext(p,type,n);}

requires writable_bytes(p,7);
reads bytes(p,7);
modifies bytes(p,7);
ensures result==p+7;
ensures load8(p)==0 && load8(p+1)==43 && load8(p+2)==0 && load8(p+3)==3;
ensures load8(p+4)==2 && load8(p+5)==3 && load8(p+6)==4;
fn nt_prove_versions_13(p) {return nt_write_versions(p,0x0304);}

requires writable_bytes(p,9);
reads bytes(p,9);
modifies bytes(p,9);
ensures result==p+9;
ensures load8(p)==0 && load8(p+1)==43 && load8(p+2)==0 && load8(p+3)==5;
ensures load8(p+4)==4 && load8(p+5)==3 && load8(p+6)==4 && load8(p+7)==3 && load8(p+8)==3;
fn nt_prove_versions_13_12(p) {return nt_write_versions(p,0x0303);}

requires writable_bytes(p,15);
reads bytes(p,15);
modifies bytes(p,15);
ensures result==p+15;
ensures load8(p+1)==11 && load8(p+3)==2 && load8(p+4)==1 && load8(p+5)==0;
ensures load8(p+6)==0 && load8(p+7)==23 && load8(p+8)==0 && load8(p+9)==0;
ensures load8(p+10)==255 && load8(p+11)==1 && load8(p+12)==0 && load8(p+13)==1 && load8(p+14)==0;
fn nt_prove_legacy_extensions(p) {return nt_write_legacy(p);}

// Prove sizes and byte order for all four possible ClientHello ALPN lists.
// The server never sends a list of alternatives, even when both were offered.
reads nothing;
modifies nothing;
ensures result==p;
fn nt_prove_alpn_none(p) {return nt_write_alpn(0,p);}

requires writable_bytes(p,9);
reads bytes(p,9);
modifies bytes(p,9);
ensures result==p+9;
ensures load8(p)==0 && load8(p+1)==16 && load8(p+2)==0 && load8(p+3)==5;
ensures load8(p+4)==0 && load8(p+5)==3 && load8(p+6)==2 && load8(p+7)==104 && load8(p+8)==50;
fn nt_prove_alpn_h2_only(p) {return nt_write_alpn(2,p);}

requires writable_bytes(p,15);
reads bytes(p,15);
modifies bytes(p,15);
ensures result==p+15;
ensures load8(p)==0 && load8(p+1)==16 && load8(p+2)==0 && load8(p+3)==11;
ensures load8(p+4)==0 && load8(p+5)==9 && load8(p+6)==8;
ensures load8(p+7)==104 && load8(p+8)==116 && load8(p+9)==116 && load8(p+10)==112;
ensures load8(p+11)==47 && load8(p+12)==49 && load8(p+13)==46 && load8(p+14)==49;
fn nt_prove_alpn_http1_only(p) {return nt_write_alpn(1,p);}

requires writable_bytes(p,18);
reads bytes(p,18);
modifies bytes(p,18);
ensures result==p+18;
ensures load8(p)==0 && load8(p+1)==16 && load8(p+2)==0 && load8(p+3)==14;
ensures load8(p+4)==0 && load8(p+5)==12 && load8(p+6)==2 && load8(p+7)==104 && load8(p+8)==50;
ensures load8(p+9)==8 && load8(p+10)==104 && load8(p+11)==116 && load8(p+12)==116 && load8(p+13)==112;
ensures load8(p+14)==47 && load8(p+15)==49 && load8(p+16)==46 && load8(p+17)==49;
fn nt_prove_alpn_both(p) {return nt_write_alpn(3,p);}

requires n!=5 && n!=11;
reads nothing;
modifies nothing;
ensures result== -1;
fn nt_prove_alpn_other_sizes(mask,p,n) {return nt_alpn_choice(mask,p,n);}

requires readable_bytes(p,5);
reads bytes(p,5);
modifies nothing;
ensures result== -1 || result==2;
ensures (result==2)==((mask&2)!=0 && load8(p)==0 && load8(p+1)==3
    && load8(p+2)==2 && load8(p+3)==104 && load8(p+4)==50);
fn nt_prove_alpn_h2(mask,p) {return nt_alpn_choice(mask,p,5);}

requires readable_bytes(p,11);
reads bytes(p,11);
modifies nothing;
ensures result== -1 || result==1;
ensures (result==1)==((mask&1)!=0 && load8(p)==0 && load8(p+1)==9 && load8(p+2)==8
    && load8(p+3)==104 && load8(p+4)==116 && load8(p+5)==116 && load8(p+6)==112
    && load8(p+7)==47 && load8(p+8)==49 && load8(p+9)==46 && load8(p+10)==49);
fn nt_prove_alpn_http1(mask,p) {return nt_alpn_choice(mask,p,11);}

// Every enabled server signature scheme is on the wire and the advertised
// list contains only the ten SHA-2/Ed25519 schemes, with no duplicates.
reads nothing;
modifies nothing;
ensures result==(scheme==0x0403 || scheme==0x0503 || scheme==0x0603 || scheme==0x0807
    || (scheme>=0x0804 && scheme<=0x0806) || scheme==0x0401 || scheme==0x0501 || scheme==0x0601);
fn nt_prove_signature_offer(h,scheme) {return nt_hello_signature(h,scheme);}

requires writable_bytes(4096,26);
reads bytes(4096,26);
modifies bytes(4096,26);
ensures result==4122;
fn nt_prove_signature_wire() {
    let end=nt_write_signatures(0,4096);
    let ext=ct13_u16(4096);let bytes=ct13_u16(4098);let size=ct13_u16(4100);
    assert ext==13 && bytes==22 && size==20;
    let a=cr_load64be(4102);let b=cr_load64be(4110);let c=cr_load32be(4118);
    assert a==0x0403050308070804 && b==0x0805080604010501 && c==0x06010603;
    return end;
}

requires writable_bytes(4096,20) && readable_bytes(8192,64);
requires load64(8192+40)==0x0303 && load64(8192+48)==0x0304 && !load64(8192+56);
reads bytes(4096,20),bytes(8192+40,24);
modifies bytes(4096,20);
ensures result==4116 && load8(4096)==0 && load8(4097)==18;
fn nt_prove_suite_wire() {
    let end=nt_write_suites(8192,4096);
    let a=cr_load64be(4098);let b=cr_load64be(4106);let c=ct13_u16(4114);
    assert a==0x130313011302cca9 && b==0xcca8c02bc02fc02c && c==0xc030;
    return end;
}
