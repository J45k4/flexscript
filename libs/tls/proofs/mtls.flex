// Component proofs against the executable client-authentication code.
// The list scan, entry sizes and TLS 1.3 trailer carry contracts in mtls.flex.
import "../mtls.flex";

// Exact id-kp-clientAuth contents. Neither serverAuth nor an OID with
// clientAuth as a prefix can grant client usage.
requires n>=0 && n<=128 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n==8 && load8(p)==43 && load8(p+1)==6 && load8(p+2)==1 &&
    load8(p+3)==5 && load8(p+4)==5 && load8(p+5)==7 && load8(p+6)==3 && load8(p+7)==2);
fn ntsm_prove_purpose(p,n) {return tv_client_oid(p,n);}

// A named client needs no DNS reference. An empty subject can never
// stand alone. The server profile still requires an accepted SAN.
ensures result==(san!=0 || (client!=0 && empty_subject==0));
fn ntsm_prove_names(client,empty_subject,san) {
    return tv_leaf_names(client,empty_subject,san);
}

// Across all five supported leaf key types, an asserted keyUsage must
// permit signing and cannot grant keyCertSign. Every issuer needs that bit.
requires bits>=0 && bits<=65535 && (bits&127)==0;
requires ca==0 || ca==1;
requires tag==1 || tag==0x0403 || tag==0x0503 || tag==0x0603 || tag==0x0807;
ensures !result || (ca && (bits&1024)!=0) || (!ca && (bits&32768)!=0 && (bits&1024)==0);
ensures (bits!=32768 || ca) && (bits!=1024 || !ca) || result;
fn ntsm_prove_usage(bits,ca,tag) {return x509_usage_allowed(bits,ca,tag);}

// All three spans must be nonempty, representable and pairwise disjoint.
// Adjacent outputs are legal in either order. No memory grant is needed.
reads nothing;
modifies nothing;
ensures !result || (n>=11 && n<=1048576 && p>0 && p+n>p);
ensures !result || (key>0 && key+1088>key && fp>0 && fp+32>fp);
ensures !result || (p+n<=key || key+1088<=p);
ensures !result || (p+n<=fp || fp+32<=p);
ensures !result || (key+1088<=fp || fp+32<=key);
fn ntsm_prove_buffers(p,n,key,fp) {return ntsm_buffers(p,n,key,fp);}

// Only the two metadata words are read to bound the complete protected
// store, including the slot table, copied input and EOF probe.
requires t>0 && t<=0x7fffffffffffffff-16 && readable_bytes(t,16);
reads bytes(t,16);
modifies nothing;
ensures (result!=0)==(load64(t)>=1 && load64(t)<=2048 && load64(t+8)>=1 &&
    load64(t+8)<=8388608 && t<=0x7fffffffffffffff-32785-load64(t+8));
ensures !result || result==32785+load64(t+8);
fn ntsm_prove_store(t) {return tv_store_size(t);}

// These compare the complete requests to independent wire encodings
// using native little-endian loads, including overlapping final words.
requires capacity>=31 && p>0 && p<=0x7fffffffffffffff-capacity && writable_bytes(p,31);
reads bytes(p,31);
modifies bytes(p,31);
ensures result==31 && load64(p)==0x004001021b00000d && load64(p+8)==0x0803060305030414;
ensures load64(p+16)==0x0406080508040807 && load64(p+23)==0x0000010601050104;
fn ntsm_prove_request12(p,capacity) {return nts_mtls_request(0x0303,p,capacity);}

requires capacity>=53 && p>0 && p<=0x7fffffffffffffff-capacity && writable_bytes(p,53);
reads bytes(p,53);
modifies bytes(p,53);
ensures result==53 && load64(p)==0x002e00003100000d && load64(p+8)==0x0503040e0010000d;
ensures load64(p+16)==0x0804080708030603 && load64(p+24)==0x0016003200060805;
ensures load64(p+32)==0x0803060305030414 && load64(p+40)==0x0406080508040807;
ensures load64(p+45)==0x0106010501040608;
fn ntsm_prove_request13(p,capacity) {return nts_mtls_request(0x0304,p,capacity);}

requires ((version!=0x0303 || capacity<31) && (version!=0x0304 || capacity<53)) ||
    p<=0 || (capacity>=0 && p>0x7fffffffffffffff-capacity);
reads nothing;
modifies nothing;
ensures !result;
fn ntsm_prove_request_reject(version,p,capacity) {return nts_mtls_request(version,p,capacity);}

// Decode the outer header and the list size relative to their own
// prefixes. A TLS 1.3 context byte cannot stand in for part of the list.
requires n>=0 && n<=1048576 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==0 || result==7 || result==8;
ensures (result==7)==(version==0x0303 && n>=11 && load8(p)==11 &&
    65536*load8(p+1)+256*load8(p+2)+load8(p+3)==n-4 &&
    65536*load8(p+4)+256*load8(p+5)+load8(p+6)==n-7);
ensures (result==8)==(version==0x0304 && n>=14 && load8(p)==11 && !load8(p+4) &&
    65536*load8(p+1)+256*load8(p+2)+load8(p+3)==n-4 &&
    65536*load8(p+5)+256*load8(p+6)+load8(p+7)==n-8);
fn ntsm_prove_prefix(version,p,n) {return ntsm_prefix(version,p,n);}

// All 64-bit inputs, including unsupported versions, key tags and schemes.
// TLS 1.3 binds ECDSA to its curve and disallows every v1.5 handshake.
ensures result==((version==0x0303 || version==0x0304) && (
    (kind==1 && (scheme==0x0804 || scheme==0x0805 || scheme==0x0806 ||
        (version==0x0303 && (scheme==0x0401 || scheme==0x0501 || scheme==0x0601)))) ||
    (kind==4 && scheme==0x0807) ||
    (kind==2 && (scheme==0x0403 || (version==0x0303 && (scheme==0x0503 || scheme==0x0603)))) ||
    (kind==3 && (scheme==0x0503 || (version==0x0303 && (scheme==0x0403 || scheme==0x0603)))) ||
    (kind==5 && (scheme==0x0603 || (version==0x0303 && (scheme==0x0403 || scheme==0x0503))))));
fn ntsm_prove_allowed(version,kind,scheme) {return ntsm_allowed(version,kind,scheme);}

// The decoder and policy agree in both directions. A successful decode
// consumes the entire handshake and its nonempty signature. The input
// grant covers only the eight framing bytes, even at maximal length.
requires n>=9 && n<=1032 && readable_bytes(p,8);
reads bytes(p,8);
modifies nothing;
ensures !result || (load8(p)==15 && load8(p+1)==0 && 256*load8(p+2)+load8(p+3)==n-4 &&
    256*load8(p+4)+load8(p+5)==result && 256*load8(p+6)+load8(p+7)==n-8);
ensures !result || version==0x0303 || (version==0x0304 && (result&255)!=1);
fn ntsm_prove_signature(version,kind,p,n) {
    let scheme=256*load8(p+4)+load8(p+5);
    let framed=load8(p)==15 && load8(p+1)==0 && 256*load8(p+2)+load8(p+3)==n-4
        && 256*load8(p+6)+load8(p+7)==n-8;
    let allowed=ntsm_allowed(version,kind,scheme);
    let decoded=ntsm_signature(version,kind,p,n);
    assert (decoded!=0)==(framed && allowed);
    return decoded;
}

requires n<9 || n>1032;
reads nothing;
modifies nothing;
ensures !result;
fn ntsm_prove_signature_size(version,kind,p,n) {return ntsm_signature(version,kind,p,n);}
