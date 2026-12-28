// Contracts on the executable file and agent login paths. No assumed
// model of cryptographic success, the network, clock or filesystem.
import "../identity-agent.flex";

// A signed but untrusted client and a server must both reject these
// public APIs before accessing even the config or agent path.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8),bytes(4120,16);
ensures result==0;
fn si_prove_trust(config,path) {
    store64(4104,0);store64(4120,0);store64(4128,1);
    let a=ssh_auth_config(4096,config)|ssh_auth_config_agent(4096,config,path);
    store64(4104,1);store64(4128,2);
    return a|ssh_auth_config(4096,config)|ssh_auth_config_agent(4096,config,path);
}

requires n<1 || n>65536;
reads nothing;
modifies nothing;
ensures result==0;
fn si_prove_size(w,n,out) {return si_envelope(w,n)|si_public_line(w,n,out);}

// A bad supplied passphrase span fails locally before starting the
// service, looking at the path or touching the authentication deadline.
requires n<0 || n>1048576 || (pass==0 && n>0);
reads nothing;
modifies nothing;
ensures result== -1;
fn si_prove_passphrase(s,user,path,pass,n) {return su_file_send(s,user,path,pass,n);}

// Bound each part of the shared allocation, including one excess byte
// for EOF detection, the largest RSA key and both ECDSA scratch values.
ensures result;
fn si_prove_storage() {
    return si_raw(0)>=288 && si_raw(0)+65537<=si_pass(0)
        && si_pass(0)+4096<=si_secret(0) && si_secret(0)+7200<=si_signature(0)
        && si_signature(0)+32+2048+1024+96<=si_certificate(0)
        && si_certificate(0)+32768<=si_subject(0) && si_subject(0)+2048<=si_size();
}

// All candidate frames have room for the checkints and comment. For
// P-256 the repeated 104 bytes and a nonempty mpint must fit too.
ensures !result || (block==8 || block==16);
ensures !result || (n>=121 && n<=65536 && (n&(block-1))==0);
ensures !result || (id==1 && bn==51 && n>=131)
    || (id==2 && bn==104 && n>=8+bn+5+4)
    || (id==3 && bn>=277 && bn<=1049 && n>=8+bn+4*5+4);
fn si_prove_frame(id,bn,n,block) {return si_frame(id,bn,n,block);}

// The cipher and batching policy can refuse a prompt without any access
// to credentials, session state, the terminal or other input descriptors.
reads nothing;
modifies nothing;
ensures result== -(block!=8);
fn si_prove_batch(s,block,pass) {return scl_identity_pass(s,block,pass,1);}

// Public offer and inner signature IDs. In particular 3 and 7 may use
// SHA-512, 4 and 8 may use SHA-256. No family can select another.
ensures result>=0 && result<=4;
ensures (result==1)==(key==1 && (id==1 || id==5));
ensures (result==2)==(key==2 && (id==2 || id==6));
ensures (result==3)==(key==3 && (id==3 || id==7));
ensures (result==4)==(key==3 && (id==4 || id==8));
fn si_prove_algorithm(key,id) {return si_algorithm(key,id);}

// Reject a different-length certificate subject before touching either
// key. Compare all P-256 fields including the point and both names.
requires size!=bn || size<=0;
reads nothing;
modifies nothing;
ensures !result;
fn si_prove_subject_size(subject,size,blob,bn) {return shost_same(subject,size,blob,bn);}

requires readable_bytes(4096,104) && readable_bytes(8192,104);
reads bytes(4096,104),bytes(8192,104);
modifies nothing;
ensures !result || (forall i in 0..40: load8(4096+i)==load8(8192+i));
ensures !result || (forall j in 40..104: load8(4096+j)==load8(8192+j));
fn si_prove_subject_ec() {return shost_same(4096,104,8192,104);}

// Even the longest offer fits alongside the fixed service fields,
// maximum username, algorithm name and full bounded signature blob.
ensures !result || (id>=1 && id<=8 && bn>=1 && bn<=32768);
ensures !result || (bn+8+64+1+4+255+4+14+4+9+1+4+2048<=65536);
ensures !result || id>4 || (id==1 && bn==51) || (id==2 && bn==104)
    || ((id==3 || id==4) && bn>=277 && bn<=1049);
fn si_prove_offer_size(id,bn) {return si_offer_size(id,bn);}

ensures result==((id==3 || id==7) && reply==0);
ensures !result || (id+1==4 || id+1==8);
fn si_prove_retry(id,reply) {return si_retry(id,reply);}

// Neither a mismatched length nor a packet claiming success permits a
// signature, regardless of the advertised certificate size.
requires size>=1 && size<=32840;
requires n>=1 && n<=262144 && n!=size+1;
requires writable_bytes(4096,1064);
reads bytes(4096,1064);
modifies bytes(5024,32),bytes(5125,1);
ensures result== -1;
fn si_prove_bad_echo(key,size,n) {
    store8(st_in(4096),60);
    return si_reply(4096,n,key,size,n==size+1);
}

// An invalid signature length fails even with arbitrary key metadata.
// The publication path must not read the alleged signature or packet.
requires sn<=0 || sn>2048;
reads nothing;
modifies nothing;
ensures !result;
fn si_prove_no_signature(s,c,w,id,sn) {return si_send(s,c,w,id,sn);}

ensures result==((explicit!=0) || (only!=0));
fn sia_prove_allowlist(explicit,only) {return sia_restricted(explicit,only);}

// An explicit empty certificate list rejects an automatically returned
// certificate even if the agent has no ordinary public-key entry.
requires writable_bytes(4096,1816);
reads bytes(4096,1816);
modifies bytes(4096,8),bytes(5504,8),bytes(5904,8);
ensures result==(explicit!=1);
fn sia_prove_empty_certificates(s,w,key,bn,explicit) {
    store64(4096,1);store64(5504,0);store64(5904,explicit);
    return sia_cert_allowed(s,4096,w,key,bn);
}

ensures (result==4)==(id==3 || id==7);
ensures (result==2)==(id==4 || id==8);
ensures (result==0)==(id==1 || id==2 || id==5 || id==6);
ensures (result== -1)==(id<1 || id>8);
fn sia_prove_flags(id) {return sia_flags(id);}

ensures (result!=0)==(bn>=1 && bn<=32768 && n>=1 && n<=65572);
ensures !result || (result==17+bn+n && result>17 && result-4<=262144);
fn sia_prove_request_size(bn,n) {return sia_request_size(bn,n);}

// Check every reply length and the entire five-byte response header.
// No bytes beyond the checked length enter the verification workspace.
requires readable_bytes(4096,5);
reads bytes(4096,5);
modifies nothing;
ensures result>=0 && result<=2048;
ensures (result!=0)==(n>=6 && n<=2053 && load8(4096)==14 && load8(4097)==0
    && load8(4098)==0 && 256*load8(4099)+load8(4100)==n-5);
ensures !result || result==n-5;
fn sia_prove_response(n) {return sia_response(4096,n);}

// A full RSA number has 2*b bytes of digit storage, with one b-byte
// factor per branch. Its 128-bit exponent blind occupies 32 more bytes.
ensures (result!=0)==(k>=256 && k<=1024);
ensures !result || (result>=k && result<k+8 && (result&7)==0);
ensures !result || (result+32<=2*result && 32*result<=32768 && 32+7*result<=7200);
fn sir_prove_width(k) {return sir_width(k);}

// Exact EMSA separator and DER header, checked in memory independently
// of the verification implementation. The digest follows byte 19.
requires h==32 || h==64;
requires writable_bytes(4096,20);
reads bytes(4096,20);
modifies bytes(4096,20);
ensures load64(4096)==(0x6009060d30013000+(h+16)*65536);
ensures load64(4104)==0x0002040365014886+(((h>>4)-1)<<56);
ensures load8(4112)==5 && load8(4113)==0 && load8(4114)==4 && load8(4115)==h;
fn sir_prove_digest_info(h) {sir_digest_info(4096,h);return 0;}

// Single-digit Horner reduction checks both the ordinary borrow and
// carry beyond the digit using the production digit operations.
requires x>=0 && x<m && m<=0xffffffff;
requires bit==0 || bit==1;
ensures result>=0 && result<m;
ensures 2*x+bit>=m || result==2*x+bit;
ensures 2*x+bit<m || result==2*x+bit-m;
fn sir_prove_shift(x,m,bit) {
    let shifted=sir_shift_digit(x,bit);
    let difference=frs256_diff(shifted&0xffffffff,m,0);
    let mask=(shifted>>32)+(difference>>32);
    assert mask==0 || mask== -1;
    return sir_restore_digit(difference&0xffffffff,m,mask,0)&0xffffffff;
}

// One full unsigned multiplication plus a low addend and incoming carry,
// including products with bit 63 set.
requires writable_bytes(4096,8);
requires load64(4096)>=0 && load64(4096)<=0xffffffff;
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires carry>=0 && carry<=0xffffffff;
reads bytes(4096,8);
modifies bytes(4096,8);
ensures load64(4096)>=0 && load64(4096)<=0xffffffff;
ensures result>=0 && result<=0xffffffff;
ensures (result<<32)+load64(4096)==x*y+old(load64(4096))+carry;
fn sir_prove_product(x,y,carry) {return sir_product_digit(4096,x,y,carry);}

requires b>=256 && b<=1024 && (b&7)==0;
requires bit>=0 && bit<4*(b+32) && (bit&3)==0;
requires readable_bytes(4096,b+32);
reads bytes(4096,b+32);
modifies nothing;
ensures result>=0 && result<16 && (bit&31)<=28;
ensures 8*(bit>>5)+8<=b+32;
fn sir_prove_window(b,bit) {return sir_window(4096,bit);}

requires digit>=0 && digit<16 && index>=0 && index<16;
ensures (result== -1)==(digit==index);
ensures (result==0)==(digit!=index);
fn sir_prove_mask(digit,index) {return sir_mask(digit,index);}
