// Contracts over the production CTAPHID framing, USB descriptor parser
// and I/O decisions. No operating-system result is assumed here.
import "../device.flex";

// Each accepted copy stays inside the declared message and its 64-byte
// report. If another packet is needed, its cursor is exactly the one
// admitted by the next sequence number, which still fits in seven bits.
ensures !result || (n>=1 && n<=7609 && at>=0 && at<n && seq>= -1 && seq<=127);
ensures !result || (seq== -1 && at==0) || (seq>=0 && at==57+59*seq);
ensures result>=0 && result<=59;
ensures !result || (at+result>at && at+result<=n && at+result<=7609);
ensures !result || seq!= -1 || result<=57;
ensures !result || at+result==n || seq<127;
fn fh_prove_take(n,at,seq) {return fh_take(n,at,seq);}

requires n>=1 && n<=7609;
ensures result>0 && result<=57 && result<=n;
ensures result==n || result==57;
fn fh_prove_first_size(n) {return fh_take(n,0,-1);}

requires seq>=0 && seq<=127 && n>=1 && n<=7609;
requires at>=57 && at<n && at==57+59*seq;
ensures result>0 && result<=59;
ensures result==59 || result==n-at;
fn fh_prove_next_size(n,at,seq) {return fh_take(n,at,seq);}

// Header bytes and zero padding, including the Linux Report ID prefix.
// The same constructor handles broadcast INIT and zero-length CANCEL.
requires writable_bytes(4096,65);
requires cid>=0 && cid<=0xffffffff && cmd>=128 && cmd<=255 && n>=0 && n<=7609;
reads bytes(4096,65);
modifies bytes(4096,65);
ensures result==4104 && load8(4096)==0 && load8(4101)==cmd;
ensures load8(4097)==cid>>24 && load8(4098)==((cid>>16)&255);
ensures load8(4099)==((cid>>8)&255) && load8(4100)==(cid&255);
ensures 256*load8(4102)+load8(4103)==n;
ensures forall k in 8..65: load8(4096+k)==0;
fn fh_prove_header(cid,cmd,n) {return fh_header(4096,cid,cmd,n,-1);}

requires writable_bytes(4096,65);
requires cid>0 && cid<0xffffffff && seq>=0 && seq<=127;
reads bytes(4096,65);
modifies bytes(4096,65);
ensures result==1 && load8(4096)==0 && load8(4101)==seq;
ensures forall k in 6..65: load8(4096+k)==0;
fn fh_prove_continuation_header(cid,seq) {
    let body=fh_header(4096,cid,0x90,7609,seq);
    assert body==4102;
    return fh_accept(4097,cid,0x90,0,7609,seq);
}

// Fill each packet to the last byte, then decode its header. The model
// input contains arbitrary bytes, including values that look like tags.
requires writable_bytes(4096,65) && readable_bytes(8192,57);
requires cid>0 && cid<0xffffffff && n>=57 && n<=7609;
reads bytes(4096,65),bytes(8192,57);
modifies bytes(4096,65);
ensures result==n && load8(4096)==0 && load8(4101)==0x90;
ensures forall k in 0..57: load8(4104+k)==old(load8(8192+k));
fn fh_prove_initial_payload(cid,n) {
    let body=fh_header(4096,cid,0x90,n,-1);
    cr_copy(body,8192,57);
    return fh_accept(4097,cid,0x90,0,7609,-1);
}

requires writable_bytes(4096,65) && readable_bytes(8192,59);
requires cid>0 && cid<0xffffffff && seq>=0 && seq<=127;
reads bytes(4096,65),bytes(8192,59);
modifies bytes(4096,65);
ensures result==1 && load8(4096)==0 && load8(4101)==seq;
ensures forall k in 0..59: load8(4102+k)==old(load8(8192+k));
fn fh_prove_continuation_payload(cid,seq) {
    let body=fh_header(4096,cid,0x90,7609,seq);
    cr_copy(body,8192,59);
    return fh_accept(4097,cid,0x90,0,7609,seq);
}

// Every byte of the input header and the 17-byte INIT prefix is symbolic.
// A response on another channel or with a different nonce cannot allocate
// a channel. Neither reserved CID, U2F-only nor an older version qualifies.
requires readable_bytes(p,24);
reads bytes(p,24);
modifies nothing;
ensures result>= -1 && result<=7609;
ensures (result>0)==(load8(p)==255 && load8(p+1)==255 && load8(p+2)==255 && load8(p+3)==255
    && load8(p+4)==0x86 && 256*load8(p+5)+load8(p+6)>=17
    && 256*load8(p+5)+load8(p+6)<=7609 && load64(p+7)==nonce
    && load8(p+15)+load8(p+16)+load8(p+17)+load8(p+18)>0
    && load8(p+15)+load8(p+16)+load8(p+17)+load8(p+18)<1020
    && load8(p+19)==2 && (load8(p+23)&4)!=0);
ensures result<=0 || result==256*load8(p+5)+load8(p+6);
fn fh_prove_init(p,nonce) {return fh_accept(p,0xffffffff,0x86,nonce,7609,-1);}

requires readable_bytes(p,8) && cid>0 && cid<0xffffffff;
reads bytes(p,8);
modifies nothing;
ensures result>= -1 && result<=7609;
ensures (result>0)==((load8(p)<<24)+(load8(p+1)<<16)+256*load8(p+2)+load8(p+3)==cid && load8(p+4)==0x90
    && 256*load8(p+5)+load8(p+6)>0 && 256*load8(p+5)+load8(p+6)<=7609
    && 256*load8(p+5)+load8(p+6)<=cap);
ensures result<=0 || result==256*load8(p+5)+load8(p+6);
ensures (result==0)==((load8(p)<<24)+(load8(p+1)<<16)+256*load8(p+2)+load8(p+3)!=cid || (load8(p+4)==0xbb
    && load8(p+5)==0 && load8(p+6)==1 && (load8(p+7)==1 || load8(p+7)==2)));
fn fh_prove_response(p,cid,cap) {return fh_accept(p,cid,0x90,0,cap,-1);}

requires readable_bytes(p,5) && seq>=0;
reads bytes(p,5);
modifies nothing;
ensures result>= -1 && result<=1;
ensures (result==0)==((load8(p)<<24)+(load8(p+1)<<16)+256*load8(p+2)+load8(p+3)!=cid);
ensures (result==1)==((load8(p)<<24)+(load8(p+1)<<16)+256*load8(p+2)+load8(p+3)==cid
    && load8(p+4)==seq && seq<128);
fn fh_prove_continuation(p,cid,seq) {return fh_accept(p,cid,0x90,0,7609,seq);}

// A retired handle is no longer live. Detaching twice cannot yield the
// old fd again, and the borrowed cancellation fd is left untouched.
requires d>0 && writable_bytes(d,32) && load64(d)>=0 && load64(d)<=2147483647;
reads bytes(d,32);
modifies bytes(d,8),bytes(d+16,8);
ensures result==old(load64(d)) && load64(d)== -1 && load64(d+16)==0;
ensures load64(d+24)==old(load64(d+24));
fn fh_prove_retirement(d) {
    let fd=fh_detach(d);
    let live=fh_live(d);
    assert !live;
    let again=fh_detach(d);
    assert again== -1;
    return fd;
}

// Public retry immediately after retirement of a symbolic handle.
// Neither caller buffer needs to be mapped.
requires writable_bytes(4096,24);
reads bytes(4096,24);
modifies bytes(4096,8),bytes(4112,8);
ensures result== -1;
fn fh_prove_no_retry(req,n,out,cap) {
    fh_detach(4096);
    return fido_hid_cbor(4096,req,n,out,cap);
}

requires d>0 && writable_bytes(d,32);
requires load64(d)>=0 && load64(d)<=2147483647;
requires load64(d+16)>0 && load64(d+16)<0xffffffff;
reads bytes(d,32);
modifies bytes(d+24,8);
ensures result==1 && load64(d+24)== -1;
fn fh_prove_disable_cancel(d) {return fido_hid_cancel_fd(d,-1);}

requires d>0 && d<=0x7fffffffffffffff-8192;
ensures !result || (n>=1 && n<=7609 && cap>=1 && req>0 && out>0);
ensures !result || (req+n>req && (req+n<=d || req>=d+8192));
ensures !result || (out+cap>out && (out+cap<=d || out>=d+8192));
fn fh_prove_buffers(d,req,n,out,cap) {return fh_buffers(d,req,n,out,cap);}

ensures (result>0)==(now>=0 && ms>=1 && ms<=2147483647 && now<=0x7fffffffffffffff-ms*1000000);
ensures !result || (result==now+ms*1000000 && result>now);
fn fh_prove_deadline(now,ms) {return fh_deadline(now,ms);}

ensures result>=0 && result<=2147483647000000;
ensures (result!=0)==(now>=0 && now<end && end-now<=2147483647000000);
ensures !result || result==end-now;
fn fh_prove_left(end,now) {return fh_left(end,now);}

requires want==1 || want==4;
ensures (result== -3)==(cancel!=0);
ensures (result==1)==(!cancel && (ready&32)==0 && (ready&want)!=0);
ensures result==1 || result== -1 || result== -3;
fn fh_prove_events(want,ready,cancel) {return fh_events(want,ready,cancel);}

requires left>0 && left<=65;
ensures result>= -1 && result<=left;
ensures (result==0)==(got== -4 || got== -11);
ensures (result>0)==(got==left || (kind==1 && got>0 && got<left));
ensures result<=0 || (result==got && left-result>=0 && left-result<left);
fn fh_prove_progress(kind,left,got) {return fh_progress(kind,left,got);}

// The parser loop in device.flex checks bounds and termination for all
// descriptors. Check each HID short-item size code independently here.
requires prefix>=0 && prefix<=255;
ensures (result== -1)==(prefix==0xfe);
ensures result<0 || result==(prefix&3)+((prefix&3)==3);
ensures result<=0 || result==1 || result==2 || result==4;
fn fh_prove_width(prefix) {return fh_width(prefix);}

requires size==1 || size==2 || size==4;
requires readable_bytes(p,size);
reads bytes(p,size);
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures (result&255)==load8(p);
ensures size<2 || ((result>>8)&255)==load8(p+1);
ensures size<4 || (result>>16)==load8(p+2)+256*load8(p+3);
fn fh_prove_value(p,size) {return fh_value(p,size);}

requires seen>=0 && seen<=3;
ensures (result>0)==(size==8 && count==64 && (flags==0 || flags==2)
    && ((tag==0x80 && usage==0x20 && (seen==0 || seen==2))
        || (tag==0x90 && usage==0x21 && (seen==0 || seen==1))));
ensures result== -1 || (result>seen && result<=3 && (result&seen)==seen);
ensures result<=0 || (tag==0x80 && result==seen+1) || (tag==0x90 && result==seen+2);
fn fh_prove_field(seen,tag,usage,flags,size,count) {
    return fh_field(seen,tag,usage,flags,size,count);
}

// A 32-bit Usage carries its own page, overriding the global one.
requires size==1 || size==2 || size==4;
requires v>=0 && v<=0xffffffff && (size==4 || v<=65535);
ensures !result || result==(v&65535);
ensures (result!=0)==((v&65535)!=0 &&
    ((size==4 && (v>>16)==0xf1d0) || (size!=4 && page==0xf1d0)));
fn fh_prove_usage(page,size,v) {return fh_usage(page,size,v);}
