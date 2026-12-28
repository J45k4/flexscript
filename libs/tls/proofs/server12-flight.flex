// Flight encoding, storage partitioning and server key placement.
import "../server12.flex";

ensures result==((kind==1 && (suite==0xc02f || suite==0xc030 || suite==0xcca8) &&
    ((scheme>=0x0804 && scheme<=0x0806) || scheme==0x0401 || scheme==0x0501 || scheme==0x0601))
    || ((suite==0xc02b || suite==0xc02c || suite==0xcca9) &&
    ((kind==2 && scheme==0x0403) || (kind==4 && scheme==0x0807))));
fn nts12_prove_auth(suite,kind,scheme) {return nts12_auth_ok(suite,kind,scheme);}

// Bound the borrowed ClientHello random and session-ID fields, even if
// called with a shorter handshake than the dispatcher normally admits.
requires n>=0 && n<=262144 && readable_bytes(m,n);
reads bytes(m,n);
modifies nothing;
ensures !result || (n>=47 && n<=131400 && load8(m)==1 && load8(m+4)==3 && load8(m+5)==3);
ensures !result || (load8(m+38)<=32 && 39+load8(m+38)+8<=n);
ensures !result || (load8(m+1)*65536+load8(m+2)*256+load8(m+3)==n-4);
fn nts12_prove_hello(m,n) {return nts12_hello_ok(m,n);}

requires maximum==0x0303 || maximum==0x0304;
requires writable_bytes(p,32);
reads bytes(p,32);
modifies bytes(p+24,8);
ensures result==p;
ensures maximum!=0x0304 || load64(p+24)==0x014452474e574f44;
ensures maximum!=0x0303 || load64(p+24)==old(load64(p+24));
fn nts12_prove_downgrade(p,maximum) {return nts12_downgrade(p,maximum);}

// Every initial ServerHello acknowledges renegotiation and EMS. SNI and
// point formats depend on the full exchange. ALPN selects a single name.
requires alpn>=0 && alpn<=2 && writable_bytes(4096,34);
reads bytes(4096,34);
modifies bytes(4096,34);
ensures result>=9 && result<=34 && 44+32+result<=110;
ensures result==9+4*(sni && !resumed)+6*(points && !resumed)+15*(alpn==1)+9*(alpn==2);
ensures load64(4096)==0x00170000010001ff && load8(4104)==0;
fn nts12_prove_extensions(sni,points,alpn,resumed) {
    return nts12_extensions(4096,1,sni,points,alpn,resumed)-4096;
}

requires writable_bytes(p,34);
reads bytes(p,34);
modifies bytes(p,34);
ensures result==p+34 && load64(p)==0x00170000010001ff && load64(p+8)==0x000b000000000000;
ensures load64(p+16)==0x000b001000000102 && load64(p+24)==0x312f707474680809;
ensures load64(p+26)==0x312e312f70747468;
fn nts12_prove_http11(p) {return nts12_extensions(p,1,1,1,1,0);}

requires writable_bytes(p,18);
reads bytes(p,18);
modifies bytes(p,18);
ensures result==p+18 && load64(p)==0x00170000010001ff;
ensures load64(p+8)==0x0203000500100000 && load64(p+10)==0x3268020300050010;
fn nts12_prove_resumed_h2(p,sni,points) {return nts12_extensions(p,1,sni,points,2,1);}

requires writable_bytes(m,8);
requires (group==29 && n==32) || (group==23 && n==65);
reads bytes(m,8);
modifies bytes(m+4,4);
ensures load8(m+4)==3 && !load8(m+5) && load8(m+6)==group && load8(m+7)==n;
ensures result==4+n && result+64<=133 && 8+result+1024<=1101;
fn nts12_prove_params(m,group,n) {return nts12_params(m,group,n);}

ensures (result!=0)==(at>=7 && at<=262140 && size>=1 && size<=262134 && at+3+size<=262144);
ensures !result || (result==at+3+size && result<=262144 && result>at+3);
fn nts12_prove_cert_end(at,size) {return nts12_cert_end(at,size);}

ensures (result!=0)==(have>=0 && have<=786428 && n>=4 && n<=786432-have);
ensures !result || (result==have+n && result>have && result<=786432);
fn nts12_prove_archive(have,n) {return nts12_grow(have,n);}

// Bound each append to the retained mTLS transcript. The complete
// ClientHello is at most 65536 bytes. CertificateVerify itself is excluded.
requires sh>=53 && sh<=110 && server>=11 && server<=262144;
requires ske>=45 && ske<=1101 && request>=12 && request<=4096;
ensures result>=4 && result<=270336;
fn nts12_prove_flight_bound(sh,server,ske,request) {
    return sh+server+ske+request+4;
}

requires hello>=47 && hello<=65536 && flight>=4 && flight<=270336;
ensures result==hello+flight && result<=335872;
fn nts12_prove_transcript(hello,flight) {
    return nts12_grow(nts12_grow(0,hello),flight);
}

requires prefix>=51 && prefix<=335872 && client>=11 && client<=262144;
ensures result==prefix+client && result<=598016;
fn nts12_prove_client_cert(prefix,client) {return nts12_grow(prefix,client);}

requires prefix>=62 && prefix<=598016 && (cke==37 || cke==70);
ensures result==prefix+cke && result<=598086 && result<=786432;
fn nts12_prove_client_share(prefix,cke) {return nts12_grow(prefix,cke);}

requires n>=1 && n<=270336;
ensures result>=1 && result<=17;
ensures result==((n>>14)+((n&16383)!=0));
fn nts12_prove_records(n) {return nts12_records(n);}

ensures (result!=0)==(n>=1 && n<=270336);
ensures !result || (result==n+5*((n>>14)+((n&16383)!=0)) && result<=270421);
ensures !result || n>16384 || result==n+5;
fn nts12_prove_frames(n) {return nts12_frame_size(n);}

// One full record consumes exactly one five-byte header and 16384
// bytes of input. The final short record consumes all outstanding bytes.
requires n>16384 && n<=270336;
ensures result==16384 && n-result>0 && n-result<n;
fn nts12_prove_frame_step(n) {
    let k=nt12_take(16384,n);
    let records=nts12_records(n);
    let rest=nts12_records(n-k);
    assert records==rest+1;
    return k;
}

requires n>=1 && n<=16384;
ensures result==n+5;
fn nts12_prove_frame_tail(n) {
    let k=nt12_take(16384,n);let left=nts12_frame_size(n-k);
    assert k==n && left==0;
    return nts12_frame_size(n);
}

// ServerHello and server certificate output may borrow the unused
// inbound message area. The archived signature input never aliases it.
requires s>0 && s<=0x7fffffffffffffff-1103872;
reads nothing;
modifies nothing;
ensures result==1103872 && s+result>s;
fn nts12_prove_storage(s) {
    let size=nt12_size();
    let tx=nt12_tx(s);let rx=nt12_rx(s);let random=nt12_random(s);
    let secret=nts12_secret(s);let leaf=nts12_leaf(s);let expected=nt12_expected(s);
    let work=nt12_work(s);let key=nt12_authkey(s);let aead=nt12_aead_work(s);
    let master=nts12_master(s);let sid=nts12_sid(s);let schedule=nt12_schedule(s);
    let transcript=nt12_transcript(s);let snapshot=nt12_snapshot(s);
    let raw=nt12_raw(s);let clear=nt12_clear(s);let wire=nt12_wire(s);
    let msg=nt12_msg(s);let archive=nts12_archive(s);let capacity=nts12_archive_size();
    assert tx+64==rx && rx+64==random && random+32==secret && secret+32==leaf;
    assert leaf+32<=expected && expected+16<=aead && aead+32<=key && key+1088==work;
    assert work+133<=master && master+48==sid && sid+32<=schedule && schedule+256==transcript;
    assert transcript+1024==snapshot && snapshot+1024==raw && work+2560==raw;
    assert raw+16413<=clear && clear+16384==wire && wire+17408==msg;
    assert wire+270421<=archive && msg+262144==archive && archive+capacity==s+size;
    return size;
}

// At one model address with arbitrary previous contents, check all keys,
// IVs and both initial sequence numbers against RFC 5246 client-first
// expansion order. The server reads with the first key in every pair.
requires writable_bytes(4096,2048);
reads bytes(4096,2048);
modifies bytes(4096+16,8),bytes(4096+128,128);
ensures result && !load64(4096+128) && !load64(4096+192);
ensures forall i in 0..16: load8(4096+200+i)==old(load8(4096+1904+i))
    && load8(4096+136+i)==old(load8(4096+1920+i));
ensures forall i in 0..4: load8(4096+232+i)==old(load8(4096+1936+i))
    && load8(4096+168+i)==old(load8(4096+1940+i));
fn nts12_prove_aes128() {
    store64(4096+16,0xc02f);
    return nts12_install(4096,nt12_schedule(4096)+112);
}

requires writable_bytes(4096,2048);
reads bytes(4096,2048);
modifies bytes(4096+16,8),bytes(4096+128,128);
ensures result && !load64(4096+128) && !load64(4096+192);
ensures forall i in 0..32: load8(4096+200+i)==old(load8(4096+1904+i))
    && load8(4096+136+i)==old(load8(4096+1936+i));
ensures forall i in 0..4: load8(4096+232+i)==old(load8(4096+1968+i))
    && load8(4096+168+i)==old(load8(4096+1972+i));
fn nts12_prove_aes256() {
    store64(4096+16,0xc02c);
    return nts12_install(4096,nt12_schedule(4096)+112);
}

requires writable_bytes(4096,2048);
reads bytes(4096,2048);
modifies bytes(4096+16,8),bytes(4096+128,128);
ensures result && !load64(4096+128) && !load64(4096+192);
ensures forall i in 0..32: load8(4096+200+i)==old(load8(4096+1904+i))
    && load8(4096+136+i)==old(load8(4096+1936+i));
ensures forall i in 0..12: load8(4096+232+i)==old(load8(4096+1968+i))
    && load8(4096+168+i)==old(load8(4096+1980+i));
fn nts12_prove_chacha() {
    store64(4096+16,0xcca8);
    return nts12_install(4096,nt12_schedule(4096)+112);
}
