// Source proofs for the executable web certificate verifier. The only
// memory assumptions below are the indicated caller-owned byte spans.
import "../verify.flex";

// The key classification reads only the first word of the owned record.
requires readable_bytes(key,1088) && key>0 && key<=0x7fffffffffffffff-1088;
reads bytes(key,8);
modifies nothing;
ensures result>=0 && result<=5;
ensures (result==1)==(load64(key)==1);
ensures (result==2)==(load64(key)==1027);
ensures (result==3)==(load64(key)==1283);
ensures (result==4)==(load64(key)==2055);
ensures (result==5)==(load64(key)==1539);
fn tv_prove_key_type(key) {return tls_verify_key_type(key);}

requires key<=0 || key>0x7fffffffffffffff-1088;
reads nothing;
modifies nothing;
ensures !result;
fn tv_prove_bad_key(key) {return tls_verify_key_type(key);}

// Complete dispatch on arbitrary 64-bit tags. No truncation or interchange
// of RSA and EC. Only TLS 1.2/X.509 mode permits cross-curve ECDSA hashes.
requires independent==0 || independent==1;
ensures result==((kind==1 && (scheme==1025 || scheme==1281 || scheme==1537 ||
                     scheme==2052 || scheme==2053 || scheme==2054)) ||
    (kind==2 && (scheme==1027 || (independent && (scheme==1283 || scheme==1539)))) ||
    (kind==3 && (scheme==1283 || (independent && (scheme==1027 || scheme==1539)))) ||
    (kind==4 && scheme==2055) ||
    (kind==5 && (scheme==1539 || (independent && (scheme==1027 || scheme==1283)))));
fn tv_prove_scheme(kind,scheme,independent) {return tv_scheme_allowed(kind,scheme,independent);}

// Exact PKCS #1 base OID and parameter forms. The final arc is returned
// only after checking every preceding octet, including the DER tag/length.
requires n>=0 && n<=1048576 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures (result!=0)==(n>=11 && load8(4096)==6 && load8(4097)==9 &&
    load8(4098)==42 && load8(4099)==134 && load8(4100)==72 && load8(4101)==134 &&
    load8(4102)==247 && load8(4103)==13 && load8(4104)==1 && load8(4105)==1 && load8(4106)!=0);
ensures !result || result==load8(4106);
fn tv_prove_pkcs1(n) {return tv_pkcs1(4096,4096+n);}

requires n>=0 && n<=1048576 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result==(n==0 || (n==2 && load8(4096)==5 && load8(4097)==0));
fn tv_prove_parameters(n) {return tv_optional_null(4096,4096+n);}

// Exact public-key allowlist, including curve parameters. RSA-PSS SPKIs
// do not identify unconstrained rsaEncryption keys.
requires n>=0 && n<=1048576 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result==0 || result==1 || result==0x0403 || result==0x0503 || result==0x0603 || result==0x0807;
ensures (result==1)==((n==11 || (n==13 && load8(4107)==5 && load8(4108)==0)) &&
    load64(4096)==0x0df78648862a0906 && load8(4104)==1 && load8(4105)==1 && load8(4106)==1);
ensures (result==0x0403)==(n==19 && load64(4096)==0x023dce48862a0706 && load8(4104)==1 &&
    load8(4105)==6 && load8(4106)==8 && load64(4107)==0x0701033dce48862a);
ensures (result==0x0503)==(n==16 && load64(4096)==0x023dce48862a0706 &&
    load64(4104)==0x220004812b050601);
ensures (result==0x0603)==(n==16 && load64(4096)==0x023dce48862a0706 &&
    load64(4104)==0x230004812b050601);
ensures (result==0x0807)==(n==5 && load8(4096)==6 && load8(4097)==3 &&
    load8(4098)==43 && load8(4099)==101 && load8(4100)==112);
fn tv_prove_spki(n) {return tv_key_algorithm(4096,4096+n);}

// Full SHA-2 AlgorithmIdentifier, including the nested SEQUENCE length.
requires n>=0 && n<=1048576 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures (result!=0)==((n==13 || (n==15 && load8(4109)==5 && load8(4110)==0)) &&
    load8(4096)==48 && load8(4097)==n-2 && load8(4098)==6 && load8(4099)==9 &&
    load64(4100)==0x0204036501488660 && load8(4108)>=1 && load8(4108)<=3);
ensures !result || result==16*(1+load8(4108));
fn tv_prove_sha2(n) {return tv_sha2(4096,4096+n);}

ensures result==0 || result==0x0804 || result==0x0805 || result==0x0806;
ensures (result==0x0804)==(h==32 && mask==32 && salt==32);
ensures (result==0x0805)==(h==48 && mask==48 && salt==48);
ensures (result==0x0806)==(h==64 && mask==64 && salt==64);
fn tv_prove_pss(h,mask,salt) {return tv_pss_scheme(h,mask,salt);}

// Complete signature decoder, including PSS. Only the listed identifiers
// and lengths may pass. For PSS both digest arcs and the final salt length
// must select the very same SHA-2 profile as the returned scheme.
requires n>=0 && n<=1048576 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result==0 || result==0x0401 || result==0x0501 || result==0x0601 ||
    result==0x0403 || result==0x0503 || result==0x0603 || result==0x0807 ||
    result==0x0804 || result==0x0805 || result==0x0806;
ensures (result==0x0807)==(n==5 && load8(4096)==6 && load8(4097)==3 &&
    load8(4098)==43 && load8(4099)==101 && load8(4100)==112);
ensures (result==0x0403 || result==0x0503 || result==0x0603)==(n==10 &&
    load64(4096)==0x043dce48862a0806 && load8(4104)==3 && load8(4105)>=2 && load8(4105)<=4);
ensures !result || n!=10 || result==0x0203+(load8(4105)<<8);
ensures (result==0x0401 || result==0x0501 || result==0x0601)==((n==11 ||
    (n==13 && load8(4107)==5 && load8(4108)==0)) && load64(4096)==0x0df78648862a0906 &&
    load8(4104)==1 && load8(4105)==1 && load8(4106)>=11 && load8(4106)<=13);
ensures !result || (n!=11 && n!=13) || result==1+256*(load8(4106)-7);
ensures result<0x0804 || result>0x0806 || ((n==61 || n==63 || n==65) &&
    load64(4096)==0x0df78648862a0906 && load8(4104)==1 && load8(4105)==1 && load8(4106)==10 &&
    (load8(4110)==13 || load8(4110)==15) && load8(4123)==result-0x0803 &&
    load8(4138+load8(4110))==load8(4123) && load8(4095+n)==16*(result-0x0802));
fn tv_prove_signature(n) {return tv_signature_algorithm(4096,4096+n);}

// Every possible P-384 INTEGER content. A 49th octet is accepted only
// if it is the necessary positive sign byte. Both padding and copying
// lie within one 48-byte destination and exactly consume its width.
requires n>=0 && n<=104 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures (result>0)==(n>0 && n<=49 && ((n<=48 && load8(p)>0 && load8(p)<128) ||
    (n>1 && load8(p)==0 && load8(p+1)>=128)));
ensures result>=0 && result<=48 && result<=n;
ensures !result || (n-result==(load8(p)==0) && 48-result>=0);
fn tv_prove_scalar384(p,n) {return tv_scalar_size(p,n,48);}

// A 66-byte INTEGER must begin with 01 or a required sign guard. The
// public verifier then checks that the integer is below the group order.
requires n>=0 && n<=139 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures (result>0)==(n>0 && n<=66 && ((n<66 && load8(p)>0 && load8(p)<128) ||
    (n==66 && load8(p)==1) || (n>1 && load8(p)==0 && load8(p+1)>=128)));
ensures result>=0 && result<=66 && result<=n;
ensures !result || (n-result==(load8(p)==0) && 66-result>=0);
fn tv_prove_scalar521(p,n) {return tv_scalar_size(p,n,66);}

requires kind==2 || kind==3 || kind==5;
requires scheme==0x0403 || scheme==0x0503 || scheme==0x0603;
ensures result==0 || result==16 || result==32;
fn tv_prove_digest_padding(kind,scheme) {
    let digest=32;
    if scheme==0x0503 {digest=48;}
    if scheme==0x0603 {digest=64;}
    let width=32;
    if kind==3 {width=48;}
    if kind==5 {width=64;}
    let pad=tv_ec_padding(kind,scheme);
    assert digest+pad<=64;
    assert (digest>=width && pad==0) || (digest<width && digest+pad==width);
    return pad;
}

// Legacy zero/negative INTEGER values are confined to trust anchors.
// Redundant leading 00 or ff sign bytes are still refused.
requires n>=0 && n<=1048576 && readable_bytes(p,n);
requires anchor==0 || anchor==1;
reads bytes(p,n);
modifies nothing;
ensures !result || (n>=1 && n<=20);
ensures anchor || result==(n>=1 && n<=20 && load8(p)<128 &&
    (load8(p)!=0 || (n>1 && load8(p+1)>=128)));
ensures !anchor || result==(n>=1 && n<=20 && (n==1 ||
    ((load8(p)!=0 || load8(p+1)>=128) && (load8(p)!=255 || load8(p+1)<128))));
fn tv_prove_serial(p,n,anchor) {return tv_serial(p,n,anchor);}

// Exact typed binary identity match. DNS references and IPv4-mapped
// IPv6 references cannot satisfy a four-byte iPAddress.
requires readable_bytes(4096,24) && n>=0 && n<=1048576 && readable_bytes(8192,n);
reads bytes(4096,24),bytes(8192,n);
modifies nothing;
ensures result==((n==4 || n==16) && load64(4096)==n &&
    (forall i in 0..16: i>=n || load8(4104+i)==load8(8192+i)));
fn tv_prove_ip(n) {return tv_ip_match(4096,8192,n);}

// The critical-extension allowlist is exact. Unsupported constraints and
// mandatory features fail for both settings of the critical flag.
requires critical==0 || critical==1;
ensures result==(id==15 || id==17 || id==19 || id==37 || (!critical && id>=0));
fn tv_prove_extensions(id,critical) {return tv_extension_allowed(id,critical);}

requires n>=0 && n<=128 && readable_bytes(4096,n);
requires critical==0 || critical==1;
reads bytes(4096,n);
modifies nothing;
ensures !critical || result==(n==3 && load8(4096)==85 && load8(4097)==29 &&
    (load8(4098)==15 || load8(4098)==17 || load8(4098)==19 || load8(4098)==37));
ensures n!=3 || load8(4096)!=85 || load8(4097)!=29 || (load8(4098)!=30 && load8(4098)!=33 &&
    load8(4098)!=36 && load8(4098)!=54) || !result;
ensures n!=8 || (load64(4096)!=0x180107050501062b && load64(4096)!=0x0e0107050501062b) || !result;
fn tv_prove_extension_oid(n,critical) {
    return tv_extension_allowed(x509_extension_id(4096,n),critical);
}

// All nine named keyUsage bits on all four supported key types.
requires bits>=0 && bits<=65535 && (bits&127)==0 && (ca==0 || ca==1);
requires tag==1 || tag==0x0403 || tag==0x0503 || tag==0x0807;
ensures !result || (ca && (bits&1024)!=0) || (!ca && (bits&32768)!=0 && (bits&1024)==0);
ensures !result || tag!=0x0807 || (bits&0xc600)==bits;
ensures !result || (bits&384)==0 || (bits&2048)!=0;
ensures (bits!=32768 || ca) && (bits!=1024 || !ca) || result;
fn tv_prove_usage(bits,ca,tag) {return x509_usage_allowed(bits,ca,tag);}

// All input sizes and base addresses, including the adjacent-span case
// and additions near the signed address limit.
requires key>0 && key<=0x7fffffffffffffff-1088;
reads nothing;
modifies nothing;
ensures result==(n>=1 && n<=1048576 && p>0 && p+n>p && (p+n<=key || key+1088<=p));
fn tv_prove_input(p,n,key) {return tv_input(p,n,key);}

// Every accepted peer count leaves one extra CA record, a reference
// buffer and 64 signature cache slots. Each key occupies 1088 bytes.
ensures (result!=0)==(count>=1 && count<=16);
ensures !result || (result>=4704 && result<=24384 && 1312*count+224+1088+24+8+2048==result);
ensures !result || (count*16>=16 && count*16<=256);
fn tv_prove_workspace(count) {return tv_workspace(count);}

// One minimum-selection step, for an empty prefix and every possible
// prefix winner. An unseen, closed or invalid entry cannot be selected.
requires readable_bytes(4096,8) && readable_bytes(8192,8);
requires child==0 || (child==4096 && load64(4096)>=0 && load64(4096)<16);
requires load64(8192)>=0 && load64(8192)<=17;
reads bytes(4096,8),bytes(8192,8);
modifies nothing;
ensures result==child || result==8192;
ensures (!result)==(!child && load64(8192)>=16);
ensures (result==8192)==(load64(8192)<16 && (!child || load64(8192)<load64(4096)));
ensures (result==4096)==(child && load64(4096)<=load64(8192));
fn tv_prove_choose(child) {return tv_choose(child,8192);}

// Before inserting the next CA there are at most fourteen non-self-issued
// CAs in the prefix. Charge exactly one except on self-issued rollover.
requires writable_bytes(4096,32) && readable_bytes(8192,8);
requires load64(8192)>=0 && load64(8192)<=14;
requires self_issued==0 || self_issued==1;
reads bytes(4096,32),bytes(8192,8);
modifies bytes(4096,8),bytes(4120,8);
ensures load64(4096)==load64(8192)+1-self_issued && load64(4096)>=0 && load64(4096)<16;
ensures load64(4120)==8192;
fn tv_prove_reach(self_issued) {return tv_reach(4096,8192,self_issued);}

// Compose the actual state transition with the one-octet DER pathLen
// parser. The initial distance and final INTEGER contents are symbolic.
requires writable_bytes(4096,32) && readable_bytes(8192,8) && readable_bytes(12288,8);
requires load64(8192)>=0 && load64(8192)<=14 && (self_issued==0 || self_issued==1);
requires load8(12288)==48 && load8(12289)==6 && load8(12290)==1 && load8(12291)==1;
requires load8(12292)==255 && load8(12293)==2 && load8(12294)==1;
reads bytes(4096,32),bytes(8192,8),bytes(12288,8);
modifies bytes(4096,8),bytes(4120,8);
ensures result==(load8(12295)<128 && load8(12295)>=load64(8192)+1-self_issued);
fn tv_prove_path_length(self_issued) {
    tv_reach(4096,8192,self_issued);
    return x509_basic(12288,12296,1,load64(4096));
}

// A cache entry includes both the immutable child identity and the
// issuer's SPKI span. No reference to the temporary anchor is stored.
requires writable_bytes(4096,32) && readable_bytes(8192,16);
requires ok==0 || ok==1;
reads bytes(4096,32),bytes(8192,16);
modifies bytes(4096,32);
ensures load64(4096)==child && load64(4104)==load64(8192) && load64(4112)==load64(8200);
ensures load64(4120)==ok && result==ok;
fn tv_prove_cache(child,ok) {return tv_remember(4096,child,8192,ok);}

// The same budget gates both peer and anchor verification attempts.
requires checks>=0;
ensures result>=0 && result<=64;
ensures result==0 || result==checks+1;
ensures (!result)==(checks>=64);
fn tv_prove_budget(checks) {return tv_check_step(checks);}
