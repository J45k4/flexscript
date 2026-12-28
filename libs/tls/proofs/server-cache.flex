// Source obligations against the executed cache, including publishing and
// consuming actual bytes. The mode scan carries its own production contract.
import "../server-cache.flex";

ensures (result!=0)==(capacity>=1 && capacity<=1024);
ensures !result || (result==24+392*capacity && result>=416 && result<=401432);
fn ntsc_prove_size(capacity) {return ntsc_size(capacity);}

ensures result==(t>0 && t<=86400);
fn ntsc_prove_lifetime(t) {return ntsc_lifetime(t);}

// Model the layout relative to a slot. The next slot starts immediately
// after its 392 bytes and slot n starts at the end of the allocation.
requires sn>=0 && sn<=253 && (d==32 || d==48);
ensures result==136+sn && result<=392;
fn ntsc_prove_layout(sn,d) {
    let id=ntsc_id(0);let secret=ntsc_secret(0);let name=ntsc_name(0);
    assert id==56 && id+32==secret && secret+d<=name;
    return name+sn;
}

requires i>=0 && i<1024;
ensures result>=24 && result<=401040;
fn ntsc_prove_stride(i) {
    let start=ntsc_slot(0,i);let end=ntsc_slot(0,i+1);
    let size=ntsc_size(i+1);
    assert start+392==end && size==end;
    return start;
}

requires n>=1 && n<=1024 && i>=0 && i<n;
ensures result>=0 && result<n;
ensures (result==0)==(i+1==n);
ensures !result || result==i+1;
fn ntsc_prove_next(i,n) {return ntsc_next(i,n);}

// No rollover of issued + lifetime is needed, even for the final seconds
// representable in a signed word. Never extend the age on a cache hit.
requires lifetime>=1 && lifetime<=86400;
ensures result==(issued>=0 && now>=issued && now-issued<lifetime);
ensures !result || (now>=0 && now-issued>=0 && now-issued<86400);
fn ntsc_prove_fresh(issued,now,lifetime) {return ntsc_fresh(issued,now,lifetime);}

ensures result==0 || result==32 || result==48;
ensures (result==32)==(v==0x0304 && (s==0x1301 || s==0x1303));
ensures (result==48)==((v==0x0304 && s==0x1302) || (v==0x0303 &&
    (s==0xc02b || s==0xc02c || s==0xc02f || s==0xc030 || s==0xcca8 || s==0xcca9)));
fn ntsc_prove_width(v,s) {return ntsc_width(v,s);}

// A client trust store blocks retrieval and admission for every version,
// even if a config were incorrectly constructed with both handles.
requires trust!=0;
reads nothing;
modifies nothing;
ensures !result;
fn ntsc_prove_no_mtls(cache,trust,version,ems,group,share) {
    return ntsc_policy(cache,trust,version,ems,group,share);
}

// The negotiated EMS extension pointer is zero when absent. Check all
// possible lengths when present, including an out-of-profile offer.
reads nothing;
modifies nothing;
ensures !result;
fn ntsc_prove_missing_ems(cache,group,share) {
    return ntsc_policy(cache,0,0x0303,0,group,share);
}
requires ems>0 && readable_bytes(ems,4);
reads bytes(ems+2,2);
modifies nothing;
ensures result==0 || result==cache;
ensures (result!=0)==(cache!=0 && !trust && !load8(ems+2) && !load8(ems+3));
fn ntsc_prove_ems(cache,trust,ems,group,share) {
    return ntsc_policy(cache,trust,0x0303,ems,group,share);
}

requires version!=0x0303;
reads nothing;
modifies nothing;
ensures result==0 || result==cache;
ensures (result!=0)==(cache!=0 && !trust && version==0x0304 && share!=0 && (group==23 || group==29));
fn ntsc_prove_dhe(cache,trust,version,group,share) {
    return ntsc_policy(cache,trust,version,0,group,share);
}

// All scope metadata is independently symbolic. Name length mismatch,
// including present vs absent, must fail before comparing DNS bytes.
requires readable_bytes(e,56) && readable_bytes(h,88);
reads bytes(e,56),bytes(h,88);
modifies nothing;
ensures result==(load64(e)==load64(h) && load64(e+16)==load64(h+16) &&
    load64(e+24)==load64(h+24) && load64(e+32)==load64(h+32) &&
    load64(e+40)==load64(h+48) && load64(e+48)==load64(h+80));
fn ntsc_prove_scope(e,h) {return ntsc_metadata(e,h);}

// The shared name comparator folds only upper-case ASCII letters.
requires c>=0 && c<=255;
ensures (c>=65 && c<=90 && result==c+32) || ((c<65 || c>90) && result==c);
fn ntsc_prove_fold(c) {return x509_lower(c);}

// Check every emitted byte of a complete NewSessionTicket. The complete
// wire body is accounted for, with no possible early_data extension.
requires writable_bytes(4096,65) && readable_bytes(8192,52);
requires lifetime>=1 && lifetime<=86400;
reads bytes(4096,65),bytes(8192,52);
modifies bytes(4096,65);
ensures result==65 && load8(4096)==4 && load8(4097)==0 && load8(4098)==0 && load8(4099)==61;
ensures load8(4100)==0 && load8(4101)*65536+load8(4102)*256+load8(4103)==lifetime;
ensures forall i in 0..4: load8(4104+i)==old(load8(8192+i));
ensures load8(4108)==16 && !load8(4125) && load8(4126)==32;
ensures forall i in 0..16: load8(4109+i)==old(load8(8196+i));
ensures forall i in 0..32: load8(4127+i)==old(load8(8212+i));
ensures !load8(4159) && !load8(4160);
fn ntsc_prove_ticket(lifetime) {return ntsc_ticket_wire(4096,lifetime,8192);}

// All 49 words of a model slot, including unused tails, are erased on
// expiry, successful consumption or eviction. Adjacent bytes are unmapped.
requires writable_bytes(4096,392);
reads bytes(4096,392);
modifies bytes(4096,392);
ensures result==1;
ensures forall i in 0..49: !load64(4096+8*i);
fn ntsc_prove_clear() {return ntsc_clear(4096);}

// Given an expected binder and a live, compatible cache entry, check
// the production release point at disjoint model addresses. A malformed
// or mismatched binder cannot publish a single byte. Success returns the
// pre-erasure PSK, removes the entry and clears the full secret slot.
requires writable_bytes(4096,392) && readable_bytes(8192,32);
requires readable_bytes(12288,33) && writable_bytes(16384,32);
reads bytes(4096,392),bytes(8192,32),bytes(12288,33),bytes(16384,32);
modifies bytes(4096,392),bytes(16384,32);
ensures result==(load8(12288)==32 && (forall i in 0..32: load8(8192+i)==load8(12289+i)));
ensures !result || (forall i in 0..32: load8(16384+i)==old(load8(4184+i)));
ensures result || (forall i in 0..32: load8(16384+i)==old(load8(16384+i)));
ensures !result || (!load64(4096) && (forall i in 0..48: !load8(4184+i)));
ensures result || (load64(4096)==old(load64(4096)) && load64(4184)==old(load64(4184)));
fn ntsc_prove_accept256() {return ntsc_accept(4096,32,8192,12288,16384);}

requires writable_bytes(4096,392) && readable_bytes(8192,48);
requires readable_bytes(12288,49) && writable_bytes(16384,48);
reads bytes(4096,392),bytes(8192,48),bytes(12288,49),bytes(16384,48);
modifies bytes(4096,392),bytes(16384,48);
ensures result==(load8(12288)==48 && (forall i in 0..48: load8(8192+i)==load8(12289+i)));
ensures !result || (forall i in 0..48: load8(16384+i)==old(load8(4184+i)));
ensures result || (forall i in 0..48: load8(16384+i)==old(load8(16384+i)));
ensures !result || (!load64(4096) && (forall i in 0..48: !load8(4184+i)));
ensures result || (load64(4096)==old(load64(4096)) && load64(4184)==old(load64(4184)));
fn ntsc_prove_accept384() {return ntsc_accept(4096,48,8192,12288,16384);}
