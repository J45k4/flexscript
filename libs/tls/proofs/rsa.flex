// Selected functional and memory properties of the RSA wire profile and
// encoding checks. All imported procedures below are executable bodies.
import "../../crypto/rsa.flex";

requires mn>=0 && mn<=1025 && m>0 && m<=0x7fffffffffffffff-mn;
requires readable_bytes(m,mn);
reads bytes(m,mn);
modifies nothing;
ensures result==(mn>=256 && mn<=1024 && load8(m)!=0 &&
    (mn!=256 || (load8(m)&128)!=0) && (load8(m+mn-1)&1)!=0 &&
    e>1 && e<0x100000000 && (e&1)!=0);
fn rsa_prove_public(m,mn,e) {return crypto_rsa_public_valid(m,mn,e);}

requires mn<256 || mn>1024 || m<=0 || m>0x7fffffffffffffff-mn;
reads nothing;
modifies nothing;
ensures !result;
fn rsa_prove_invalid_key_span(m,mn,e) {return crypto_rsa_public_valid(m,mn,e);}

// Exact dispatch over an arbitrary word, including nonzero high bits.
ensures result==0 || result==32 || result==48 || result==64;
ensures (result==32)==(scheme==0x0401 || scheme==0x0804);
ensures (result==48)==(scheme==0x0501 || scheme==0x0805);
ensures (result==64)==(scheme==0x0601 || scheme==0x0806);
ensures (result && scheme>=0x0804)==(scheme==0x0804 || scheme==0x0805 || scheme==0x0806);
fn rsa_prove_scheme(scheme) {return cr_rsa_digest_size(scheme);}

// The TLS and X.509 entry point requires a full-width signature even
// when the highest signature byte would be zero.
requires mn>=256 && mn<=1024;
reads nothing;
modifies nothing;
ensures result==(sn==mn && sig>0 && sig<=0x7fffffffffffffff-mn &&
    n>=0 && msg>=0 && (msg>0 || n==0) && msg<=0x7fffffffffffffff-n);
fn rsa_prove_signature_width(mn,msg,n,sig,sn) {
    return cr_rsa_spans(mn,msg,n,sig,sn);
}

// The first array in the public workspace fits M', the MGF seed and
// counter, and one mask block. Recovery returns EM in the fourth array.
requires mn>=256 && mn<=1024;
ensures result>=512 && result<=2048 && (result&7)==0;
ensures 136+68+64<=result && 5*result<=10240;
ensures 3*result+result/2-mn>=3*result && 3*result+result/2<4*result;
fn rsa_prove_workspace(mn) {return shk_rsa_width(mn);}

// SHA-384 PKCS#1 uses FF padding, PSS uses zero padding. Whichever
// pattern is selected, all 64 arbitrary bytes must match it.
requires readable_bytes(4096,64);
reads bytes(4096,64);
modifies nothing;
ensures result==(forall i in 0..64: load8(4096+i)==255);
fn rsa_prove_pad_ff() {return cr_rsa_pad64(4096,255);}

requires readable_bytes(4096,64);
reads bytes(4096,64);
modifies nothing;
ensures result==(forall i in 0..64: load8(4096+i)==0);
fn rsa_prove_pad_zero() {return cr_rsa_pad64(4096,0);}

// For every padding octet, the check at its 64-byte stride covers it,
// including when the last window overlaps. All loads stay inside PS.
requires n>=64 && n<=1024 && index>=0 && index<n;
ensures result>=0 && result+64<=n && result<=index && index<result+64;
fn rsa_prove_pad_window(n,index) {return cr_rsa_min(index&(~63),n-64);}

// Separator, DER tag and length, SHA-384 OID, NULL, OCTET STRING, and
// every digest byte. The check is bidirectional on arbitrary contents.
requires readable_bytes(4096,68) && readable_bytes(8192,48);
reads bytes(4096,68),bytes(8192,48);
modifies nothing;
ensures result==(load8(4096)==0 && load8(4097)==48 && load8(4098)==65 &&
    load8(4099)==48 && load8(4100)==13 && load8(4101)==6 && load8(4102)==9 &&
    load8(4103)==96 && load8(4104)==134 && load8(4105)==72 && load8(4106)==1 &&
    load8(4107)==101 && load8(4108)==3 && load8(4109)==4 && load8(4110)==2 &&
    load8(4111)==2 && load8(4112)==5 && load8(4113)==0 && load8(4114)==4 &&
    load8(4115)==48 && (forall i in 0..48: load8(4116+i)==load8(8192+i)));
fn rsa_prove_digest384() {return cr_rsa_tail384(4096,8192);}

// mask+1 is the largest power of two no greater than the leading
// modulus octet, except when emLen is one less than the modulus width.
requires first>=1 && first<=255;
ensures result>=1 && result<=255 && (result&(result+1))==0;
ensures first!=1 || result==255;
ensures first==1 || (result+1<=first && first<2*(result+1));
fn rsa_prove_mask(first) {return cr_rsa_pss_mask(first);}

// Check the full leading-octet policy independently of the mask
// computation. The trailing 0xbc is mandatory for every modulus width.
requires first>=1 && first<=255 && mn>=256 && mn<=1024;
requires readable_bytes(4096,mn);
reads bytes(4096,2),bytes(4096+mn-1,1);
modifies nothing;
ensures (result!=0)==(load8(4096+mn-1)==188 &&
    ((first==1 && load8(4096)==0) ||
     (first>=2 && load8(4096)<2) || (first>=4 && load8(4096)<4) ||
     (first>=8 && load8(4096)<8) || (first>=16 && load8(4096)<16) ||
     (first>=32 && load8(4096)<32) || (first>=64 && load8(4096)<64) ||
     (first>=128 && load8(4096)<128)));
fn rsa_prove_pss_header(mn,first) {
    let mask=cr_rsa_pss_header(4096,mn,first);
    let expected=cr_rsa_pss_mask(first);
    assert !mask || mask==expected;
    return mask;
}

// DB = zero padding || 01 || salt. The salt ends exactly where H begins,
// and H ends immediately before the trailer. The smallest DB still fits.
requires first>=1 && first<=255 && mn>=256 && mn<=1024;
requires h==32 || h==48 || h==64;
ensures result>=190 && result<=991 && result-h-1>=125;
ensures (first==1)+result+h==mn-1;
ensures (result-h-1)+1+h==result;
fn rsa_prove_db_size(mn,first,h) {return cr_rsa_pss_db_size(mn,first,h);}

// Partial last blocks never reach H. A full nonfinal block always
// advances by a digest, and at most 31 mask digests are needed.
requires h==32 || h==48 || h==64;
requires left>=1 && left<=991 && at>=0 && at<=991-left;
requires counter>=0 && counter<=31 && at>=32*counter;
ensures result>0 && result<=h && result<=left;
ensures result==left || result==h;
ensures counter<31 && (result==left || at+result>=32*(counter+1));
fn rsa_prove_mgf_step(left,at,h,counter) {return cr_rsa_min(left,h);}

requires h==32 || h==48 || h==64;
requires counter>=0 && counter<31;
requires writable_bytes(4096,68);
reads bytes(4096,68);
modifies bytes(4096+h,4);
ensures load8(4096+h)==0 && load8(4097+h)==0 && load8(4098+h)==0;
ensures load8(4099+h)==counter;
fn rsa_prove_counter(h,counter) {return cr_store32be(4096+h,counter);}

// M' at 4096 contains the original mHash starting at 4104. Appending
// the salt preserves that digest and writes exactly the required fields.
requires writable_bytes(4096,72) && readable_bytes(8192,32);
reads bytes(4096,72),bytes(8192,32);
modifies bytes(4096,8),bytes(4136,32);
ensures result==72 && load64(4096)==0;
ensures forall k in 0..32: load8(4104+k)==old(load8(4104+k)) && load8(4136+k)==load8(8192+k);
fn rsa_prove_pss_input256() {return cr_rsa_pss_input(4096,8192,32);}

requires writable_bytes(4096,104) && readable_bytes(8192,48);
reads bytes(4096,104),bytes(8192,48);
modifies bytes(4096,8),bytes(4152,48);
ensures result==104 && load64(4096)==0;
ensures forall k in 0..48: load8(4104+k)==old(load8(4104+k)) && load8(4152+k)==load8(8192+k);
fn rsa_prove_pss_input384() {return cr_rsa_pss_input(4096,8192,48);}

requires writable_bytes(4096,136) && readable_bytes(8192,64);
reads bytes(4096,136),bytes(8192,64);
modifies bytes(4096,8),bytes(4168,64);
ensures result==136 && load64(4096)==0;
ensures forall k in 0..64: load8(4104+k)==old(load8(4104+k)) && load8(4168+k)==load8(8192+k);
fn rsa_prove_pss_input512() {return cr_rsa_pss_input(4096,8192,64);}
