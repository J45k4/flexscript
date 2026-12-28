// Local credentials and signature publication. The executable chain-size
// loop carries an additional contract in identity-chain.flex. These checks
// assume no filesystem behavior, cryptographic success or random oracle.
import "../identity.flex";

// Exact input limits, before either source has to be read.
reads nothing;
modifies nothing;
ensures result==(cn>=1 && cn<=524288 && kn>=1 && kn<=65536 &&
    cert>0 && cert+cn>cert && key>0 && key+kn>key);
fn tid_prove_inputs(cert,cn,key,kn) {return tid_input(cert,cn,key,kn);}

reads nothing;
modifies nothing;
ensures !result;
fn tid_prove_early_reject(cert,cn,key,kn) {
    return tls_identity_memory(cert,524289,key,kn) | tls_identity_memory(cert,cn,key,65537);
}

reads nothing;
modifies nothing;
ensures !result;
fn tid_prove_null(scheme,msg,n,out,capacity) {
    return tls_identity_count(0) | tls_identity_chain(0) | tls_identity_kind(0) | tls_identity_free(0)
        | tls_identity_sign(0,scheme,msg,n,out,capacity) | tls_identity_load(0,1) | tls_identity_load(1,0);
}

// Even extreme sizes cannot wrap through the wire budget. Include the
// three length and two extension octets of every CertificateEntry.
ensures (result!=0)==(count>=1 && count<=16 && n>=count && n<=262144 && 8+5*count+n<=262144);
ensures !result || (result==8+5*count+n && result>=14 && result<=262144);
fn tid_prove_wire(count,n) {return tid_wire_size(count,n);}

// Chain pointers, public key, private workspace and DER payload are
// disjoint at every legal index. Test offsets independently of the base.
requires i>=0 && i<16;
reads nothing;
modifies nothing;
ensures result==16+16*i && result+16<=272;
fn tid_prove_layout(i) {
    let slot=tls_identity_chain(4096)+16*i;
    let pub=tid_public(4096);let secret=tid_secret(4096);let der=tid_der(4096);
    assert slot+16<=pub;
    assert pub+1088==secret && secret+7200==der && der-4096==8560;
    return slot-4096;
}

// Restrict the signing gate to the three implemented key families.
// P-256 has an eight-byte minimum and its final DER size is checked
// again before publication. Only RSA depends on the modulus width.
ensures result==0 || result==8 || result==64 || (result>=256 && result<=1024);
ensures (result==8)==(kind==2 && scheme==0x0403);
ensures (result==64)==(kind==4 && scheme==0x0807);
ensures (result>=256)==(kind==1 && k>=256 && k<=1024 &&
    (scheme==0x0401 || scheme==0x0501 || scheme==0x0601 || scheme==0x0804 || scheme==0x0805 || scheme==0x0806));
ensures result<256 || result==k;
fn tid_prove_scheme(kind,scheme,k) {return tid_minimum(kind,scheme,k);}

requires id>0 && size>=8561 && size<=270691 && id<=0x7fffffffffffffff-size;
reads nothing;
modifies nothing;
ensures !result || (capacity>=1 && out>0 && out<=0x7fffffffffffffff-capacity);
ensures !result || (out+capacity<=id || id+size<=out);
ensures !result || (n>=0 && msg>=0 && (msg || !n) && msg<=0x7fffffffffffffff-n);
ensures !result || !n || ((msg+n<=id || id+size<=msg) && (msg+n<=out || out+capacity<=msg));
fn tid_prove_sign_spans(id,size,msg,n,out,capacity) {return tid_sign_input(id,size,msg,n,out,capacity);}

// No public-key operation, signature read, or output write is reachable
// for a failed candidate, an oversized signature or insufficient capacity.
requires sn<1 || sn>1024 || sn>capacity;
reads nothing;
modifies nothing;
ensures !result;
fn tid_prove_no_publish(pub,scheme,msg,n,sig,sn,out,capacity) {
    return tid_publish(pub,scheme,msg,n,sig,sn,out,capacity);
}

// Check each complete PEM label at its exact length. The overlapping
// final word includes every dash. The END label must match the BEGIN.
requires readable_bytes(4096,27);
reads bytes(4096,27);
modifies nothing;
ensures result==0 || result==1;
ensures (result==1)==(load64(4096)==0x4745422d2d2d2d2d && load64(4104)==0x4156495250204e49
    && load64(4112)==0x2d2d59454b204554 && load64(4115)==0x2d2d2d2d2d59454b);
fn tid_prove_begin_pkcs8() {return tid_begin(4096,27);}

requires readable_bytes(4096,31);
reads bytes(4096,31);
modifies nothing;
ensures result==0 || result==2;
ensures (result==2)==(load64(4096)==0x4745422d2d2d2d2d && load64(4104)==0x5020415352204e49
    && load64(4112)==0x4b20455441564952 && load64(4119)==0x2d2d2d2d2d59454b);
fn tid_prove_begin_rsa() {return tid_begin(4096,31);}

requires readable_bytes(4096,30);
reads bytes(4096,30);
modifies nothing;
ensures result==0 || result==3;
ensures (result==3)==(load64(4096)==0x4745422d2d2d2d2d && load64(4104)==0x5250204345204e49
    && load64(4112)==0x454b204554415649 && load64(4118)==0x2d2d2d2d2d59454b);
fn tid_prove_begin_ec() {return tid_begin(4096,30);}

requires readable_bytes(4096,25);
reads bytes(4096,25);
modifies nothing;
ensures result==(label==1 && load64(4096)==0x444e452d2d2d2d2d && load64(4104)==0x4554415649525020
    && load64(4112)==0x2d2d2d2d59454b20 && load64(4113)==0x2d2d2d2d2d59454b);
fn tid_prove_end_pkcs8(label) {return tid_end(4096,25,label);}

requires readable_bytes(4096,29);
reads bytes(4096,29);
modifies nothing;
ensures result==(label==2 && load64(4096)==0x444e452d2d2d2d2d && load64(4104)==0x4952502041535220
    && load64(4112)==0x59454b2045544156 && load64(4117)==0x2d2d2d2d2d59454b);
fn tid_prove_end_rsa(label) {return tid_end(4096,29,label);}

requires readable_bytes(4096,28);
reads bytes(4096,28);
modifies nothing;
ensures result==(label==3 && load64(4096)==0x444e452d2d2d2d2d && load64(4104)==0x5649525020434520
    && load64(4112)==0x2d59454b20455441 && load64(4116)==0x2d2d2d2d2d59454b);
fn tid_prove_end_ec(label) {return tid_end(4096,28,label);}

// PrivateKeyInfo version zero, two-prime RSAPrivateKey version zero
// and ECPrivateKey version one. These tags distinguish all three.
requires n>=0 && n<=65536 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result>=0 && result<=3;
ensures (result==1)==(n>=4 && load8(4096)==2 && load8(4097)==1 && !load8(4098) && load8(4099)==48);
ensures (result==2)==(n>=4 && load8(4096)==2 && load8(4097)==1 && !load8(4098) && load8(4099)==2);
ensures (result==3)==(n>=4 && load8(4096)==2 && load8(4097)==1 && load8(4098)==1 && load8(4099)==4);
fn tid_prove_format(n) {return tid_format(4096,4096+n);}

// Check every byte of the optional SEC1 fields against the P-256 OID
// and the leaf's uncompressed point, including zero unused bits.
requires n>=0 && n<=65536 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result==(n>=12 && load8(4096)==160 && load8(4097)==10 && load8(4098)==6 && load8(4099)==8
    && load64(4100)==0x0701033dce48862a);
fn tid_prove_curve(n) {return tid_prime256(4096,4096+n);}

requires n>=0 && n<=65536 && readable_bytes(4096,n) && readable_bytes(131072,64);
reads bytes(4096,n),bytes(131072,64);
modifies nothing;
ensures result==(n==70 && load8(4096)==161 && load8(4097)==68 && load8(4098)==3
    && load8(4099)==66 && !load8(4100) && load8(4101)==4
    && (forall i in 0..64: load8(4102+i)==load8(131072+i)));
fn tid_prove_point(n) {return tid_ec_point(4096,4096+n,131072);}

// Every accepted magnitude has nonzero first byte and fits its limb
// slot. A discarded 00 octet must protect an otherwise negative INTEGER.
requires n>=0 && n<=65536 && limit>=1 && limit<=1024 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (n>=1 && n-!load8(p)<=limit && load8(p)<128);
ensures !result || load8(p) || (n>=2 && load8(p+1)>=128);
fn tid_prove_positive(p,n,limit) {return tid_positive(p,n,limit);}

// Keep the DER end cursor distinct from the possibly rejected result.
// An accepted result must equal that cursor before dropping a sign octet.
requires n>=0 && n<=65536 && limit>=1 && limit<=1024 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures !result || (result>=4099 && result<=4096+n && load8(4096)==2);
fn tid_prove_integer(n,limit) {
    let q=tid_integer(4096,4096+n,limit);
    if q {
        let end=x509_end(4096,4096+n,2);
        let b=x509_body(4096);
        let skip=!load8(b);
        let m=tid_magnitude(4096);
        assert q==end;
        assert m==b+skip && m<q;
        assert end-b-skip<=limit;
        assert load8(b)<128;
        if skip {assert load8(b+1)>=128;}
    }
    return q;
}

// The private record fits the widest modulus. The reduction product
// ends before its residue. The encoded message and MGF1 scratch fit
// before the 28-width branch workspace is reused for exponentiation.
requires k>=256 && k<=1024;
ensures result>=k && result<=1024 && (result&7)==0;
ensures 32+7*result<=7200 && 2*result+result+8<=4*result;
ensures k+136<=28*result && 4*result+28*result<=32768;
fn tid_prove_rsa_space(k) {return sir_width(k);}

// All three TLS SHA-2 profiles use a 19-byte DigestInfo prefix plus
// the padding separator. Include the SHA-384 case absent from SSH.
requires h==32 || h==48 || h==64;
requires writable_bytes(4096,20);
reads bytes(4096,20);
modifies bytes(4096,20);
ensures load64(4096)==(0x6009060d30013000+(h+16)*65536);
ensures load64(4104)==0x0002040365014886+(((h>>4)-1)<<56);
ensures load8(4112)==5 && !load8(4113) && load8(4114)==4 && load8(4115)==h;
fn tid_prove_digest_info(h) {sir_digest_info(4096,h);return 1;}

// Unused high bits are clear and EM is below the modulus. The leading
// 01 case requires a full zero octet and preserves the next masked byte.
requires first>=1 && first<=255 && k>=256 && k<=1024 && writable_bytes(4096,k);
reads bytes(4096,2),bytes(4096+k-1,1);
modifies bytes(4096,2),bytes(4096+k-1,1);
ensures result==1 && load8(4096+k-1)==188 && load8(4096)<first;
ensures first!=1 || (!load8(4096) && load8(4097)==old(load8(4097)));
ensures first==1 || load8(4096)<128;
fn tid_prove_pss_header(k,first) {
    let ok=tid_pss_finish(4096,k,first);
    let mask=cr_rsa_pss_header(4096,k,first);
    assert mask>0;
    return ok;
}
