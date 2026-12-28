// Source-level obligations for the executable TLS 1.3 server. The shared
// record and digest routines have additional contracts in v13.flex.
import "../server13.flex";

// Neither a failed cache check nor a request for both resumption and
// mutual authentication can select a handshake. Only a client-authenticated
// path may enter phase 4, and that path can never start in phase 6.
ensures (result==4)==(trust!=0 && !cache && selected==0);
ensures (result==6)==(!trust && (selected==0 || (cache && selected>0 && selected<=65536)));
ensures result==0 || result==4 || result==6;
fn nts13_prove_initial(trust,cache,selected) {return nts13_initial(trust,cache,selected);}

// No legacy RSA scheme or EC curve substitution in CertificateVerify.
ensures result==((kind==1 && (scheme==0x0804 || scheme==0x0805 || scheme==0x0806)) ||
    (kind==2 && scheme==0x0403) || (kind==4 && scheme==0x0807));
fn nts13_prove_signature(kind,scheme) {return nts13_auth_ok(kind,scheme);}

ensures (result==32)==(group==29);
ensures (result==65)==(group==23);
ensures result==0 || result==32 || result==65;
fn nts13_prove_group(group) {return nts13_share_size(group);}

// This part of ServerHello starts after the extension length word.
// Check the actual version, group and both nested vector lengths.
requires (group==23 || group==29) && writable_bytes(p,14);
reads bytes(p,14);
modifies bytes(p,14);
ensures result==p+14 && load8(p)==0 && load8(p+1)==43 && load8(p+2)==0 && load8(p+3)==2;
ensures load8(p+4)==3 && load8(p+5)==4 && load8(p+6)==0 && load8(p+7)==51;
ensures load8(p+8)==0 && load8(p+9)==load8(p+13)+4;
ensures load8(p+10)==0 && load8(p+11)==group && load8(p+12)==0;
ensures (group==29 && load8(p+13)==32) || (group==23 && load8(p+13)==65);
fn nts13_prove_key_fields(p,group) {return nts13_key_fields(p,group);}

// An absent PSK occupies no bytes. Every positive selection writes
// precisely one zero-based, big-endian uint16 index after the share.
requires writable_bytes(p,6) && selected>=0 && selected<=65536;
reads bytes(p,6);
modifies bytes(p,6);
ensures (result==p)==(selected==0);
ensures selected || (forall i in 0..6: load8(p+i)==old(load8(p+i)));
ensures !selected || (result==p+6 && !load8(p) && load8(p+1)==41 && !load8(p+2) && load8(p+3)==2);
ensures !selected || ((load8(p+4)<<8)|load8(p+5))==selected-1;
fn nts13_prove_psk_index(p,selected) {return nts13_select_psk(p,selected);}

// The wire length includes header, content type and tag. There must be
// room before appending, and no part of the queue may have been drained.
ensures (result!=0)==(offset==0 && n>=1 && n<=16384 && count>=0 && count<=270314-n);
ensures !result || (result==n+22 && count+result<=270336 && result<=16406);
fn nts13_prove_wire_room(offset,count,n) {return nts13_wire_room(offset,count,n);}

// A positive result reserves the entry's length and its two trailing
// extension bytes as well as the entire certificate. Inputs are unbounded.
ensures (result!=0)==(at>=8 && at<=262138 && n>=1 && n<=262131 && at+5+n<=262144);
ensures !result || (result==at+5+n && result<=262144 && result>at+5 && n<=0xffffff);
fn nts13_prove_entry_end(at,n) {return nts13_entry_end(at,n);}

requires writable_bytes(m,8) && n>=14 && n<=262144;
reads bytes(m,8);
modifies bytes(m,8);
ensures result==n && load8(m)==11 && !load8(m+4);
ensures ((load8(m+1)<<16)|(load8(m+2)<<8)|load8(m+3))==n-4;
ensures ((load8(m+5)<<16)|(load8(m+6)<<8)|load8(m+7))==n-8;
fn nts13_prove_list_header(m,n) {return nts13_list_header(m,n);}

// A ticket is a separate application-epoch handshake and may never
// overrun the 256-byte staging slot or include a second message.
requires readable_bytes(p,4);
reads bytes(p,4);
modifies nothing;
ensures result==(n>=18 && n<=256 && load8(p)==4 &&
    ((load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3))==n-4);
fn nts13_prove_ticket(p,n) {return nts13_ticket_ok(p,n);}

// Exact server dispatch policy. A client cannot send a ticket or a
// CertificateRequest. Key changes require the last byte in a record.
ensures result==((phase==4 && type==11 && n>=14 && n<=262144) ||
    (phase==5 && type==15 && n>=9 && n<=1032) ||
    (phase==6 && type==20 && last!=0 && ((d==32 && n==36) || (d==48 && n==52))) ||
    (phase==8 && type==24 && last!=0 && n==5));
ensures !result || (n>=5 && n<=262144);
fn nts13_prove_dispatch(phase,type,n,d,last) {
    return nts13_allowed(phase,type,n,d) && nt13_boundary(type,last);
}

// Prove the production state write. No invalid check can expose a phase
// transition, even for an otherwise expected message.
requires writable_bytes(s,8);
reads bytes(s,8);
modifies bytes(s,8);
ensures !result || valid!=0;
ensures result || load64(s)==old(load64(s));
ensures !result || ((old(load64(s))==4 && type==11 && load64(s)==5) ||
    (old(load64(s))==5 && type==15 && load64(s)==6) ||
    (old(load64(s))==6 && type==20 && load64(s)==8) ||
    (old(load64(s))==8 && type==24 && load64(s)==8));
ensures (old(load64(s))!=8 && load64(s)==8)==(old(load64(s))==6 && type==20 && valid);
fn nts13_prove_advance(s,type,valid) {return nts13_advance(s,type,valid);}

ensures result==(version==0x0303 && ((phase>=4 && phase<=6 && type==20 && n==1) ||
    (((phase>=4 && phase<=6) || phase==8) && type==23 && n>=17 && n<=16401)));
ensures !result || (n>0 && n+5<=17408);
ensures !result || type!=23 || (n-16>=1 && n-16<=16385);
fn nts13_prove_header(phase,type,version,n) {return nts13_header_ok(phase,type,version,n);}

requires readable_bytes(s,80);
reads bytes(s,80);
modifies nothing;
ensures result==(!load64(s+32) && !load64(s+64) && !load64(s+72));
fn nts13_prove_accepting(s) {return nts13_accepting(s);}

// Public metadata is invisible during both client authentication and
// resumption, even after the provisional fingerprint or index is known.
requires readable_bytes(s,160);
reads bytes(s,160);
modifies nothing;
ensures result==(load64(s)==8 && load64(s+104)!=0);
fn nts13_prove_metadata(s) {
    let p=nts13_fingerprint(s);
    assert (p!=0)==(load64(s)==8 && load64(s+96)!=0);
    assert !p || p==s+128;
    return nts13_resumed(s);
}

// Erase the entire PSK or saved master, including the tail unused by
// SHA-256. The fingerprint and ephemeral scalar must remain untouched.
requires writable_bytes(s,240);
reads bytes(s,240);
modifies bytes(s+160,48);
ensures forall i in 0..48: load8(s+160+i)==0;
fn nts13_prove_forget_saved(s) {return nts13_forget_saved(s);}

// Exclusive ends of the server-only storage, including the largest
// flight, handshake message, key schedule, ticket and client public key.
requires s>0 && s<=0x7fffffffffffffff-860160;
ensures result==860160;
fn nts13_prove_layout(s) {
    let leaf=nts13_leaf(s);let saved=nts13_saved(s);let private=nts13_private(s);
    let tx=ct13_tx(s);let master=ct13_master(s);let secret=nt13_secret(tx);
    let app=nt13_app(s);let shared=nt13_shared(s);let transcript=ct13_transcript(s);
    let work=ct13_work(s);let raw=ct13_raw(s);let clear=ct13_clear(s);
    let stage=ct13_stage(s);let msg=ct13_msg(s);let wire=ct13_wire(s);
    let certs=ct13_certs(s);let size=ct13_size();
    assert s+128<=leaf && leaf+32<=saved && saved+48<=private && private+32<=tx;
    assert master+48<=secret && app+96<=s+800 && shared+32<=transcript;
    assert work+384<=raw && raw+16406<=clear && clear+16385<=stage;
    assert stage+256<=msg && msg+262144<=wire && wire+270336<=certs;
    assert certs+1088<=s+size;
    return size;
}

// A negotiated view never authorizes a share outside ClientHello. The
// fixed base here leaves the complete message and share pointer symbolic.
requires n>=0 && n<=262144 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures !result || (n>=47 && n<=65536 && load8(4096)==1 && load8(4100)==3 && load8(4101)==3);
ensures !result || ((load8(4097)<<16)|(load8(4098)<<8)|load8(4099))==n-4;
ensures !result || (load8(4134)<=32 && 47+load8(4134)<=n && share>=4143+load8(4134));
ensures !result || group==23 || group==29;
ensures !result || group!=23 || share<=4096+n-65;
ensures !result || group!=29 || share<=4096+n-32;
fn nts13_prove_hello(n,group,share) {return nts13_hello_ok(4096,n,group,share);}

// All six legal EncryptedExtensions layouts, with exact-sized destinations.
requires writable_bytes(m,6);
reads bytes(m,6);
modifies bytes(m,6);
ensures result==6 && load8(m)==8 && !load8(m+1) && !load8(m+2) && load8(m+3)==2;
ensures !load8(m+4) && !load8(m+5);
fn nts13_prove_empty(m) {return nts13_extensions(m,0,0);}

requires writable_bytes(m,10);
reads bytes(m,10);
modifies bytes(m,10);
ensures result==10 && load8(m)==8 && !load8(m+1) && !load8(m+2) && load8(m+3)==6;
ensures !load8(m+4) && load8(m+5)==4 && (forall i in 0..4: !load8(m+6+i));
fn nts13_prove_sni(m) {return nts13_extensions(m,1,0);}

requires writable_bytes(m,21);
reads bytes(m,21);
modifies bytes(m,21);
ensures result==21 && load8(m)==8 && !load8(m+1) && !load8(m+2) && load8(m+3)==17;
ensures !load8(m+4) && load8(m+5)==15 && load8(m+7)==16 && load64(m+13)==0x312e312f70747468;
fn nts13_prove_http11_only(m) {return nts13_extensions(m,0,1);}

requires writable_bytes(m,19);
reads bytes(m,19);
modifies bytes(m,19);
ensures result==19 && load8(m)==8 && !load8(m+1) && !load8(m+2) && load8(m+3)==15;
ensures !load8(m+4) && load8(m+5)==13 && (forall i in 0..4: !load8(m+6+i));
ensures load8(m+11)==16 && load8(m+16)==2 && load8(m+17)==104 && load8(m+18)==50;
fn nts13_prove_sni_h2(m) {return nts13_extensions(m,1,2);}

// The two possible ALPN payloads contain the one selected protocol.
requires writable_bytes(m,25);
reads bytes(m,25);
modifies bytes(m,25);
ensures load8(m)==8 && !load8(m+1) && !load8(m+2) && load8(m+3)==21;
ensures !load8(m+4) && load8(m+5)==19 && (forall i in 0..4: !load8(m+6+i));
ensures result==25 && !load8(m+10) && load8(m+11)==16 && !load8(m+12) && load8(m+13)==11;
ensures !load8(m+14) && load8(m+15)==9 && load8(m+16)==8 && load64(m+17)==0x312e312f70747468;
fn nts13_prove_http11(m) {return nts13_extensions(m,1,1);}

requires writable_bytes(m,15);
reads bytes(m,15);
modifies bytes(m,15);
ensures load8(m)==8 && !load8(m+1) && !load8(m+2) && load8(m+3)==11;
ensures !load8(m+4) && load8(m+5)==9;
ensures result==15 && !load8(m+6) && load8(m+7)==16 && !load8(m+8) && load8(m+9)==5;
ensures !load8(m+10) && load8(m+11)==3 && load8(m+12)==2 && load8(m+13)==104 && load8(m+14)==50;
fn nts13_prove_h2(m) {return nts13_extensions(m,0,2);}

// Four untrusted header bytes alone determine how much handshake buffer
// may be filled. In particular a length that would cross the arena dies
// here before any body is copied.
requires readable_bytes(m,4);
reads bytes(m,4);
modifies nothing;
ensures !result || result==4+((load8(m+1)<<16)|(load8(m+2)<<8)|load8(m+3));
ensures !result || (result>=5 && result<=262144);
ensures !result || (phase==4 && load8(m)==11 && result>=14) ||
    (phase==5 && load8(m)==15 && result>=9 && result<=1032) ||
    (phase==6 && load8(m)==20 && result==d+4 && (d==32 || d==48)) ||
    (phase==8 && load8(m)==24 && result==5);
fn nts13_prove_message_need(phase,m,d) {return nts13_message_need(phase,m,d);}

requires readable_bytes(p,5);
reads bytes(p,5);
modifies nothing;
ensures !result || (load8(p+1)==3 && load8(p+2)==3 && result==5+((load8(p+3)<<8)|load8(p+4)));
ensures !result || (load8(p)==20 && result==6 && phase>=4 && phase<=6) ||
    (load8(p)==23 && result>=22 && result<=16406);
fn nts13_prove_record_need(phase,p) {return nts13_record_need(phase,p);}

// The minimum used by both feed loops and the sender makes progress
// while preserving the offset within the supplied prefix and destination.
requires have>=0 && have<need && need<=262144 && remaining>=1 && remaining<=need-have;
ensures result==remaining && result>0 && result<=need-have;
fn nts13_prove_progress(have,need,remaining) {return nt13_take(have,need,remaining);}

requires have>=0 && have<need && need<=262144 && remaining>need-have;
ensures result==need-have && result>0 && result<remaining;
fn nts13_prove_fill(have,need,remaining) {return nt13_take(have,need,remaining);}

// Include the optional compatibility CCS, PSK selection and client
// CertificateRequest even though not every handshake sends all of them.
requires sid>=0 && sid<=32 && (group==23 || group==29);
requires ext>=6 && ext<=25 && request>=0 && request<=4096;
ensures result>0 && result<=4337;
fn nts13_prove_flight_head(sid,group,ext,request) {
    let hello=44+sid+14+nts13_share_size(group)+6;
    assert hello>=96 && hello<=161;
    let total=ct13_record_size(hello,0)+ct13_record_size(1,0);
    return total+ct13_record_size(ext,1)+ct13_record_size(request,1);
}

requires cert>=0 && cert<=262144;
ensures result>=0 && result<=262496;
fn nts13_prove_flight_certificate(cert) {
    let records=(cert+16383)>>14;
    assert records>=0 && records<=16;
    return cert+22*records;
}

requires head>=1 && head<=4337 && chain>=0 && chain<=262496;
requires signature>=0 && signature<=1024 && (d==32 || d==48);
ensures result>0 && result<=270336;
fn nts13_prove_flight_size(head,chain,signature,d) {
    return head+chain+ct13_record_size(8+signature,1)+ct13_record_size(4+d,1);
}
