// Contracts over the production enrollment path. No abstracted signature,
// user response, Linux syscall or I/O success is assumed.
import "../enroll.flex";

requires s>0 && s<=0x7fffffffffffffff-48 && readable_bytes(s,48);
reads bytes(s,48);
modifies nothing;
ensures result==(!load64(s+8) && !load64(s+24) && load64(s+40)>0 &&
    (load64(s+32)==1 || load64(s+32)==2 || load64(s+32)==3));
fn sen_prove_client(s) {return sen_client(s);}

// Never pass a negative or overflowing retained length to the verifier.
ensures result==((id==1 && bn==51 && sn==83) ||
    (id>=2 && id<=8 && bn>=1 && bn<=32768 && sn>=1 && sn<=2048));
ensures !result || (599040+bn<=631808 && 631808+sn<=633856);
fn sen_prove_bounds(id,bn,sn) {
    let ok=kx_host_sizes(id,bn,sn);
    let blob=st_host_blob(0);let sig=st_signature_blob(0);let size=st_size();
    assert !ok || (blob+bn<=sig && sig+sn<=size);
    return ok;
}

// Even an arbitrary path word is safe when the public API has no pending
// client decision. Neither that path nor any terminal state can be read.
requires readable_bytes(4096,40);
requires load64(4104)!=0 || load64(4120)!=0 || load64(4128)!=1;
reads bytes(4096,40);
modifies nothing;
ensures !result;
fn sen_prove_wrong_phase(path,ask,timeout) {
    return ssh_verify_host_interactive(4096,path,ask,timeout);
}

requires capacity<51;
reads nothing;
modifies nothing;
ensures result== -1;
fn sen_prove_short(s,out,capacity) {return ssh_host_fingerprint(s,out,capacity);}

// Check the common input to the SHA256 and Base64 operations. This is
// exactly K_S, including both inner lengths and the 32-byte session key.
requires readable_bytes(8384,32) && writable_bytes(4096,51);
reads bytes(8384,32),bytes(4096,51);
modifies bytes(4096,51);
ensures result==4096 && load64(4096)==0x2d6873730b000000;
ensures load64(4104)==0x0039313535326465 && load64(4107)==0x2000000039313535;
ensures forall i in 0..32: load8(4115+i)==old(load8(8384+i));
fn sen_prove_blob() {return sen_blob(8192,4096);}

// Keep precisely 43 encoded digest bytes after the seven-byte prefix.
requires readable_bytes(4096,43) && writable_bytes(8192,51);
reads bytes(4096,43),bytes(8192,51);
modifies bytes(8192,51);
ensures result==50 && load8(8242)==0;
ensures (load64(8192)&0xffffffffffffff)==0x3a363532414853;
ensures forall i in 0..43: load8(8199+i)==old(load8(4096+i));
fn sen_prove_render() {return sen_render(4096,8192);}

// Only a valid noncovering record can preserve prompt eligibility.
ensures result==(ask==1 && prior==0 && matched==0 && marker>=0 && marker<=2
    && (same==0 || same==1));
fn sen_prove_prompt(prior,marker,matched,same,ask) {
    let status=shost_decide(prior,marker,matched,0,same,0,0);
    return sen_may_ask(sen_policy(status,0),ask);
}

// Even if no record matches, a certificate cannot reach the prompt.
// Only an existing positive CA decision can transition it to trusted.
ensures result!=0 && (result==1)==(status==1);
ensures result==status || ((status==0 || status== -1) && result== -5);
fn sen_prove_cert_policy(status,ask) {
    let decision=sen_policy(status,1);
    let eligible=sen_may_ask(decision,ask);
    assert !eligible;
    return decision;
}

// Only the two little-endian four-byte words for yes LF and yes CR.
requires readable_bytes(p,4);
reads bytes(p,4);
modifies nothing;
ensures result==(n==4 && ((load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24))==0x0a736579
    || (load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24))==0x0d736579));
fn sen_prove_reply(p,n) {return sen_yes(p,n);}

// File growth includes every framing byte, the optional missing newline
// and the whole identity. Validate the dimensions before adding them.
reads nothing;
modifies nothing;
ensures (result!=0)==(n>=0 && n<=1048576 && m>=1 && m<=263 &&
    (gap==0 || gap==1) && n+gap+m+82<=1048576);
ensures !result || (result==n+gap+m+82 && result>n && result<=1048576);
ensures !result || (640+m+82<=1024 && 22528+result<sen_size());
fn sen_prove_total(n,m,gap) {return sen_total(n,m,gap);}

// The Base64 field starts after the host, key type and both separators.
// Its end leaves one byte for LF before the record metadata.
ensures (result!=0)==(m>=1 && m<=263 && a>=1 && a<=64 &&
    digits>=4 && digits<=2732 && (digits&3)==0);
ensures !result || (result==m+a+2+digits+1 && result>m && 640+result<=3712);
fn sen_prove_line(m,a,digits) {return sen_line(m,a,digits);}

// Eleven unconstrained bits plus one cover every key length 1..2048.
// The encoded quartets cover all bytes with at most two padding bytes.
ensures result>=4 && result<=2732 && (result&3)==0;
ensures 3*(result>>2)>=(n&2047)+1 && 3*(result>>2)<=(n&2047)+3;
fn sen_prove_encoded(n) {return crypto_base64_size((n&2047)+1);}

ensures (result!=0)==(n>=0 && n<=1048576 && line>=1 && line<=3072 &&
    (gap==0 || gap==1) && n+gap+line<=1048576);
ensures !result || (result==n+gap+line && result>n && result<=1048576);
ensures !result || (640+line<=3712 && 22528+result<sen_size());
fn sen_prove_growth(n,line,gap) {return sen_growth(n,line,gap);}

ensures result==22528+1048577;
fn sen_prove_layout() {
    let target=sen_target(0);let scratch=sen_scratch(0);let data=sen_data(0);
    assert target>=3728 && target+shost_target_size()<=6144;
    assert scratch>=6144+4096 && scratch+12288<=data;
    assert data+1048577==sen_size();
    return sen_size();
}

requires readable_bytes(st,32);
reads bytes(st,32);
modifies nothing;
ensures result==((load8(st+25)&240)==64 &&
    (((load64(st+24)>>32)&0xffffffff)==uid || (load64(st+24)>>32)==0) &&
    (!(load8(st+24)&18) || (!parent && (load64(st+24)>>32)==0 && (load8(st+25)&2)!=0)));
fn sen_prove_directory(st,uid,parent) {return sen_directory(st,uid,parent);}

requires readable_bytes(st,56);
reads bytes(st,56);
modifies nothing;
ensures result==(load64(st+16)==1 && (load64(st+24)&0xfe5b)==0x8000 &&
    (((load64(st+24)>>32)&0xffffffff)==uid || (load64(st+24)>>32)==0)
    && load64(st+48)>=0 && load64(st+48)<=1048576);
ensures !result || ((load8(st+24)&18)==0 && (load8(st+25)&240)==128);
fn sen_prove_regular(st,uid) {return sen_regular(st,uid);}

requires readable_bytes(st,32);
reads bytes(st,32);
modifies nothing;
ensures result==(((load64(st+24)>>32)&0xffffffff)==uid && (load8(st+24)&128)!=0);
fn sen_prove_writable(st,uid) {return sen_writable(st,uid);}

// Staging requires the exact owner, full length, regular file type,
// a single link, and mode 0600, even under a restrictive umask.
requires readable_bytes(st,56);
reads bytes(st,56);
modifies nothing;
ensures result==(load64(st+16)==1 && (load64(st+24)&0xffffffff)==33152
    && ((load64(st+24)>>32)&0xffffffff)==uid && load64(st+48)==n);
fn sen_prove_private(st,uid,n) {return sen_private(st,uid,n);}

// Include inode identity, link count, ownership and mode in addition to
// the existing reader's size, modification and change time checks.
requires readable_bytes(4096,288);
reads bytes(4096,288);
modifies nothing;
ensures result==(load64(4096)==load64(4240) && load64(4104)==load64(4248) &&
    load64(4112)==load64(4256) && load64(4120)==load64(4264) && load64(4144)==load64(4288)
    && load64(4184)==load64(4328) && load64(4192)==load64(4336)
    && load64(4200)==load64(4344) && load64(4208)==load64(4352));
fn sen_prove_current() {return sen_unchanged(4096);}
