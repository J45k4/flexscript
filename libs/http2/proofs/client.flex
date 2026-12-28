// Contracts over the production HTTP/2 client, not a second wire model.
// Fixed addresses in multi-buffer proofs describe disjoint symbolic storage.
import "../client.flex";

// All 24 length bits, flag and type bytes and 31 stream-id bits survive
// framing. The reserved bit is never sent. The inverse ignores it.
requires writable_bytes(p,9) && n>=0 && n<=0xffffff;
requires kind>=0 && kind<=255 && flags>=0 && flags<=255 && id>=0 && id<=0x7fffffff;
reads bytes(p,9);
modifies bytes(p,9);
ensures result==p+9 && load8(p+3)==kind && load8(p+4)==flags;
ensures load8(p)==n>>16 && load8(p+1)==((n>>8)&255) && load8(p+2)==(n&255);
ensures load8(p+5)==id>>24 && load8(p+6)==((id>>16)&255);
ensures load8(p+7)==((id>>8)&255) && load8(p+8)==(id&255);
fn h2c_prove_frame(p,n,kind,flags,id) {
    let out=h2c_frame(p,n,kind,flags,id);
    let size=h2c_length(p);let stream=h2c_id(p+5);
    assert size==n && stream==id && load8(p+5)<128;
    return out;
}

requires readable_bytes(p,4);
reads bytes(p,4);
modifies nothing;
ensures result>=0 && result<=0x7fffffff;
ensures result==((load8(p)&127)<<24)+(load8(p+1)<<16)+(load8(p+2)<<8)+load8(p+3);
fn h2c_prove_reserved(p) {return h2c_id(p);}

requires writable_bytes(4096,69);
reads bytes(4096,69);
modifies bytes(4096,69);
ensures result==69;
ensures load64(4096)==0x5448202a20495250 && load64(4104)==0x0a0d302e322f5054 && load64(4112)==0x0a0d0a0d4d530a0d;
ensures load8(4120)==0 && load8(4121)==0 && load8(4122)==36 && load8(4123)==4;
ensures load8(4124)==0 && load8(4125)==0 && load8(4126)==0 && load8(4127)==0 && load8(4128)==0;
ensures forall k in 0..6: load8(4129+6*k)==0 && load8(4130+6*k)==k+1;
fn h2c_prove_preface() {
    let size=h2c_preface(4096);
    let table=cr_load32be(4131);let push=cr_load32be(4137);let streams=cr_load32be(4143);
    let window=cr_load32be(4149);let frame=cr_load32be(4155);let list=cr_load32be(4161);
    assert table==4096 && push==0 && streams==0;
    assert window==65535 && frame==16384 && list==65536;
    return size;
}

ensures result==((!started && kind==4 && !(flags&1) && !id)
    || (started && continuing && kind==9 && id==continuing)
    || (started && !continuing && kind!=9));
fn h2c_prove_sequence(started,continuing,kind,flags,id) {
    return h2c_sequence(started,continuing,kind,flags,id);
}

requires kind>=0 && kind<=255 && flags>=0 && flags<=255 && id>=0 && id<=0x7fffffff;
ensures result==0 || result==1 || result==6 || result== -6;
ensures result!= -6 || (kind==2 && n!=5 && id);
ensures result || (n>=0 && n<=16384 && kind!=5);
ensures result || (kind>3 && kind!=9) || id;
ensures result || kind!=4 || (!id && n%6==0 && (!(flags&1) || !n));
ensures result || kind!=6 || (!id && n==8);
ensures result || kind!=7 || (!id && n>=8);
ensures result || (kind!=3 && kind!=8) || n==4;
ensures result || kind!=2 || n==5;
ensures kind<=9 || n<0 || n>16384 || !result;
fn h2c_prove_shape(n,kind,flags,id) {
    let code=h2c_shape(n,kind,flags,id);
    let prefix=h2c_prefix(kind,flags);
    assert code || (prefix>=0 && prefix<=6 && prefix<=n);
    assert code || (kind!=0 && kind!=1) || !(flags&8) || n>=1;
    assert code || kind!=1 || !(flags&32) || (prefix>=5 && prefix<=n);
    return code;
}

ensures result==(id!=0 && (kind==0 || kind==1 || kind==3 || kind==8)
    && ((id&1)==0 || id>last));
fn h2c_prove_idle(kind,id,last) {return h2c_idle(kind,id,last);}

ensures (result>=0)==(n>=0 && n<=16384 && prefix>=0 && prefix<=n && padding>=0 && padding<=n-prefix);
ensures result== -1 || (result>=0 && result<=16384 && result==n-prefix-padding);
ensures result<0 || result<=n-prefix;
fn h2c_prove_fragment(n,prefix,padding) {return h2c_fragment(n,prefix,padding);}

ensures result==(used>=0 && used<=262144 && n>=0 && n<=262144-used && frames>=0 && frames<256);
ensures !result || (used+n>=used && used+n<=262144 && frames+1<=256);
fn h2c_prove_block(used,n,frames) {return h2c_block_fits(used,n,frames);}

ensures (result>0)==(used>=0 && used<total && total<=16393 && left>0);
ensures result>=0 && result<=16393;
ensures !result || (result<=left && used+result>used && used+result<=total);
ensures !result || result==left || used+result==total;
fn h2c_prove_input(used,total,left) {return h2c_take(used,total,left);}

requires key>=0 && key<=65535 && value>=0 && value<=0xffffffff;
ensures (result==1)==((key==2 && value) || (key==5 && (value<16384 || value>0xffffff)));
ensures (result==3)==(key==4 && value>0x7fffffff);
ensures result==0 || result==1 || result==3;
fn h2c_prove_settings(key,value) {return h2c_setting_error(key,value);}

requires previous>=0 && previous<=0x7fffffff;
ensures result==(last>=0 && last<=previous && (!last || (last&1)==1));
fn h2c_prove_goaway_order(previous,last) {return h2c_last_ok(previous,last);}

// SETTINGS deltas and WINDOW_UPDATE calculations are signed. A negative
// stream window is permitted, but arithmetic cannot wrap or cross 2^31-1.
requires window>= -2147483647 && window<=2147483647;
requires before>=0 && before<=2147483647 && after>=0 && after<=2147483647;
ensures (result== -2147483648)==(window+after-before< -2147483647 || window+after-before>2147483647);
ensures result== -2147483648 || (result==window+after-before && result>= -2147483647 && result<=2147483647);
fn h2c_prove_resize(window,before,after) {return h2c_resize(window,before,after);}

ensures (result!= -2147483648)==(inc>0 && inc<=2147483647 && window>= -2147483647 && window<=2147483647-inc);
ensures result== -2147483648 || (result==window+inc && result>window && result<=2147483647);
fn h2c_prove_credit(window,inc) {return h2c_credit(window,inc);}

// A connection WINDOW_UPDATE accepts exactly those increments that
// keep the send window in range. Invalid credit produces one GOAWAY
// and leaves the old credit unchanged.
requires writable_bytes(4096,529);
requires load64(4168)>=0 && load64(4168)<=2147483647;
requires inc>=0 && inc<=2147483647;
reads bytes(4096,529);
modifies bytes(4104,8),bytes(4168,8),bytes(4280,8),bytes(4608,17);
ensures result==(inc>0 && old(load64(4168))+inc<=2147483647);
ensures !result || (load64(4168)==old(load64(4168))+inc && !load64(4104) && !load64(4280));
ensures result || (load64(4168)==old(load64(4168)) && load64(4104)==1+2*(inc!=0));
ensures result || (load64(4280)==17 && load8(4611)==7 && load8(4624)==load64(4104));
fn h2c_prove_connection_update(inc) {
    store64(4104,0);store64(4280,0);
    return h2c_window(4096,0,0,inc);
}

// For a stream the same check permits a negative starting window. Its
// failure resets only that stream and leaves connection credit untouched.
requires writable_bytes(4096,525) && writable_bytes(8192,144);
requires load64(8248)>= -2147483647 && load64(8248)<=2147483647;
requires inc>=0 && inc<=2147483647;
reads bytes(4096,525),bytes(8192,144);
modifies bytes(4280,8),bytes(4608,13),bytes(8200,16),bytes(8248,8),bytes(8280,8),bytes(8328,8);
ensures result==1 && (!load64(8200))==(inc>0 && old(load64(8248))+inc<=2147483647);
ensures load64(8200) || (load64(8248)==old(load64(8248))+inc && !load64(4280));
ensures !load64(8200) || (load64(8248)==old(load64(8248)) && load64(8208)==1+2*(inc!=0));
ensures !load64(8200) || (load64(4280)==13 && load8(4611)==3 && load8(4616)==1 && load8(4620)==load64(8208));
fn h2c_prove_stream_update(inc) {
    store64(4280,0);store64(8200,0);store64(8280,0);store64(8328,0);
    return h2c_window(4096,8192,1,inc);
}

// A connection error is atomic. A stream violation still accounts for
// the whole DATA payload, without touching that stream's credit.
requires writable_bytes(4096,128) && writable_bytes(8192,72);
requires load64(4216)>=0 && load64(4216)<=65535 && load64(8256)>=0 && load64(8256)<=65535;
requires n>=0 && n<=16384;
reads bytes(4096,128),bytes(8192,72);
modifies bytes(4216,8),bytes(8256,8);
ensures (result==3)==(n>old(load64(4216)));
ensures (result== -3)==(n<=old(load64(4216)) && n>old(load64(8256)));
ensures (result==0)==(n<=old(load64(4216)) && n<=old(load64(8256)));
ensures result!=3 || load64(4216)==old(load64(4216));
ensures result==3 || load64(4216)==old(load64(4216))-n;
ensures !result || load64(8256)==old(load64(8256));
ensures result || load64(8256)==old(load64(8256))-n;
ensures load64(4216)>=0 && load64(8256)>=0;
fn h2c_prove_charge(n) {return h2c_charge(4096,8192,n);}

requires writable_bytes(h,128) && load64(h+120)>=0 && load64(h+120)<=65535;
requires n>=0 && n<=16384;
reads bytes(h,128);
modifies bytes(h+120,8);
ensures (result==0)==(n<=old(load64(h+120)));
ensures result || load64(h+120)==old(load64(h+120))-n;
ensures !result || load64(h+120)==old(load64(h+120));
fn h2c_prove_discard(h,n) {return h2c_charge(h,0,n);}

// A replenishment advertises exactly the amount needed to restore the
// initial window. No credit is created if the threshold wasn't crossed.
requires writable_bytes(4096,13) && writable_bytes(8192,8);
requires load64(8192)>=0 && load64(8192)<=65535 && id>=0 && id<=0x7fffffff;
reads bytes(4096,13),bytes(8192,8);
modifies bytes(4096,13),bytes(8192,8);
ensures (result==13)==(old(load64(8192))<=32767);
ensures result==0 || (load64(8192)==65535 && load8(4099)==8 && load8(4100)==0);
ensures result || (load64(8192)==old(load64(8192)) && (forall i in 0..13: load8(4096+i)==old(load8(4096+i))));
fn h2c_prove_refill(id) {
    let before=load64(8192);
    let n=h2c_refill(4096,8192,id);
    if n {
        let length=h2c_length(4096);let stream=h2c_id(4101);let delta=cr_load32be(4105);
        assert length==4 && stream==id && delta>0 && delta<=65535 && before+delta==65535;
    }
    return n;
}

requires max>=16384 && max<=0xffffff && left>=0 && left<=67108864;
requires connection>=0 && connection<=2147483647 && stream>= -2147483647 && stream<=2147483647;
ensures result>=0 && result<=65536;
ensures result<=max;
ensures (result>0)==(left>0 && connection>0 && stream>0);
ensures result<=left && result<=connection;
ensures !result || result<=stream;
ensures !result || result==left || result==connection || result==stream || result==max || result==65536;
fn h2c_prove_send_size(left,max,connection,stream) {return h2c_send_size(left,max,connection,stream);}

// Compose the actual byte selection, window debit, body cursor and FIN
// decision over arbitrary legal frame sizes and send-window values.
requires writable_bytes(4096,104) && writable_bytes(8192,64);
requires load64(4168)>0 && load64(4168)<=2147483647 && load64(4192)>=16384 && load64(4192)<=0xffffff;
requires load64(8232)>0 && load64(8232)<=67108864 && load64(8240)>=0 && load64(8240)<load64(8232);
requires load64(8248)>0 && load64(8248)<=2147483647;
reads bytes(4096,104),bytes(8192,64);
modifies bytes(4168,8),bytes(8240,16);
ensures result>0 && result<=65536 && result<=load64(4192);
ensures load64(4168)==old(load64(4168))-result && load64(8248)==old(load64(8248))-result;
ensures load64(8240)==old(load64(8240))+result;
ensures old(load64(8240))+result<=old(load64(8232));
ensures load64(4168)>=0 && load64(8248)>=0;
fn h2c_prove_send_step() {
    let sent=load64(8240);let total=load64(8232);let left=total-sent;
    let n=h2c_prove_send_size(left,load64(4192),load64(4168),load64(8248));
    assert n>0 && n<=left;
    assert sent+n<=total;
    let final=h2c_spend(4096,8192,n);
    assert final==(sent+n==total);
    return n;
}

// Partial writes release exactly a prefix and leave the lock in place.
// Oversized and negative requests leave all three state words untouched.
requires h>0 && writable_bytes(h,208);
requires load64(h+176)>=0 && load64(h+176)<=load64(h+184) && load64(h+184)<=69632;
reads bytes(h,208);
modifies bytes(h+176,16),bytes(h+200,8);
ensures result==(n>=0 && n<=old(load64(h+184))-old(load64(h+176)));
ensures result || (load64(h+176)==old(load64(h+176)) && load64(h+184)==old(load64(h+184))
    && load64(h+200)==old(load64(h+200)));
ensures !result || (load64(h+184)==0)==(n==old(load64(h+184))-old(load64(h+176)));
ensures !result || load64(h+184) || (!load64(h+176) && !load64(h+200));
ensures !result || !load64(h+184) || (load64(h+176)==old(load64(h+176))+n
    && load64(h+184)==old(load64(h+184)) && load64(h+200)==old(load64(h+200)));
fn h2c_prove_drain(h,n) {return h2_drain(h,n);}

// Each stream retains its own response and both field arenas. Allocation
// size includes the byte beyond the largest admitted body for the NUL.
ensures result==(id>=1 && id<=2147483647 && (id&1) && count>=0 && count<=256
    && n>=0 && n<=67108864 && limit>=0 && limit<=67108864);
ensures !result || (id+2>id && id+2<=2147483649 && count*32<=8192 && 131329+limit<=67240193);
fn h2c_prove_request(id,count,n,limit) {return h2c_request_ok(id,count,n,limit);}

requires old_size>=0 && old_size<=65536;
ensures (result>=0)==(nn>=1 && nn<=65536 && vn>=0 && vn<=65536 && old_size+nn+vn+32<=65536);
ensures result== -1 || (result==old_size+nn+vn+32 && result>old_size && result<=65536);
fn h2c_prove_list(old_size,nn,vn) {return h2c_list_size(old_size,nn,vn);}

// Reserve the front table before appending any strings. Each pair
// consumes exactly its two lengths plus the two terminating NULs.
requires count>=1 && count<=256 && index>=0 && index<count;
requires at>=16*count && at<=65536;
ensures result== -1 || (16*index+16<=at && at<result && result<=65536);
ensures result== -1 || (nn>0 && vn>=0 && result==at+nn+vn+2);
ensures result== -1 || at+nn+1<result;
fn h2c_prove_field_slot(index,count,at,nn,vn) {return h2c_field_end(at,nn,vn,2);}

requires readable_bytes(p,3);
reads bytes(p,3);
modifies nothing;
ensures (result>0)==(load8(p)>=49 && load8(p)<=53 && load8(p+1)>=48 && load8(p+1)<=57
    && load8(p+2)>=48 && load8(p+2)<=57 && (load8(p)!=49 || load8(p+1)!=48 || load8(p+2)!=49));
ensures result==0 || (result>=100 && result<=599 && result!=101);
ensures !result || result==(load8(p)-48)*100+(load8(p+1)-48)*10+load8(p+2)-48;
fn h2c_prove_status(p) {return h2c_status_value(p,3);}

requires n!=3;
reads nothing;
modifies nothing;
ensures result==0;
fn h2c_prove_status_width(p,n) {return h2c_status_value(p,n);}

requires c>=0 && c<=255;
ensures (result>=0)==(v>=0 && v<=922337203685477580 && c>=48 && c<=57 && (v<922337203685477580 || c<=55));
ensures result== -1 || (result>=v && result==v*10+(c-48));
fn h2c_prove_decimal(v,c) {return h2c_decimal_step(v,c);}

requires c>=0 && c<=255;
ensures result==((c>=33 && c!=127) || (!edge && (c==9 || c==32)));
ensures !result || (c!=0 && c!=10 && c!=13);
fn h2c_prove_value(c,edge) {return h2c_value_octet(c,edge);}

requires c>=0 && c<=255;
ensures !result || (result>=33 && result<=126 && result!=58 && (result<65 || result>90));
ensures !result || result==c || (c>=65 && c<=90 && result==c+32);
fn h2c_prove_name(c) {
    if !h2c_token(c) {return 0;}
    return h2c_lower(c);
}

// The ordinary response length gate is shared by DATA, final HEADERS
// with END_STREAM, and trailers. An absent length never bypasses limit.
requires limit>=0 && limit<=67108864 && used>=0 && used<=limit;
requires expected>= -1 && n>=0 && n<=16384;
ensures (result==8)==(used+n>limit || expected>limit);
ensures !result || result==1 || result==8;
ensures result || used+n<=limit;
ensures result || expected== -1 || (used+n<=expected && (!end || used+n==expected));
ensures result!=1 || (expected>=0 && (used+n>expected || (end && used+n!=expected)));
fn h2c_prove_body(expected,used,n,limit,end) {return h2c_body_error(200,0,expected,used,n,limit,end);}

requires status>=200 && status<=599 && (head || status==204 || status==205 || status==304);
requires expected>= -1;
ensures (result==0)==(!used && !n && (status!=204 || expected== -1) && (status!=205 || expected<=0));
ensures result==0 || result==1;
fn h2c_prove_no_content(status,head,expected,used,n,limit,end) {
    return h2c_body_error(status,head,expected,used,n,limit,end);
}

requires status<200 || status>599;
ensures result==1;
fn h2c_prove_no_final(status,head,expected,used,n,limit,end) {
    return h2c_body_error(status,head,expected,used,n,limit,end);
}

// For every 64-bit payload the server's PING is echoed byte-for-byte
// with ACK set. An unrelated local outstanding PING remains untouched.
requires writable_bytes(4096,529) && readable_bytes(8192,8);
requires !(flags&1);
reads bytes(4096,529),bytes(8192,8);
modifies bytes(4280,8),bytes(4608,17);
ensures result==1 && load64(4280)==17;
ensures load8(4608)==0 && load8(4609)==0 && load8(4610)==8 && load8(4611)==6 && load8(4612)==1;
ensures forall i in 0..4: load8(4613+i)==0;
ensures forall i in 0..8: load8(4617+i)==load8(8192+i);
fn h2c_prove_ping(flags) {
    store64(4280,0);
    return h2c_ping(4096,8192,flags);
}

requires writable_bytes(4096,224) && readable_bytes(8192,8);
requires load64(4304)==1 && (flags&1);
reads bytes(4096,224),bytes(8192,8);
modifies bytes(4304,8);
ensures result==1 && load64(4304)==(load64(8192)!=load64(4312));
fn h2c_prove_pong(flags) {return h2c_ping(4096,8192,flags);}

// A local reset writes exactly one 13-byte frame and makes the stream
// terminal. A second reset attempt cannot change the reason or queue.
requires writable_bytes(4096,525) && writable_bytes(8192,144);
requires id>0 && id<=0x7fffffff && code>=0 && code<=0xffffffff;
reads bytes(4096,525),bytes(8192,144);
modifies bytes(4280,8),bytes(4608,13),bytes(8200,16),bytes(8280,8),bytes(8328,8);
ensures result==1 && load64(4280)==13 && load64(8200)== -1 && load64(8208)==code && load64(8328)==1;
ensures load8(4611)==3 && load8(4612)==0;
fn h2c_prove_reset(id,code,again) {
    store64(4280,0);store64(8280,0);store64(8328,0);
    let ok=h2c_reset(4096,8192,id,code);
    assert ok && load64(4280)==13;
    let repeated=h2c_reset(4096,8192,id,again);
    let size=h2c_length(4608);let stream=h2c_id(4613);let reason=cr_load32be(4617);
    assert size==4 && stream==id && reason==code;
    return repeated;
}

// The first connection error sticks, even across a second fatal call.
// The send stage never names a server stream in GOAWAY because push is off.
requires writable_bytes(4096,529);
requires code>0 && code<=0xffffffff;
reads bytes(4096,529);
modifies bytes(4104,8),bytes(4280,8),bytes(4608,17);
ensures result==1 && load64(4104)==code && load64(4280)==17;
ensures load8(4611)==7 && load8(4612)==0;
ensures forall i in 0..8: load8(4613+i)==0;
fn h2c_prove_failure(code,again) {
    store64(4104,0);store64(4280,0);
    let a=h2c_fail(4096,code);let b=h2c_fail(4096,again);
    let size=h2c_length(4608);let reason=cr_load32be(4621);
    assert !a && !b && size==8 && reason==code;
    return h2_failed(4096);
}

// A successful, early final response stops any unfinished upload with
// NO_ERROR. The input body itself need not be readable at completion.
requires writable_bytes(4096,525) && writable_bytes(8192,144);
requires load64(8192)>0 && load64(8192)<=0x7fffffff;
requires load64(8240)>=0 && load64(8240)<=load64(8232);
reads bytes(4096,525),bytes(8192,144);
modifies bytes(4280,8),bytes(4608,13),bytes(8200,8),bytes(8328,8);
ensures result==1 && load64(8200)==1;
ensures (load64(4280)==13)==(load64(8240)<load64(8232));
ensures (load64(4280)==0)==(load64(8240)==load64(8232));
ensures load64(8328)==(load64(4280)==13);
ensures !load64(4280) || (load8(4611)==3 && load8(4612)==0 && (forall i in 0..4: load8(4617+i)==0));
fn h2c_prove_complete() {
    store64(4280,0);store64(8328,0);
    return h2c_complete(4096,8192);
}

// The public entry point will not copy even one byte while a stream
// opening or receive-credit offer is still pending. No body mapping is
// assumed, only a valid span disjoint from the connection address range.
requires writable_bytes(4096,208) && p>=360448 && n>=0 && p<=0x7fffffffffffffff-n;
reads bytes(4096,208);
modifies bytes(4104,8),bytes(4296,8);
ensures result==0;
fn h2c_prove_locked(p,n) {
    store64(4104,0);store64(4296,1);
    return h2_feed(4096,p,n);
}

// Model an open response with initial credit, no pending request bytes
// and no preexisting response body. The setup only initializes the
// words actually consumed on these paths.
fn h2c_response_fixture(limit,expected) {
    store64(4216,65535);store64(4280,0);
    store64(8192,1);store64(8200,0);store64(8216,0);
    store64(8232,0);store64(8240,0);
    store64(8256,65535);store64(8264,200);store64(8272,expected);
    store64(8280,0);store64(8312,limit);store64(8320,0);store64(8328,0);
    return 0;
}

// The actual final padded DATA path. Only the pad length and sixteen
// arbitrary content bytes are mapped on input. The four padding bytes
// are debited but never read. The output ends exactly at its terminator.
requires writable_bytes(4096,192) && writable_bytes(8192,144);
requires writable_bytes(139520,17) && writable_bytes(147456,17);
reads bytes(4096,192),bytes(8192,144),bytes(139520,17),bytes(147456,17);
modifies bytes(4216,8),bytes(4280,8),bytes(8192,144),bytes(139520,17),bytes(147456,1);
ensures result==1 && load64(8200)==1 && load64(8320)==16 && !load64(4280);
ensures load64(4216)==65514 && load64(8256)==65514;
ensures forall i in 0..16: load8(139520+i)==old(load8(147457+i));
ensures load8(139536)==0;
fn h2c_prove_final_data() {
    h2c_response_fixture(16,16);
    store8(147456,4);
    return h2c_data(4096,8192,1,147456,21,9);
}

// No mapping for either the frame payload or response body. A DATA
// frame one byte over the caller's cap still spends both windows and
// emits exactly one stream-local CANCEL without inspecting the payload.
requires writable_bytes(4096,525) && writable_bytes(8192,144);
reads bytes(4096,525),bytes(8192,144);
modifies bytes(4216,8),bytes(4280,8),bytes(4608,13),bytes(8192,144);
ensures result==1 && load64(8200)== -1 && load64(8208)==8 && load64(8320)==16;
ensures load64(4216)==65534 && load64(8256)==65534;
ensures load64(4280)==13 && load8(4611)==3 && load8(4620)==8;
fn h2c_prove_over_limit(p) {
    h2c_response_fixture(16,-1);store64(8320,16);
    return h2c_data(4096,8192,1,p,1,1);
}

// Stream resets do not erase connection-level flow control. With no
// further stream storage, late DATA may only debit the connection.
requires writable_bytes(h,128) && load64(h+120)>=0 && load64(h+120)<=65535;
requires n>=0 && n<=16384 && n<=load64(h+120);
reads bytes(h,128);
modifies bytes(h+120,8);
ensures result==1 && load64(h+120)==old(load64(h+120))-n;
fn h2c_prove_late_data(h,id,p,n) {return h2c_data(h,0,id,p,n,0);}

// An empty peer SETTINGS frame must be acknowledged, not treated as an
// acknowledgement. The corresponding ACK takes effect exactly once.
requires writable_bytes(4096,521);
reads bytes(4096,521);
modifies bytes(4112,16),bytes(4280,8),bytes(4608,9);
ensures result==1 && load64(4112)==1 && load64(4120)==1 && load64(4280)==9;
ensures load8(4611)==4 && load8(4612)==1;
ensures forall i in 0..3: load8(4608+i)==0;
ensures forall i in 0..4: load8(4613+i)==0;
fn h2c_prove_preface_ack() {
    store64(4112,0);store64(4120,0);store64(4280,0);
    let preface=h2c_settings(4096,0,0,0);
    assert preface && load64(4280)==9 && !load64(4120);
    return h2c_settings(4096,0,0,1);
}

// After GOAWAY or exhaustion of the last odd id, no request argument
// needs to be mapped. Neither path can allocate or touch a stream slot.
requires writable_bytes(4096,232);
reads bytes(4096,232);
modifies bytes(4104,8),bytes(4128,8),bytes(4152,8),bytes(4320,8);
ensures result==0;
fn h2c_prove_no_open(method,authority,path,fields,count,body,n,limit) {
    store64(4104,0);store64(4128,1);
    let closed=h2_request(4096,method,authority,path,fields,count,body,n,limit);
    store64(4128,0);store64(4320,0);store64(4152,2147483649);
    let exhausted=h2_request(4096,method,authority,path,fields,count,body,n,limit);
    return closed|exhausted;
}

// The output guard reserves a complete control record. Even a rejected
// huge size cannot wrap the end or move the drain cursor.
requires writable_bytes(h,192) && load64(h+184)>=0 && load64(h+184)<=69632;
reads bytes(h,192);
modifies bytes(h+184,8);
ensures result==(n>=0 && n<=69632-old(load64(h+184)));
ensures result || load64(h+184)==old(load64(h+184));
ensures !result || (load64(h+184)==old(load64(h+184))+n && load64(h+184)<=69632);
fn h2c_prove_queue(h,n) {
    if !h2c_room(h,n) {return 0;}
    return h2c_queued(h,n);
}

// Both strings are copied by length and terminated independently.
requires writable_bytes(4096,50) && readable_bytes(8192,16) && readable_bytes(12288,16);
reads bytes(4096,50),bytes(8192,16),bytes(12288,16);
modifies bytes(4096,50);
ensures result==50 && load64(4096)==4112 && load64(4104)==4129;
ensures forall i in 0..16: load8(4112+i)==load8(8192+i) && load8(4129+i)==load8(12288+i);
ensures !load8(4128) && !load8(4145);
fn h2c_prove_field_copy() {return h2c_copy_field(4096,0,16,8192,16,12288,16);}

// Each request fragment has exactly its own length and stream id.
// Only the first frame can end the request. Only the last ends HPACK.
requires writable_bytes(4096,9) && id>0 && id<=0x7fffffff;
requires left>0 && left<=65536 && max>=16384 && max<=0xffffff;
reads bytes(4096,9);
modifies bytes(4096,9);
ensures result>0 && result<=max && result<=left && result<=65536;
ensures result==left || (result==max && result>=16384);
ensures (first && load8(4099)==1) || (!first && load8(4099)==9);
ensures load8(4100)==(first && !body)+4*(result==left);
fn h2c_prove_header_frame(id,first,body,left,max) {
    let n=h2c_header_frame(4096,id,first,body,left,max);
    let length=h2c_length(4096);let stream=h2c_id(4101);
    assert length==n && stream==id;
    return n;
}

// Each non-final fragment removes at least 16384 octets. Four fragments
// suffice even at the minimum peer frame size and maximum block size.
requires left>0 && left<=65536 && max>=16384 && max<=0xffffff;
ensures result==0;
fn h2c_prove_header_bound(left,max) {
    let a=left-h2c_part(left,max);
    assert a>=0 && a<=49152;
    let b=a-h2c_part(a,max);
    assert b>=0 && b<=32768;
    let c=b-h2c_part(b,max);
    assert c>=0 && c<=16384;
    assert left+4*9<=69632;
    return c-h2c_part(c,max);
}

// A GOAWAY refuses precisely the unfinished, unprocessed streams. It
// cannot overwrite a completed result, even if a later last id shrinks.
requires writable_bytes(s,144) && s>0;
reads bytes(s,144);
modifies bytes(s+8,16),bytes(s+136,8);
ensures result==(!old(load64(s+8)) && (load64(s+88) || load64(s)>last));
ensures !result || (load64(s+8)== -1 && load64(s+16)==7 && load64(s+136)==1);
ensures result || (load64(s+8)==old(load64(s+8)) && load64(s+16)==old(load64(s+16))
    && load64(s+136)==old(load64(s+136)));
fn h2c_prove_refuse(s,last) {return h2c_refuse(s,last);}

// The only legal inbound next frame during an unfinished field block
// is a continuation on that exact stream. Check the real header reader
// and its failure effect, including the reserved bit of an arbitrary id.
requires writable_bytes(4096,529) && readable_bytes(8192,9);
requires pending>0 && pending<=0x7fffffff;
reads bytes(4096,529),bytes(8192,9);
modifies bytes(4104,16),bytes(4232,8),bytes(4280,8),bytes(4608,17);
ensures result || (load64(4280)==17 && (load64(4104)==1 || load64(4104)==6));
ensures !result || (!load64(4280) && !load64(4104) && load8(8195)==9);
fn h2c_prove_continuation(pending) {
    store64(4104,0);store64(4112,1);store64(4232,pending);store64(4280,0);
    let id=h2c_id(8197);let n=h2c_length(8192);
    let ok=h2c_check_header(4096,8192);
    assert ok==(load8(8195)==9 && pending==id && n<=16384);
    return ok;
}

// Preserve END_STREAM from HEADERS across a CONTINUATION. Skip the
// priority prefix and padding, retain both sets of symbolic octets,
// and wait for END_HEADERS before reading any HPACK or stream state.
requires writable_bytes(4096,168) && writable_bytes(94208,32);
requires writable_bytes(360448,22) && readable_bytes(364544,16);
reads bytes(4096,168),bytes(94208,32),bytes(360448,22),bytes(364544,16);
modifies bytes(4232,32),bytes(94208,32),bytes(360448,1);
ensures result==1 && load64(4232)==1 && load64(4240)==41 && load64(4248)==32 && load64(4256)==2;
ensures forall k in 0..16: load8(94208+k)==load8(360454+k) && load8(94224+k)==load8(364544+k);
fn h2c_prove_fragments() {
    store8(360448,4);
    let initial=h2c_headers(4096,0,1,360448,26,1,41);
    assert initial && load64(4248)==16 && load64(4256)==1;
    return h2c_headers(4096,0,1,364544,16,9,40);
}
