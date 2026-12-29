import "../credential.flex";

// A bounded CTAPHID message has space for the command byte. Only GetInfo
// has no request map. A response must include status and one or more bytes.
ensures result==(cap>0 && ((cmd==4 && n==0) ||
    ((cmd==1 || cmd==2 || cmd==6) && n>=1 && n<=7608)));
ensures !result || (n+1>0 && n+1<=7609);
fn fct_prove_request(cmd,n,cap) {return fido_ctap_size(cmd,n,cap);}

ensures (result>0)==(got>=2 && got<=7609 && got-1<=cap && status==0);
ensures result<=0 || (result==got-1 && result<=cap);
ensures got!= -2 || result== -2;
ensures got!= -3 || result== -3;
ensures got<1 || got>7609 || status<=0 || status>255 || result== -256-status;
fn fct_prove_response(got,status,cap) {return fido_ctap_result(got,status,cap);}

// Exact allowlist for the combination of key type, curve and algorithm.
// The RSA profile independently checks the modulus and exponent bytes.
ensures result==((alg== -7 && kty==2 && curve==1 && count==5) ||
    (alg== -8 && kty==1 && curve==6 && count==4) || (alg== -257 && kty==3 && count==4));
fn fct_prove_key(alg,kty,curve,count) {return fido_key_shape(alg,kty,curve,count);}

ensures (result==0)==(alg!= -7 && alg!= -8 && alg!= -257);
ensures (result==32)==(alg== -8);
ensures (result==64)==(alg== -7);
ensures (result==256)==(alg== -257);
fn fct_prove_key_width(alg) {return fido_pub_size(alg);}

ensures result==(alg== -7 || alg== -8);
fn fct_prove_device_algorithm(alg) {return fido_device_algorithm(alg);}

// UP on every operation. UV is independent from UP. BS implies BE.
// Reserved bits are zero and AT occurs exactly on enrollment.
ensures result==(flags>=0 && flags<=255 && (flags&35)==1 &&
    ((flags&24)!=16) && ((creating==1 && (flags&64)!=0) || (creating==0 && (flags&64)==0)) &&
    (uv==0 || (uv==1 && (flags&4)!=0)));
fn fct_prove_flags(flags,creating,uv) {return fido_flags(flags,creating,uv);}

// After the 55-byte fixed registration prefix there must be exactly
// enough space for a nonempty ID and at least one byte of COSE.
ensures result==(n>=57 && n<=8192 && id>=1 && id<=1024 && id+55<n);
ensures !result || (55+id>55 && n-55-id>=1 && n+544<=8736);
fn fct_prove_credential(n,id) {return fido_cred_extent(n,id);}

// A signature failure or a counter regression cannot be represented
// by the valid counter zero. Zero-to-zero is the counterless exception.
ensures (result>=0)==(ok==1 && previous>=0 && current>=0 && current<=0xffffffff
    && (current>previous || (previous==0 && current==0)));
ensures result== -1 || (result==current && result>=0 && result<=0xffffffff);
fn fct_prove_counter(previous,current,ok) {return fido_verified_counter(previous,current,ok);}

// The registration counter is the big-endian word at data offset 33.
// The preflight rejects a smaller value or an out-of-range word.
requires readable_bytes(4673,4);
reads bytes(4673,4);
modifies nothing;
ensures result==(previous<=0xffffffff &&
    previous>=((load8(4673)<<24)|(load8(4674)<<16)|(load8(4675)<<8)|load8(4676)));
fn fct_prove_floor(previous) {return fido_counter_floor(4096,previous);}

// Early rejection does not need a device, readable PIN or output buffer.
// RS256 is available for existing web credentials only.
reads nothing;
modifies nothing;
ensures result==0;
fn fct_prove_reject(dev,rp,pub,id,n,hash,uv,pin,pn,out) {
    return fido_assert_raw(dev,rp,-257,pub,id,n,hash,uv,pin,pn,out);
}

requires writable_bytes(4096,24) && writable_bytes(8192,64);
// An unsupported future protocol must not emit a MAC.
reads bytes(4096,24),bytes(8192,64);
modifies bytes(4096,24);
ensures result==0 && load64(4112)== -1;
fn fct_prove_reject_protocol(mac) {
    return fido_pin_fields(fc_writer(4096,8192,64),6,3,mac);
}
