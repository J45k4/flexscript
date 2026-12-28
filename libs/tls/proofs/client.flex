// Production deadline and DNS/TCP primitives are covered by the same
// source contracts used for SSH, without a second copy of the proofs.
import "../../ssh/proofs/net.flex";
import "../stream.flex";

// The dispatcher cannot select from a partial suite or an out-of-range
// session id. The handshake prefix length includes the handshake header.
ensures result== -1 || (result>=41 && result<=73);
ensures (result!= -1)==(sid>=0 && sid<=32 && length>=40+sid && length<=65575+sid);
ensures result== -1 || (result-2==39+sid && result<=length+1);
fn nt_prove_prefix_need(length,sid) {return nt_prefix_need(length,sid);}

ensures result==((version==0x0303) && ((type==22 && n>=1 && n<=16384)
    || (type==20 && !seen && !have && n==1)));
fn nt_prove_probe_header(type,version,n,seen,have) {
    return nt_probe_header(type,version,n,seen,have);
}

requires n<1 || n>73;
reads nothing;
modifies nothing;
ensures result== -1;
fn nt_prove_prefix_size(m,n) {return nt_prefix_suite(m,n);}

requires n>=1 && n<6 && readable_bytes(m,1);
reads bytes(m,1);
modifies nothing;
ensures result==0 || result== -1;
ensures (result==0)==(load8(m)==2);
fn nt_prove_prefix_short(m,n) {return nt_prefix_suite(m,n);}

requires n>=6 && n<39 && readable_bytes(m,6);
reads bytes(m,6);
modifies nothing;
ensures result==0 || result== -1;
ensures (result==0)==(load8(m)==2 && load8(m+4)==3 && load8(m+5)==3);
fn nt_prove_prefix_random(m,n) {return nt_prefix_suite(m,n);}

requires n>=39 && n<=73;
requires readable_bytes(m,39);
requires load8(m+38)>32 || n<41+load8(m+38);
reads bytes(m,39);
modifies nothing;
ensures result== -1 || result==0;
ensures result== -1 || load8(m+38)<=32;
fn nt_prove_prefix_incomplete(m,n) {return nt_prefix_suite(m,n);}

requires n>=41 && n<=73 && readable_bytes(m,n);
requires n==41+load8(m+38);
reads bytes(m,n);
modifies nothing;
ensures result== -1 || (result>=1 && result<=65535);
ensures result== -1 || result==((load8(m+n-2)<<8)|load8(m+n-1));
ensures result== -1 || (load8(m)==2 && load8(m+4)==3 && load8(m+5)==3);
fn nt_prove_prefix_complete(m,n) {return nt_prefix_suite(m,n);}

requires n>=42 && n<=73 && readable_bytes(m,39);
requires n>41+load8(m+38);
reads bytes(m,39);
modifies nothing;
ensures result== -1;
fn nt_prove_prefix_past_end(m,n) {return nt_prefix_suite(m,n);}

requires n>=1 && n<=5120;
requires writable_bytes(p,5);
reads bytes(p,5);
modifies bytes(p,5);
ensures result==n+5;
ensures load8(p)==22 && load8(p+1)==3 && load8(p+2)==3;
ensures load8(p+3)*256+load8(p+4)==n;
fn nt_prove_first_record(p,n) {return nt_first_record(p,n);}

// Before suite dispatch, only the saved ClientHello suffix is eligible for
// transmission. An invalid drain count cannot move its cursor.
requires s>0 && writable_bytes(s,32);
requires load64(s+24)>=0 && load64(s+24)<=5125;
reads bytes(s+24,8);
modifies bytes(s+24,8);
ensures result==(n>=0 && n<=old(load64(s+24)));
ensures result || load64(s+24)==old(load64(s+24));
ensures !result || load64(s+24)==old(load64(s+24))-n;
ensures load64(s+24)>=0 && load64(s+24)<=5125;
fn nt_prove_first_drain(s,n) {return nt_first_drain(s,n);}

requires readable_bytes(8192,5632);
requires load64(8272)>=1 && load64(8272)<=5120;
requires left>0 && left<=load64(8272)+5;
reads bytes(8272,8);
modifies nothing;
ensures result>=8699 && result<13824;
ensures result==8704+load64(8272)-left;
fn nt_prove_first_suffix(left) {return nt_first_output(8192,left);}

reads nothing;
modifies nothing;
ensures result==0;
fn nt_prove_first_empty(h) {return nt_first_output(h,0);}

// No engine state, plaintext cursor, suite or ALPN field is consulted
// until a parser has been selected. This covers the terminal marker too.
requires s>0 && readable_bytes(s,24);
requires load64(s+16)!=0x0303 && load64(s+16)!=0x0304;
reads bytes(s+16,8);
modifies nothing;
ensures result==0;
fn nt_prove_unselected(s) {
    let ready=tls_client_ready(s);let version=tls_client_version(s);
    let suite=tls_client_suite(s);let alpn=tls_client_alpn(s);
    let closed=tls_client_peer_closed(s);let n=tls_client_data_size(s);
    assert !ready && !version && !suite && !alpn && !closed && !n;
    return tls_client_data(s);
}

// Once selected, the public wrapper uses the chosen engine's authenticated
// phase (8) as a gate. None of the buffered data or negotiated metadata
// may be read in any other phase, regardless of the stored lengths.
requires writable_bytes(4096,24) && writable_bytes(8192,8);
requires (selected==0x0303 || selected==0x0304) && phase!=8;
reads bytes(4104,16),bytes(8192,8);
modifies bytes(4104,16),bytes(8192,8);
ensures result==0;
fn nt_prove_unauthenticated(selected,phase) {
    store64(4104,8192);store64(4112,selected);store64(8192,phase);
    let ready=tls_client_ready(4096);let version=tls_client_version(4096);
    let suite=tls_client_suite(4096);let alpn=tls_client_alpn(4096);
    let closed=tls_client_peer_closed(4096);let n=tls_client_data_size(4096);
    assert !ready && !version && !suite && !alpn && !closed && !n;
    return tls_client_data(4096);
}

requires writable_bytes(4096,24) && writable_bytes(8192,112);
requires selected==0x0303 || selected==0x0304;
reads bytes(4104,16),bytes(8192,112);
modifies bytes(4104,16),bytes(8192,8);
ensures result==selected;
fn nt_prove_authenticated(selected) {
    store64(4104,8192);store64(4112,selected);store64(8192,8);
    let suite=tls_client_suite(4096);let alpn=tls_client_alpn(4096);
    let n=tls_client_data_size(4096);
    assert suite==load64(8208);
    if load64(4112)==0x0303 {
        assert alpn==load64(8216) && n==load64(8264);
    }else {
        assert alpn==load64(8296) && n==load64(8256);
    }
    return tls_client_version(4096);
}

// At most one extra compatibility CCS can precede the 73 single-byte
// records. Both the extracted prefix and the exact replay fit the state.
requires have>=0 && have<=73 && records>=0 && records<=have && (ccs==0 || ccs==1);
ensures result>=0 && result<=444;
fn nt_prove_replay_bound(have,records,ccs) {
    assert (have&127)==have && (records&127)==records && (ccs&1)==ccs;
    let count=(have&127)+5*(records&127)+6*(ccs&1);
    let limit=nt_probe_limit();
    let size=nt_client_size();
    let wire=nt_probe_wire(32);
    let msg=nt_probe_msg(32);
    assert count<=limit;
    assert msg+have<=wire;
    assert wire+count<=size;
    return count;
}

requires x<0 || x>=16384 || left<1 || left>16384-x || used<=0 || used>left;
ensures result== -1;
fn nt_prove_no_progress(x,left,used) {return nt_pending_advance(x,left,used);}

requires x>=0 && x<16384 && left>=1 && left<=16384-x && used>0 && used<=left;
ensures result==x+used && result>x && result<=16384;
ensures left-used>=0 && left-used<left;
ensures result-x==used;
fn nt_prove_pending(x,left,used) {return nt_pending_advance(x,left,used);}

requires n<1 || n>16384 || cap<1;
ensures result== -1;
fn nt_prove_invalid_read(n,cap) {return nt_stream_take(n,cap);}

requires n>=1 && n<=16384 && cap>=1 && n<=cap;
ensures result==n && result<=cap;
fn nt_prove_read_full(n,cap) {return nt_stream_take(n,cap);}

requires n>=1 && n<=16384 && cap>=1 && n>cap;
ensures result==cap && result<n;
fn nt_prove_read_part(n,cap) {return nt_stream_take(n,cap);}

requires left>0;
ensures result>0 && result<=16384 && result<=left;
ensures left-result>=0 && left-result<left && (result==16384 || result==left);
fn nt_prove_fragment(left) {return nt_fragment(left);}
