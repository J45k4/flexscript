// Native server and client authentication against a caller-supplied CA store.
// The verifier performs no I/O and retains no references after return.
import "trust.flex";
import "verify-cert.flex";

// Require the issuer Name, every comparable AKI component, the signature
// family and the path length to agree before verifying any signature.
fn tv_candidate(child,issuer) {
    if !x509_same(child+72,issuer+88) ||
       !tv_scheme_allowed(tls_verify_key_type(issuer+224),load64(child+136),1) ||
       !load64(issuer+8) || !x509_basic(load64(issuer+8),load64(issuer+16),1,load64(child)) {return 0;}
    if load64(child+160) && load64(issuer+144) && !x509_same(child+160,issuer+144) {return 0;}
    if load64(child+192) && (!x509_same(child+192,issuer+72) || !x509_same(child+208,issuer+176)) {return 0;}
    // Disallow a repeated key on one path. Different cross-certificates
    // with the same key can still occur on separate paths.
    while child {
        if crypto_equal(child+224,issuer+224,1088) {return 0;}
        child=load64(child+24);
    }
    return 1;
}

fn tv_check_step(checks) {
    if checks>=64 {return 0;}
    return checks+1;
}

// Only the signature result is reusable across cross-certificates. Each
// issuer still passes tv_candidate independently. The immutable child and
// exact SPKI DER determine the entire cryptographic operation. Retain the
// DER span instead of the temporary anchor record that will be overwritten.
fn tv_remember(slot,child,spki,ok) {
    store64(slot,child);
    cr_copy16(slot+8,spki);
    store64(slot+24,ok);
    return ok;
}

fn tv_signed(child,issuer,cache) {
    let checks=load64(cache);
    let slot=cache+8;
    let i=0;
    while i<checks {
        if load64(slot)==child && x509_same(slot+8,issuer+32) {return load64(slot+24);}
        slot=slot+32;i=i+1;
    }
    let next=tv_check_step(checks);
    if !next {return -1;}
    let ok=tls_verify_signature12(issuer+224,load64(child+136),load64(child+104),load64(child+112),
                                  load64(child+120),load64(child+128));
    store64(cache,next);
    return tv_remember(slot,child,issuer+32,ok);
}

// The distance is the number of non-self-issued intermediate CAs, up to
// and including this node. 16 denotes unseen and 17 closed or unusable.
fn tv_choose(child,cert) {
    let d=load64(cert);
    if d<16 && (!child || d<load64(child)) {return cert;}
    return child;
}

fn tv_next(records,count) {
    let child=0;
    let i=0;
    while i<count {
        child=tv_choose(child,records+1312*i);
        i=i+1;
    }
    return child;
}

fn tv_reach(issuer,child,self_issued) {
    store64(issuer,load64(child)+!self_issued);
    store64(issuer+24,child);
    return 1;
}

// Expand a peer at most once, in order of increasing distance. The cost
// of entering a particular issuer is always the same (zero or one), so
// the first verified route to it also has the smallest pathLen charge.
// Only an edge to a separately loaded trust anchor can complete the walk.
fn tv_walk(records,count,trust,now,client) {
    let anchor=records+1312*count;
    let cache=anchor+1312+24;
    store64(cache,0);
    let child=tv_next(records,count);
    while child {
        let i=0;
        while i<tls_trust_count(trust) {
            let p=tls_trust_data(trust,i);
            let n=tls_trust_size(trust,i);
            if tv_parse(p,n,anchor,2,0,child+72,now,client) && tv_candidate(child,anchor) {
                let result=tv_signed(child,anchor,cache);
                if result {return result==1;}
            }
            i=i+1;
        }
        i=1;
        while i<count {
            let issuer=records+1312*i;
            if load64(issuer)==16 && tv_candidate(child,issuer) {
                let result=tv_signed(child,issuer,cache);
                if result<0 {return 0;}
                if result {
                    tv_reach(issuer,child,x509_same(issuer+72,issuer+88));
                }
            }
            i=i+1;
        }
        store64(child,17);
        child=tv_next(records,count);
    }
    return 0;
}

fn tv_path(chain,count,trust,host,hn,now,records,client) {
    let ref=0;
    if !client {
        ref=records+1312*(count+1);
        if !tv_reference(host,hn,ref) {return 0;}
    }
    if !tv_parse(load64(chain),load64(chain+8),records,0,ref,0,now,client) {return 0;}
    let i=1;
    while i<count {
        let cert=records+1312*i;
        let slot=chain+16*i;
        let valid=tv_parse(load64(slot),load64(slot+8),cert,1,0,0,now,client);
        // The client profile requires every supplied issuer to be a
        // well-formed CA usable for client authentication.
        if client && !valid {return 0;}
        store64(cert,17-valid);
        i=i+1;
    }
    return tv_walk(records,count,trust,now,client);
}

fn tv_input(p,n,keyout) {
    return n>=1 && n<=1048576 && cr_span(p,n) && !cr_overlap(p,n,keyout,1088);
}

fn tv_workspace(count) {
    if count<1 || count>16 {return 0;}
    // Peer and anchor records, reference, then one count and 64 checks.
    return 1312*(count+1)+24+8+64*32;
}

fn tv_store_size(trust) {
    if !cr_span(trust,16) || tls_trust_count(trust)<1 || tls_trust_count(trust)>tt_max_count() {return 0;}
    let size=tt_bytes(load64(trust+8));
    if !cr_span(trust,size) {return 0;}
    return size;
}

// The purpose is selected by the public entry point, never by the peer.
fn tv_verify_chain(chain,count,trust,host,hn,now,keyout,client) {
    let size=tv_workspace(count);
    if !size || !cr_span(chain,count*16) || !cr_span(host,hn) ||
       !cr_span(keyout,1088) || cr_overlap(chain,count*16,keyout,1088) ||
       cr_overlap(host,hn,keyout,1088) {return 0;}
    let store_size=tv_store_size(trust);
    if !store_size || cr_overlap(trust,store_size,keyout,1088) {return 0;}
    let i=0;
    while i<count {
        if !tv_input(load64(chain+i*16),load64(chain+i*16+8),keyout) {return 0;}
        i=i+1;
    }
    let records=cr_alloc(size);
    if !records {return 0;}
    let ok=tv_path(chain,count,trust,host,hn,now,records,client);
    if ok {cr_copy(keyout,records+224,1088);}
    cr_free(records,size);
    return ok;
}

// 1..16 leaf-first DER (pointer, length) word pairs. The first entry
// must authenticate host at Unix time now. The others are issuer options.
// On success publish only the owned leaf key. All failure paths return
// zero without modifying the caller's disjoint 1088-byte output.
fn tls_verify_chain(chain,count,trust,host,hn,now,keyout) {
    return tv_verify_chain(chain,count,trust,host,hn,now,keyout,0);
}
