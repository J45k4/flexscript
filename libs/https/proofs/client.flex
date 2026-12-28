// The same code selects the protocol, bounds HTTP/1.x decoding and
// enforces redirect policy for the CLI and the library.
import "../client.flex";

ensures result==(timeout>=1 && timeout<=3600000 && limit>=0 && limit<=67108864 && redirects>=0 && redirects<=10);
fn nh_prove_limits(timeout,limit,redirects) {return nh_limits(timeout,limit,redirects);}

requires writable_bytes(o,24);
requires timeout>=1 && timeout<=3600000 && limit>=0 && limit<=67108864 && redirects>=0 && redirects<=10;
reads bytes(o,24);
modifies bytes(o,24);
ensures !o || (result==1 && load64(o)==timeout && load64(o+8)==limit && load64(o+16)==redirects);
fn nh_prove_store_limits(o,timeout,limit,redirects) {return https_options_limits(o,timeout,limit,redirects);}

// Only a deliberate selection of system trust may enable discovery.
// An explicitly requested empty store cannot fall back to ambient roots.
ensures (result==0)==(mode==0);
ensures (result==1)==(mode==1 && count>0);
ensures (result==2)==(mode==2 && count>0);
ensures (result==3)==(mode!=0 && (count<1 || (mode!=1 && mode!=2)));
fn nh_prove_trust_mode(mode,count) {return nh_trust_mode(mode,count);}

ensures result==0 || result==1 || result==2;
ensures (result==2)==((offer==2 || offer==3) && selected==2);
ensures (result==1)==((offer==1 || offer==3) && (selected==0 || selected==1));
ensures offer!=2 || (result==0 || (result==2 && selected==2));
fn nh_prove_alpn(offer,selected) {return nh_protocol(offer,selected);}

ensures result==(code==301 || code==302 || code==303 || code==307 || code==308);
fn nh_prove_redirect_status(code) {return hc_redirect_status(code);}

ensures !result || (remaining>0 && safe!=0 && !credentials && !body);
ensures !result || !custom || same!=0;
ensures result || remaining<=0 || !safe || credentials || body || (custom && !same);
fn nh_prove_redirect(remaining,safe,credentials,body,custom,same) {
    return nh_follow(remaining,safe,credentials,body,custom,same);
}

requires budget>=0 && budget<=10 && used>=0 && used<=budget;
ensures result== -1 || (result==used+1 && result<=budget && budget-result<budget-used);
fn nh_prove_redirect_progress(used,budget,safe,credentials,body,custom,same) {
    if !nh_follow(budget-used,safe,credentials,body,custom,same) {return -1;}
    return used+1;
}

ensures (result>=0)==(used>=0 && used<=1048576 && n>0 && n<=1048576-used);
ensures result== -1 || (result==used+n && result>used && result<=1048576);
fn nh_prove_arena_end(used,n) {return hc_arena_end(used,n);}

requires writable_bytes(r,216);
requires load64(r+200)>0 && load64(r+200)<=0x7fffffffffffffff-1048576;
reads bytes(r+200,16);
modifies bytes(r+208,8);
ensures !result || (result==old(load64(r+200))+old(load64(r+208)) && n>=1);
ensures !result || (old(load64(r+208))>=0 && load64(r+208)==old(load64(r+208))+n);
ensures !result || (load64(r+208)>=1 && load64(r+208)<=1048576);
ensures result || load64(r+208)==old(load64(r+208));
fn nh_prove_reserve(r,n) {
    let end=nh_prove_arena_end(load64(r+208),n);
    let p=hc_alloc(r,n);
    assert (p!=0)==(end>=0);
    assert !p || load64(r+208)==end;
    return p;
}

// Header rows use four 8-byte words. The last of 256 slots remains
// available for the identity encoding requested by both HTTP versions.
ensures (result>=0)==(i>=0 && i<capacity && capacity<=256);
ensures result== -1 || (result==32*i && result+32<=8192);
fn nh_prove_field_slot(i,capacity) {return hc_field_offset(i,capacity);}

requires count>=0 && count<=255;
ensures result>=0 && result+32<=8192;
fn nh_prove_identity_slot(count) {
    let own=hc_field_offset(count,256);
    let custom=hc_field_offset(count-1,255);
    assert (!count && !own && custom== -1) || (count>0 && custom>=0 && custom+32==own);
    return own;
}

requires n>=0 && n<=65536 && used>=0 && used<=n;
requires writable_bytes(p,n+3);
reads bytes(p+used,3);
modifies bytes(p+used,3);
ensures result==used+2 && result<=n+2;
ensures load8(p+used)==13 && load8(p+used+1)==10 && !load8(p+used+2);
fn nh_prove_header_terminator(p,n,used) {
    return hc_terminate_field(p,used,n);
}

requires used<0 || used>n || n>65536;
reads nothing;
modifies nothing;
ensures result== -1;
fn nh_prove_bad_terminator(p,n,used) {return hc_terminate_field(p,used,n);}

requires readable_bytes(p,3);
reads bytes(p,3);
modifies nothing;
ensures result==0 || (result>=100 && result<=599);
ensures (result!=0)==(load8(p)>=49 && load8(p)<=53 && load8(p+1)>=48 && load8(p+1)<=57 && load8(p+2)>=48 && load8(p+2)<=57);
ensures !result || result==100*(load8(p)-48)+10*(load8(p+1)-48)+load8(p+2)-48;
fn nh_prove_status(p) {return hc_status_code(p);}

ensures (result>=0)==(c>=48 && c<=57 && v>=0 && (v<922337203685477580 || (v==922337203685477580 && c<=55)));
ensures result== -1 || (result==v*10+(c-48) && result>=v);
fn nh_prove_content_length(v,c) {return hc_decimal_step(v,c);}

ensures result>= -1 && result<=15;
ensures (result<0)==!((c>=48 && c<=57) || (c>=65 && c<=70) || (c>=97 && c<=102));
ensures result<0 || result==c-48 || result==c-55 || result==c-87;
fn nh_prove_hex_digit(c) {return hc_chunk_digit(c);}

ensures (result>=0)==(n>=0 && n<=0x07ffffffffffffff &&
    ((c>=48 && c<=57) || (c>=65 && c<=70) || (c>=97 && c<=102)));
ensures result== -1 || (result>>4)==n;
ensures result== -1 || ((result&15)==c-48 || (result&15)==c-55 || (result&15)==c-87);
fn nh_prove_chunk_size(n,c) {return hc_chunk_step(n,c);}

requires c>=0 && c<=255;
ensures result==(n>=0 && n<8192 && c!=0 && c!=10 && c!=13);
ensures !result || (n+1>n && n+1<8193);
fn nh_prove_line_octet(n,c) {return hc_line_byte(n,c);}

requires status>=200 && status<=599;
ensures (result== -1)==(length< -1 || (chunked && length>=0)
    || (status==204 && (chunked || length>=0)) || (status==205 && length>0));
ensures result<0 || ((result==0)==(head || status==204 || status==304));
ensures result<=0 || ((result==3)==(chunked!=0));
ensures result<=0 || ((result==2)==(length>=0));
ensures result<=0 || ((result==7)==(length== -1 && !chunked));
fn nh_prove_body_kind(status,head,length,chunked) {
    return hc_body_kind(status,head,length,chunked,1);
}

ensures (result>0)==(available>=1 && available<=16384 && (state==7 || ((state==2 || state==4) && left>0)));
ensures result== -1 || (result>=1 && result<=available && result<=16384);
ensures result<0 || (state==7 && result==available) || (result<=left && (result==left || result==available));
fn nh_prove_body_input(state,left,available) {return hc_body_input(state,left,available);}

requires used>=0 && used<=limit && limit<=67108864 && n>=1 && n<=16384;
requires n<=limit-used;
ensures result==n && used+result<=limit;
ensures used+result<limit+1;
fn nh_prove_body_take(used,limit,n) {return hc_body_take(used,limit,n);}

requires used>=0 && used<=limit && limit<=67108864 && n>=1 && n<=16384;
requires n>limit-used;
ensures result>=0 && result<n && used+result==limit;
ensures result==limit-used && used+result<limit+1;
fn nh_prove_body_overflow(used,limit,n) {return hc_body_take(used,limit,n);}

requires used<0 || used>limit || limit>67108864 || n<=0 || n>16384;
ensures result== -1;
fn nh_prove_body_invalid(used,limit,n) {return hc_body_take(used,limit,n);}

requires writable_bytes(r,48);
reads bytes(r,8),bytes(r+40,8);
modifies bytes(r,8),bytes(r+40,8);
ensures result== -1 && load64(r)==7 && load64(r+40)==message;
fn nh_prove_decoder_error(r,message) {return hc_decode_error(r,message);}

requires writable_bytes(r,8);
reads bytes(r,8);
modifies bytes(r,8);
ensures result==1 && load64(r)==6;
fn nh_prove_decoder_done(r) {return hc_decode_done(r);}

// The final HTTP/2 control flush observes only the contiguous bytes
// already queued by the decoder. Reading this count never schedules DATA.
requires h>0 && readable_bytes(h,192);
requires load64(h+176)>=0 && load64(h+176)<=load64(h+184) && load64(h+184)<=69632;
reads bytes(h+176,16);
modifies nothing;
ensures result==load64(h+184)-load64(h+176);
ensures (result==0)==(load64(h+176)==load64(h+184));
ensures result>=0 && result<=69632;
fn nh_prove_control_size(h) {return h2_pending_size(h);}

requires h>0 && writable_bytes(h,208);
requires load64(h+176)>=0 && load64(h+176)<load64(h+184) && load64(h+184)<=69632;
reads bytes(h+176,16),bytes(h+200,8);
modifies bytes(h+176,16),bytes(h+200,8);
ensures result && !load64(h+176) && !load64(h+184) && !load64(h+200);
fn nh_prove_control_drain(h) {
    let n=h2_pending_size(h);
    return h2_drain(h,n);
}

// The input buffer has a two-word cursor followed by a single TLS
// plaintext. A successful feed advances inside that exact allocation.
requires at>=0 && at<have && have<=16384;
ensures result>0 && result<=16384-at;
ensures at+16>=16 && at+16<16400 && have+16<=16400;
fn nh_prove_h2_suffix(at,have) {return have-at;}

requires at>=0 && at<16384 && left>=1 && left<=16384-at && used>=1 && used<=left;
ensures result==at+used && result>at && result<=16384;
ensures result+16<=16400 && left-used>=0 && left-used<left;
ensures result-at==used && result-at<=left;
fn nh_prove_h2_cursor(at,left,used) {
    return nt_pending_advance(at,left,used);
}
