// HTTP/2 server frame, request, response and flow-control contracts.
import "../server.flex";

// The server never advertises SETTINGS_ENABLE_PUSH. Verify all five
// settings, the length, frame type, flags and connection stream id.
requires writable_bytes(4096,39);
reads bytes(4096,39);
modifies bytes(4096,39);
ensures result==39 && load8(4096)==0 && load8(4097)==0 && load8(4098)==30;
ensures load8(4099)==4 && (forall k in 0..5: load8(4100+k)==0);
ensures load8(4105)==0 && load8(4106)==1;
ensures forall k in 0..4: load8(4111+6*k)==0 && load8(4112+6*k)==3+k;
fn h2s_prove_preface() {
    let n=h2s_preface(4096);
    let table=cr_load32be(4107);let streams=cr_load32be(4113);
    let window=cr_load32be(4119);let frame=cr_load32be(4125);let list=cr_load32be(4131);
    assert table==4096 && streams==16 && window==65535 && frame==16384 && list==16384;
    return n;
}

requires key>=0 && key<=65535 && value>=0 && value<=0xffffffff;
ensures (result==1)==((key==2 && value>1) || (key==5 && (value<16384 || value>0xffffff)));
ensures (result==3)==(key==4 && value>0x7fffffff);
ensures result==0 || result==1 || result==3;
fn h2s_prove_setting(key,value) {return h2s_setting_error(key,value);}

// A SETTINGS preface, its exact ACK and our ACK of the peer preface.
// No input payload address is mapped for either empty frame.
requires writable_bytes(4096,521);
reads bytes(4096,521);
modifies bytes(4112,16),bytes(4280,8),bytes(4608,9);
ensures result==1 && load64(4112)==1 && load64(4120)==1 && load64(4280)==9;
ensures load8(4611)==4 && load8(4612)==1;
ensures forall k in 0..3: load8(4608+k)==0;
ensures forall k in 0..4: load8(4613+k)==0;
fn h2s_prove_ack() {
    store64(4112,0);store64(4120,0);store64(4280,0);
    let first=h2s_settings(4096,0,0,0);
    assert first && load64(4280)==9 && !load64(4120);
    return h2s_settings(4096,0,0,1);
}

// The only legal next frame before any SETTINGS is a non-ACK SETTINGS
// on stream zero, with payload divisible by six and within frame bounds.
requires writable_bytes(4096,529) && readable_bytes(8192,9);
reads bytes(4096,529),bytes(8192,9);
modifies bytes(4104,16),bytes(4280,8),bytes(4608,17),bytes(4312,8);
ensures result || (load64(4280)==17 && (load64(4104)==1 || load64(4104)==6));
ensures !result || (!load64(4104) && !load64(4280));
fn h2s_prove_first_header() {
    store64(4104,0);store64(4112,0);store64(4280,0);
    let n=h2c_length(8192);let id=h2c_id(8197);
    let ok=h2s_check_header(4096,8192);
    assert ok==(load8(8195)==4 && !(load8(8196)&1) && !id && n<=16384 && n%6==0);
    return ok;
}

// On continuation a reserved stream-id bit is ignored, but even a
// well-formed extension frame on that stream is forbidden.
requires writable_bytes(4096,529) && readable_bytes(8192,9);
requires pending>0 && pending<=0x7fffffff;
reads bytes(4096,529),bytes(8192,9);
modifies bytes(4104,16),bytes(4232,8),bytes(4280,8),bytes(4608,17),bytes(4312,8);
ensures result || (load64(4280)==17 && (load64(4104)==1 || load64(4104)==6));
ensures !result || (!load64(4104) && !load64(4280) && load8(8195)==9);
fn h2s_prove_continuation(pending) {
    store64(4104,0);store64(4112,1);store64(4232,pending);store64(4280,0);
    let n=h2c_length(8192);let id=h2c_id(8197);
    let ok=h2s_check_header(4096,8192);
    assert ok==(load8(8195)==9 && pending==id && n<=16384);
    return ok;
}

ensures result==((kind==1 && !(id&1)) || (id && (kind==0 || kind==3 || kind==8)
    && (!(id&1) || id>last)));
fn h2s_prove_idle(kind,id,last) {return h2s_idle(kind,id,last);}

// The wire prefix and padding do not enter the compressed block. Preserve
// the initial END_STREAM flag and the self-dependency error across frames.
requires writable_bytes(4096,176) && writable_bytes(94208,32);
requires writable_bytes(360448,22) && readable_bytes(364544,16);
reads bytes(4096,176),bytes(94208,32),bytes(360448,22),bytes(364544,16);
modifies bytes(4232,40),bytes(94208,32),bytes(360448,1);
ensures result==1 && load64(4232)==1 && load64(4240)==41 && load64(4248)==32 && load64(4256)==2;
ensures forall k in 0..16: load8(94208+k)==load8(360454+k) && load8(94224+k)==load8(364544+k);
fn h2s_prove_fragments() {
    store8(360448,4);
    let dependency=h2c_id(360449);
    let first=h2s_headers(4096,1,360448,26,1,41);
    assert first && load64(4248)==16 && load64(4256)==1;
    let second=h2s_headers(4096,1,364544,16,9,40);
    assert load64(4264)==(dependency==1);
    return second;
}

requires writable_bytes(4096,529) && readable_bytes(8192,8);
reads bytes(4096,529),bytes(8192,8);
modifies bytes(4280,8),bytes(4608,17);
ensures result==1 && load64(4280)==17;
ensures load8(4608)==0 && load8(4609)==0 && load8(4610)==8 && load8(4611)==6 && load8(4612)==1;
ensures forall k in 0..4: load8(4613+k)==0;
ensures forall k in 0..8: load8(4617+k)==load8(8192+k);
fn h2s_prove_ping(flags) {
    store64(4280,0);
    return h2s_ping(4096,8192,flags&254);
}

requires flags&1;
reads nothing;
modifies nothing;
ensures result==1;
fn h2s_prove_ping_ack(p,flags) {return h2s_ping(0,p,flags);}

// Failure emits one GOAWAY naming the highest observed peer stream.
// Subsequent failures cannot overwrite either the code or queued bytes.
requires writable_bytes(4096,529) && code>0 && code<=0xffffffff;
requires load64(4144)>=0 && load64(4144)<=0x7fffffff;
reads bytes(4096,529);
modifies bytes(4104,8),bytes(4280,8),bytes(4312,8),bytes(4608,17);
ensures result==1 && load64(4104)==code && load64(4280)==17 && load64(4312)==1;
ensures load8(4611)==7 && (forall k in 0..5: load8(4612+k)==0);
fn h2s_prove_failure(code,again) {
    store64(4104,0);store64(4280,0);
    let first=h2s_fail(4096,code);let second=h2s_fail(4096,again);
    let size=h2c_length(4608);let last=cr_load32be(4617);let reason=cr_load32be(4621);
    assert !first && !second && size==8 && last==load64(4144) && reason==code;
    return h2_server_failed(4096);
}

requires writable_bytes(4096,529) && load64(4136)>=0 && load64(4136)<=0x7fffffff;
requires last>=0 && last<=0x7fffffff;
reads bytes(4096,529);
modifies bytes(4104,8),bytes(4128,16),bytes(4280,8),bytes(4312,8),bytes(4608,17);
ensures result==(last<=old(load64(4136)) && (!(last&1) || last==0x7fffffff));
ensures !result || (load64(4128)==1 && load64(4136)==last && !load64(4104) && !load64(4280));
ensures result || (load64(4104)==1 && load64(4280)==17 && load64(4136)==old(load64(4136)));
fn h2s_prove_goaway(last) {
    store64(4104,0);store64(4280,0);
    return h2s_peer_shutdown(4096,last);
}

requires writable_bytes(4096,527) && id>=1 && id<=0x7fffffff;
reads bytes(4096,527);
modifies bytes(4280,8),bytes(4608,15);
ensures result==1 && load64(4280)==15 && load8(4611)==1 && load8(4612)==4;
ensures load8(4617)==32 && load8(4618)==8 && load8(4619)==3;
ensures load8(4620)==49 && load8(4621)==48 && load8(4622)==48;
fn h2s_prove_continue(id) {
    store64(4280,0);
    let ok=h2s_continue(4096,id);
    let stream=cr_load32be(4613);let size=h2c_length(4608);
    assert stream==id && size==6;
    return ok;
}

// The connection keeps frame bytes, a partial header block and the
// response encoder disjoint. The two encoder arenas cannot overlap.
requires i>=0 && i<16;
ensures result>=4352 && result+8<=4480;
fn h2s_prove_layout(i) {
    let slot=h2s_slot(4096,i);
    let frame=h2s_input(4096);let block=h2s_block(4096);let t=h2s_encoder(4096);
    let enc=h2c_fields(t,0);let names=h2c_fields(t,1);
    assert 4480+8*i+8<=4608 && 4608+69632<=frame;
    assert frame+16393<=block && block+262144<=t;
    assert t+160<=enc && enc+65536<=names;
    let size=h2s_storage();
    assert names+65536<=4096+size;
    return slot;
}

// A stream can replace its own reserved capacity. All fifteen other
// streams can retain a full GiB each. Even a larger caller budget cannot
// cause signed addition to wrap or return a negative accepted total.
requires other>=0 && other<=16106127360 && size>=0 && size<=1073741824;
ensures result==other+size && result>=0 && result<=17179869184;
fn h2s_prove_connection_max(other,size) {return other+size;}

requires prior>=0 && prior<=1073741824 && used>=prior && used<=17179869184;
requires used-prior<=16106127360 && used<=budget;
requires size>=0 && size<=1073741824 && used-prior+size<=budget;
ensures result==used-prior+size;
ensures result>=0 && result<=17179869184;
fn h2s_prove_total(used,prior,size,budget) {
    let expected=h2s_prove_connection_max(used-prior,size);
    let next=h2s_total(used,prior,size,budget);
    assert next==expected;
    return next;
}

requires prior<0 || prior>1073741824 || used<prior || used>budget || size<0
    || size>1073741824 || used-prior>16106127360 || used-prior+size>budget;
ensures result== -1;
fn h2s_prove_over_budget(used,prior,size,budget) {return h2s_total(used,prior,size,budget);}

requires prior<0 || prior>=want || want>limit || limit>1073741824 || want>available;
ensures result== -1;
fn h2s_prove_bad_capacity(prior,want,limit,available,end) {
    return h2s_capacity(prior,want,limit,available,end);
}

requires prior>=0 && prior<want && want<=limit && limit<=1073741824 && want<=available;
requires end || prior*2<want;
ensures result==want && result>=1 && result+1<=1073741825;
fn h2s_prove_exact_capacity(prior,want,limit,available,end) {
    return h2s_capacity(prior,want,limit,available,end);
}

requires prior>=0 && prior<want && want<=limit && limit<=1073741824 && want<=available;
requires prior*2>=want && prior*2<=limit && prior*2<=available;
ensures result==prior*2 && result>=want && result<=limit && result<=available;
fn h2s_prove_double(prior,want,limit,available) {return h2s_capacity(prior,want,limit,available,0);}

requires prior>=0 && prior<want && want<=limit && limit<=1073741824 && want<=available;
requires prior*2>=want && prior*2>limit && limit<=available;
ensures result==limit;
fn h2s_prove_body_cap(prior,want,limit,available) {return h2s_capacity(prior,want,limit,available,0);}

requires prior>=0 && prior<want && want<=limit && limit<=1073741824 && want<=available;
requires prior*2>=want && prior*2>limit && available<limit;
ensures result==available;
fn h2s_prove_both_caps(prior,want,limit,available) {return h2s_capacity(prior,want,limit,available,0);}

requires prior>=0 && prior<want && want<=limit && limit<=1073741824 && want<=available;
requires prior*2>=want && prior*2<=limit && prior*2>available;
ensures result==available;
fn h2s_prove_budget_cap(prior,want,limit,available) {return h2s_capacity(prior,want,limit,available,0);}

requires writable_bytes(h,224) && h>0 && load64(h+88)>=0 && load64(h+88)<=load64(h+64);
reads bytes(h,224);
modifies bytes(h+64,8);
ensures result==(!load64(h+8) && !load64(h+216) && limit>=load64(h+88));
ensures load64(h+88)<=load64(h+64);
ensures result || load64(h+64)==old(load64(h+64));
ensures !result || load64(h+64)==limit;
fn h2s_prove_budget(h,limit) {return h2_server_budget(h,limit);}

// The first byte beyond a stream's replacement allowance is rejected
// before any request bytes are released or response bytes are read.
requires writable_bytes(4096,96) && writable_bytes(8192,80);
reads bytes(4096,96),bytes(8192,80);
modifies bytes(8264,8),bytes(4184,8),bytes(4160,8);
ensures !result && load64(8264)==8 && load64(4184)==12 && load64(4160)==16;
fn h2s_prove_denied(p) {
    store64(8264,8);store64(4184,12);store64(4160,16);
    return h2s_replace(4096,8192,13,p,13);
}

// An exact-capacity replacement writes the binary bytes and sentinel
// into the current mapping. No second reservation is required.
requires writable_bytes(4096,96) && writable_bytes(8192,80);
requires writable_bytes(12288,17) && readable_bytes(16384,16);
requires used>=16 && used<=1073741824;
reads bytes(4096,96),bytes(8192,80),bytes(12288,17),bytes(16384,16);
modifies bytes(4160,8),bytes(4184,8),bytes(8224,16),bytes(8264,8),bytes(12288,17);
ensures result==1 && load64(4184)==used;
ensures load64(8224)==12288 && load64(8232)==16 && load64(8264)==16 && !load8(12304);
ensures forall k in 0..16: load8(12288+k)==load8(16384+k);
fn h2s_prove_replace(used) {
    store64(4160,used);store64(4184,used);
    store64(8224,12288);store64(8264,16);
    return h2s_replace(4096,8192,16,16384,16);
}

ensures (result>=0)==(at>=0 && at<=8192 && n>=0 && n<=8192-at);
ensures result== -1 || (result==at+n && result>=at && result<=8192 && result+1<=65536);
fn h2s_prove_header_bound(at,n) {return h2s_header_end(at,n);}

requires limit>=0 && limit<=1073741824 && used>=0 && used<=limit;
requires expected>= -1 && n>=0 && n<=16384;
ensures (result==8)==(used+n>limit || expected>limit);
ensures result || (used+n<=limit && expected<=limit);
ensures result || expected== -1 || (used+n<=expected && (!end || used+n==expected));
ensures result!=1 || (expected>=0 && (used+n>expected || (end && used+n!=expected)));
ensures result==0 || result==1 || result==8;
fn h2s_prove_body(expected,used,n,limit,end) {return h2s_body_error(expected,used,n,limit,end);}

ensures (result>=0)==(status>=200 && status<=599 && n>=0 && n<=1073741824);
ensures result== -1 || (result>=0 && result<=n);
ensures result== -1 || (result==0)==(head || status==204 || status==205 || status==304 || !n);
ensures result<=0 || result==n;
fn h2s_prove_payload(status,head,n) {return h2s_payload(status,head,n);}

requires c>=0 && c<=255;
ensures !result || (c>=33 && c<=126 && c!=35 && c!=37 && c!=92);
ensures c!=47 || result;
ensures c!=63 || result;
fn h2s_prove_path_byte(c) {return h2s_path_byte(c);}

requires readable_bytes(p,2);
reads bytes(p,2);
modifies nothing;
ensures result==(((load8(p)>=48 && load8(p)<=57)
    || ((load8(p)|32)>=97 && (load8(p)|32)<=102))
    && ((load8(p+1)>=48 && load8(p+1)<=57) || ((load8(p+1)|32)>=97 && (load8(p+1)|32)<=102)));
fn h2s_prove_escape(p) {return h2s_escape(p);}

requires c>=0 && c<=255;
ensures !result || (c>=33 && c<=126 && c!=58);
ensures !result || !lower || c<65 || c>90;
ensures (c<65 || c>90) || result==!lower;
fn h2s_prove_token(c,lower) {return h2s_token_byte(c,lower);}
