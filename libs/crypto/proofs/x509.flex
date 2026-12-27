// Check the production parser and policy helpers without a trusted contract.
// The only memory premises below are readable, nonwrapping input bytes.
import "../x509-extensions.flex";

// All byte values in each DER length form. Check minimal encoding, exact
// decoding and capacity (including exact fits) at the executable reader.
requires n>=2 && n<=1048576 && readable_bytes(p,n);
requires load8(p)==48 && load8(p+1)<128;
reads bytes(p,n);
modifies nothing;
ensures (result!=0)==(n>=2+load8(p+1));
ensures !result || result==2+load8(p+1);
fn x509_prove_short(p,n) {return x509_size(p,n,48);}

requires n>=3 && n<=1048576 && readable_bytes(p,n);
requires load8(p)==48 && load8(p+1)==129;
reads bytes(p,n);
modifies nothing;
ensures (result!=0)==(load8(p+2)>=128 && n>=3+load8(p+2));
ensures !result || result==3+load8(p+2);
fn x509_prove_long1(p,n) {return x509_size(p,n,48);}

requires n>=4 && n<=1048576 && readable_bytes(p,n);
requires load8(p)==48 && load8(p+1)==130;
reads bytes(p,n);
modifies nothing;
ensures (result!=0)==(load8(p+2)>0 && n>=4+((load8(p+2)<<8)|load8(p+3)));
ensures !result || result==4+((load8(p+2)<<8)|load8(p+3));
fn x509_prove_long2(p,n) {return x509_size(p,n,48);}

requires n>=5 && n<=1048576 && readable_bytes(p,n);
requires load8(p)==48 && load8(p+1)==131;
reads bytes(p,n);
modifies nothing;
ensures (result!=0)==(load8(p+2)>0 && n>=5+((load8(p+2)<<16)|(load8(p+3)<<8)|load8(p+4)));
ensures !result || result==5+((load8(p+2)<<16)|(load8(p+3)<<8)|load8(p+4));
fn x509_prove_long3(p,n) {return x509_size(p,n,48);}

// Also check the tag and actual header byte loads, including truncations.
requires p>0 && n>=0 && n<=1048576 && p<=0x7fffffffffffffff-n;
requires readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>=2 && result<=n);
ensures !result || (n>=2 && load8(p)==tag && tag!=0 && (tag&31)!=31);
fn x509_prove_tlv(p,n,tag) {
    let size=x509_size(p,n,tag);
    if size {
        let b=x509_header(p);
        assert b>=2 && b<=5 && b<=size;
    }
    return size;
}

// Indefinite and excessive length encodings are always rejected, regardless
// of the tag, parent contents or available payload bytes.
requires n>=2 && n<=1048576 && readable_bytes(p,n);
requires load8(p+1)==128 || load8(p+1)>=132;
reads bytes(p,n);
modifies nothing;
ensures result==0;
fn x509_prove_bad_width(p,n,tag) {return x509_size(p,n,tag);}

// Exact allowlist on arbitrary AlgorithmIdentifier contents, independently
// spelling out the wire bytes. No extra parameters, alternate curve or NULL.
requires p>0 && n>=0 && n<=1048576 && p<=0x7fffffffffffffff-n && readable_bytes(p,n);
requires key==0 || key==1;
reads bytes(p,n);
modifies nothing;
ensures result==0 || result==0x0807 || result==0x0403;
ensures (result==0x0807)==(n==5 && load8(p)==6 && load8(p+1)==3 &&
    load8(p+2)==43 && load8(p+3)==101 && load8(p+4)==112);
ensures (result==0x0403 && !key)==(!key && n==10 && load8(p)==6 && load8(p+1)==8 &&
    load8(p+2)==42 && load8(p+3)==134 && load8(p+4)==72 && load8(p+5)==206 &&
    load8(p+6)==61 && load8(p+7)==4 && load8(p+8)==3 && load8(p+9)==2);
ensures (result==0x0403 && key)==(key && n==19 && load8(p)==6 && load8(p+1)==7 &&
    load8(p+2)==42 && load8(p+3)==134 && load8(p+4)==72 && load8(p+5)==206 &&
    load8(p+6)==61 && load8(p+7)==2 && load8(p+8)==1 && load8(p+9)==6 && load8(p+10)==8 &&
    load8(p+11)==42 && load8(p+12)==134 && load8(p+13)==72 && load8(p+14)==206 &&
    load8(p+15)==61 && load8(p+16)==3 && load8(p+17)==1 && load8(p+18)==7);
fn x509_prove_algorithm(p,n,key) {return x509_algorithm(p,p+n,key);}

// Canonical unsigned INTEGER contents, including empty and zero encodings.
requires n>=0 && n<=1048576;
requires readable_bytes(p,n);
requires allow==0 || allow==1;
reads bytes(p,n);
modifies nothing;
ensures result==(n>0 && load8(p)<128 && (load8(p)>0 || (n==1 && allow) || (n>1 && load8(p+1)>=128)));
fn x509_prove_uint(p,n,allow) {return x509_uint(p,n,allow);}

// Check the ECDSA scalar parser's actual syntax-only mode for all lengths
// fitting in a TLS signature. A 33rd byte must be a required sign octet.
requires p>0 && n>=0 && n<=72 && p<=0x7fffffffffffffff-n && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n>0 && n<=33 && load8(p)<128 && ((load8(p)>0 && n<=32) || (load8(p)==0 && n>1 && load8(p+1)>=128)));
fn x509_prove_scalar(p,n) {return x509_scalar(p,p+n,0);}

requires readable_bytes(p,2);
reads bytes(p,2);
modifies nothing;
ensures (result>=0)==(load8(p)>=48 && load8(p)<=57 && load8(p+1)>=48 && load8(p+1)<=57);
ensures result<0 || (result<=99 && result==10*load8(p)+load8(p+1)-528);
fn x509_prove_decimal(p) {return x509_decimal_pair(p);}

// No signed wraparound can turn a reversed or invalid interval into success.
ensures result==(before>0x8000000000000000 && after>0x8000000000000000 && now>=before && now<=after);
ensures !result || before<=after;
fn x509_prove_window(before,after,now) {return x509_in_window(before,after,now);}

// Every pair of ASCII bytes matches iff identical or an upper/lowercase pair.
requires a>=0 && a<128 && b>=0 && b<128;
ensures result==(a==b || (a>=65 && a<=90 && b==a+32) || (b>=65 && b<=90 && a==b+32));
fn x509_prove_case(a,b) {return x509_lower(a)==x509_lower(b);}

// All 512 possible keyUsage bit combinations. The TLS roles are disjoint.
requires bits>=0 && bits<=65535 && (bits&127)==0;
requires scheme==0x0807 || scheme==0x0403;
requires ca==0 || ca==1;
ensures !result || (ca && (bits&1024)!=0) || (!ca && (bits&32768)!=0 && (bits&1024)==0);
ensures !result || scheme!=0x0807 || (bits&0xc600)==bits;
ensures !result || (bits&384)==0 || (bits&2048)!=0;
ensures (bits!=32768 || ca) && (bits!=1024 || !ca) || result;
fn x509_prove_key_usage(bits,ca,scheme) {return x509_usage_allowed(bits,ca,scheme);}

// For any 2.5.29.* single-octet arc, unsupported constraints are refused
// independently of the extension's critical flag.
requires readable_bytes(p,3);
requires load8(p)==85 && load8(p+1)==29 && load8(p+2)<128;
reads bytes(p,3);
modifies nothing;
ensures (result<0)==(load8(p+2)==30 || load8(p+2)==33 || load8(p+2)==36 || load8(p+2)==54);
ensures result<0 || result==load8(p+2);
fn x509_prove_constraints(p) {return x509_extension_id(p,3);}

// A leaf may never carry cA=TRUE or a pathLenConstraint. Only the exact
// empty DER SEQUENCE denotes an explicit basicConstraints for a leaf.
requires p>0 && n>=0 && n<=1048576 && p<=0x7fffffffffffffff-n;
requires readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n==2 && load8(p)==48 && load8(p+1)==0);
fn x509_prove_leaf_constraints(p,n) {return x509_basic(p,p+n,0,0);}

// For arbitrary pathLenConstraint INTEGER contents, accepting a depth is
// equivalent to a canonical nonnegative integer >= that depth. All values
// beyond one octet are >= 128, larger than every admitted chain depth.
requires n>=0 && n<=1048576 && readable_bytes(p,n);
requires below>=0 && below<=16;
reads bytes(p,n);
modifies nothing;
ensures result==(n>0 && load8(p)<128 && ((n==1 && below<=load8(p)) || (n>1 && (load8(p)>0 || load8(p+1)>=128))));
fn x509_prove_depth(p,n,below) {return x509_permitted_depth(p,n,below);}

// Also compose the full CA parser on an eight-byte BC at a fixed address.
// The depth and final octet are symbolic, including all negative encodings.
requires p==4096 && readable_bytes(p,8);
requires load8(p)==48 && load8(p+1)==6 && load8(p+2)==1 && load8(p+3)==1;
requires load8(p+4)==255 && load8(p+5)==2 && load8(p+6)==1;
requires below>=0 && below<=16;
reads bytes(p,8);
modifies nothing;
ensures result==(load8(p+7)<128 && below<=load8(p+7));
fn x509_prove_path_length(p,below) {return x509_basic(p,p+8,1,below);}
