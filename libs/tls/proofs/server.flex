// Server negotiation and ownership. These checks complement the separate
// handshake, identity, client-authentication and resumption contracts.
import "../server.flex";

ensures result==((low==771 && (high==771 || high==772)) || (low==772 && high==772));
fn nts_prove_range(low,high) {return nts_version_range(low,high);}

ensures result==0 || result==771 || result==772;
ensures !result || (low<=result && result<=high);
ensures result!=771 || (v12 && !(high==772 && (fallback || v13)));
ensures result!=772 || (v13 && high==772);
ensures !(v13 && high==772 && (low==771 || low==772)) || result==772;
fn nts_prove_version(low,high,v12,v13,fallback) {
    return nts_choose_version(low,high,v12,v13,fallback);
}

requires mask>=0 && mask<=3 && offered>=0 && offered<=3;
ensures result>= -1 && result<=2;
ensures result<=0 || (present && (mask&offered&result)==result);
ensures (result==2)==(present && (mask&offered&2)!=0);
ensures (result==1)==(present && (mask&offered)==1);
ensures (result==0)==(!mask || (!present && mask!=2));
ensures mask!=2 || result== -1 || result==2;
fn nts_prove_alpn(mask,offered,present) {return nts_select_protocol(mask,offered,present);}

ensures !result || kind==1 || kind==2 || kind==4;
ensures !result || version==771 || version==772;
ensures !result || version!=772 || suite==0x1301 || suite==0x1302 || suite==0x1303;
ensures !result || version!=771 || kind!=1 || suite==0xc02f || suite==0xc030 || suite==0xcca8;
ensures !result || version!=771 || kind==1 || suite==0xc02b || suite==0xc02c || suite==0xcca9;
fn nts_prove_cipher(version,kind,suite) {return nts_suite_matches(version,kind,suite);}

ensures !result || version==771 || version==772;
ensures !result || (kind==2 && scheme==0x0403) || (kind==4 && scheme==0x0807)
    || (kind==1 && ((scheme>=0x0804 && scheme<=0x0806)
        || (version==771 && (scheme==0x0401 || scheme==0x0501 || scheme==0x0601))));
ensures !result || version!=772 || (scheme&255)!=1;
fn nts_prove_signature(version,kind,scheme) {return nts_sign_allowed(version,kind,scheme);}

ensures !result || (type==22 && version>=769 && version<=771);
ensures !result || (n>=1 && n<=16384 && have>=0 && have+n<=65536);
ensures result || type!=22 || version<769 || version>771 || n<1 || n>16384 || have<0 || have+n>65536 || have>65536;
fn nts_prove_initial_record(type,version,n,have) {return nts_first_record(type,version,n,have);}

ensures (result==-1)==(type!=1 || body<43 || body>65532);
ensures result==-1 || (result>=47 && result<=65536 && result==body+4);
fn nts_prove_target(type,body) {return nts_need(type,body);}

requires have>=0 && have<=65536 && left>=1 && left<=65536-have && left<=16384;
requires n>=1;
ensures result>=1 && result<=left && result<=n;
ensures have+result<=65536 && (result==left || result==n);
ensures left-result>=0 && left-result<left;
fn nts_prove_fragment(have,left,n) {return nts_fragment_size(left,n);}

ensures !result || (sid>=0 && sid<=32 && n>=2 && n<=65534 && (n&1)==0);
ensures !result || (size>=47 && size<=65536 && 41+sid+n+4<=size);
fn nts_prove_suite_vector(sid,n,size) {return nts_suite_bytes(sid,n,size);}

ensures !result || (left>=4 && left<=65535 && n>=0 && n+4<=left);
ensures !result || (kind!=42 && kind!=44);
ensures !result || kind!=41 || n+4==left;
ensures !result || kind!=23 || !n;
ensures !result || kind!=0xff01 || n==1;
fn nts_prove_extension(kind,n,left) {return nts_ext_ok(kind,n,left);}

ensures !result || (n>=1 && n<=65535);
ensures group!=23 || result==(n==65);
ensures group!=29 || result==(n==32);
fn nts_prove_share(group,n) {return nts_share_length(group,n);}

requires readable_bytes(ext,6) && ext>0;
reads bytes(ext+2,4);
modifies nothing;
ensures !result || (result>=2 && result<=65532 && (result&1)==0);
ensures !result || (result+2==load8(ext+2)*256+load8(ext+3) && result==load8(ext+4)*256+load8(ext+5));
fn nts_prove_vector(ext) {return nts_vector(ext);}

requires writable_bytes(c,9088) && c>0;
reads bytes(c,24),bytes(c+56,8),bytes(c+88,16);
modifies bytes(c,16);
ensures (result!=0)==(!old(load64(c+96)) && (!old(load64(c+56)) || old(load64(c+88)))
    && old(load64(c))>=1 && old(load64(c))<2147483647);
ensures !result || (result==c && load64(c)==old(load64(c))+1 && load64(c+8)==1);
ensures result || (load64(c)==old(load64(c)) && load64(c+8)==old(load64(c+8)));
fn nts_prove_retain(c) {return nts_retain(c);}

requires writable_bytes(c,9088) && c>0;
reads bytes(c+8,8),bytes(c+96,8);
modifies bytes(c+96,8);
ensures !result;
ensures old(load64(c+8)) || load64(c+96)!=0;
ensures !old(load64(c+8)) || load64(c+96)==old(load64(c+96));
fn nts_prove_rejected_setup(c) {return nts_invalid(c);}

// Relative offsets are independent of the allocation address.
requires i>=0 && i<32 && n>=1 && n<=253;
reads nothing;
modifies nothing;
ensures result>=128 && result+24+n<9088 && result+280<=9088;
fn nts_prove_route(i,n) {return nts_route(0,i);}

requires writable_bytes(h,73856);
reads nothing;
modifies nothing;
ensures result==73856;
fn nts_prove_hello_layout(h) {
    let m=nts_hello(h);let random=nts_random(h);let sid=nts_sid(h);
    let seen=nts_seen(h);let size=nts_hello_storage();
    assert m==h+128;
    assert random+32<sid;
    assert sid+32<=seen;
    assert m+65536==seen;
    assert seen+8192==h+size;
    return size;
}

// No suite, version, ALPN or name is available before a version engine
// exists, including after fatal errors destroy the negotiation record.
requires s>0 && readable_bytes(s,280) && load64(s+16)<=0;
reads bytes(s+16,8);
modifies nothing;
ensures result==0;
fn nts_prove_unpublished(s) {
    return tls_server_version(s) | tls_server_suite(s) | tls_server_alpn(s)
        | tls_server_name(s) | tls_server_resumed(s) | tls_server_client_fingerprint(s)
        | tls_server_data_size(s) | tls_server_output_size(s);
}
