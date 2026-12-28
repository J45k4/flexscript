// Contracts on the actual launch, IPC and signing helpers. No syscall,
// signature correctness or peer behavior is supplied as a trusted premise.
import "../sandbox-broker.flex";
import "../sandbox-worker.flex";

// The launch gate keeps all three locally selected strings within their
// destination frames. Only protected mode retains fd 3 for the broker.
ensures result==(host>0 && host<256 && port>0 && port<65536 && user>0 && user<256
    && protected>=0 && protected<=1 && shell>=0 && shell<=1
    && text>0 && text<=32768 && (!shell || text<256));
ensures !result || (host+1<=256 && host+5<=260 && user+97<=352 && user+143<=398);
ensures !result || ((!shell && text+1<=32769) || (shell==1 && text+5<=260));
ensures !result || 3+protected==3 || 3+protected==4;
fn sb_prove_arguments(host,port,user,protected,shell,text) {
    return sb_arguments(host,port,user,protected,shell,text);
}

// Exact record grammar over every signed word, including tags and sizes
// that would overflow a naive length-plus-header calculation.
reads nothing;
modifies nothing;
ensures result==(((tag==1 || tag==5 || tag==7 || tag==10 || tag==12) && n==1)
    || ((tag==2 || tag==9) && n>=6 && n<=260)
    || (tag==3 && n==129) || (tag==4 && n==33)
    || (tag==6 && n>=98 && n<=352) || (tag==13 && n==5) || (tag==16 && n==2)
    || ((tag==8 || tag==11 || tag==14 || tag==15) && n>=2 && n<=32769));
ensures !result || (n>=1 && n-1<=32768);
fn sb_prove_frame(tag,n) {return sb_valid(tag,n);}

// A MSG_TRUNC result above the receive capacity, an error, or EOF cannot
// trigger even a tag load from the destination.
requires n<1 || n>32769;
reads nothing;
modifies nothing;
ensures result==0;
fn sb_prove_truncation(p,n) {return sb_type(p,n);}

// A malformed proof needs neither a readable trust database nor readable
// key material, and cannot publish to the session ID destination.
requires n!=129;
reads nothing;
modifies nothing;
ensures result==0;
fn sb_prove_reject_proof(known,host,port,n,sid) {
    return sb_validate(known,host,port,4096,n,sid);
}

requires readable_bytes(4096,1) && load8(4096)!=3;
reads bytes(4096,1);
modifies nothing;
ensures result==0;
fn sb_prove_reject_tag(known,host,port,sid) {
    return sb_validate(known,host,port,4096,129,sid);
}

// The only release of the signed exchange hash to the broker's signing
// stage requires *both* independent checks. Preserve all bytes on failure.
requires writable_bytes(4096,32) && readable_bytes(8192,32);
reads bytes(4096,32),bytes(8192,32);
modifies bytes(4096,32);
ensures result==(matched==1 && verified==1);
ensures !result || (forall i in 0..32: load8(4096+i)==old(load8(8192+i)));
ensures result || (forall j in 0..32: load8(4096+j)==old(load8(4096+j)));
fn sb_prove_bind(matched,verified) {return sb_bind(4096,8192,matched,verified);}

// No service or credential access is possible at the worker's userauth
// entry in a live, signed but not yet trusted session.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8),bytes(4120,16);
ensures !result && load64(4128)==1 && !load64(4104) && !load64(4120);
fn sb_prove_login_gate(user,pub,sig) {
    store64(4104,0);store64(4120,0);store64(4128,1);
    return sb_userauth(4096,user,pub,sig);
}

// Sign only an RFC 4252 public-key request. Check the overall length for
// all words, the header for every valid username length, and the complete
// fixed suffix. The session and public key have arbitrary source bytes.
ensures (result!=0)==(n>=1 && n<=255);
ensures !result || (result==143+n && result<=398 && result>=144);
fn sb_prove_request_size(n) {return sb_request_size(n);}

requires n>=1 && n<=255;
requires writable_bytes(4096,41) && readable_bytes(8192,32);
reads bytes(4096,41),bytes(8192,32);
modifies bytes(4096,41);
ensures result==4137 && result+n+102<=4096+398;
ensures forall i in 0..32: load8(4100+i)==old(load8(8192+i));
fn sb_prove_header(n) {
    let end=sb_header(4096,8192,n);
    let sid=cr_load32be(4096);let user=cr_load32be(4133);
    assert sid==32 && load8(4132)==50 && user==n;
    return end;
}

reads nothing;
modifies nothing;
fn sb_prove_names() {
    let service=sb_service();let method=sb_method();let algorithm=sb_algorithm();
    assert load64(service)==0x6e6e6f632d687373 && load64(service+6)==0x6e6f697463656e6e;
    assert load64(method)==0x656b63696c627570 && load8(method+8)==121;
    assert load64(algorithm)==0x353264652d687373 && load64(algorithm+3)==0x393135353264652d;
    return 0;
}

requires writable_bytes(4140,102) && readable_bytes(16384,32);
requires readable_bytes(20480,14) && readable_bytes(24576,9) && readable_bytes(28672,11);
reads bytes(4140,102),bytes(16384,32),bytes(20480,14),bytes(24576,9),bytes(28672,11);
modifies bytes(4140,102);
ensures result==4242;
ensures forall i in 0..14: load8(4144+i)==old(load8(20480+i));
ensures forall i in 0..9: load8(4162+i)==old(load8(24576+i));
ensures forall i in 0..11: load8(4176+i)==old(load8(28672+i)) && load8(4195+i)==old(load8(28672+i));
ensures forall i in 0..32: load8(4210+i)==old(load8(16384+i));
fn sb_prove_public() {
    let m=4096;let end=sb_public(m+44,16384,20480,24576,28672);
    let service=cr_load32be(m+44);let method=cr_load32be(m+62);
    let algorithm=cr_load32be(m+76);let blob=cr_load32be(m+91);
    let nested=cr_load32be(m+95);let key=cr_load32be(m+110);
    assert service==14 && method==9 && load8(m+75)==1;
    assert algorithm==11 && blob==51 && nested==11 && key==32;
    return end;
}

// Only stdout and stderr become tty descriptors. A full slot or a bad
// tag can neither overwrite a queued suffix nor alter its destination.
requires writable_bytes(q,24);
reads bytes(q,24);
modifies bytes(q,24);
ensures result==(old(load64(q+8))==0 && n>=2 && n<=32769 && (tag==14 || tag==15));
ensures !result || (load64(q)==0 && load64(q+8)==n-1 && 24+load64(q+8)<=32792);
ensures !result || ((tag==14 && load64(q+16)==0) || (tag==15 && load64(q+16)==1));
ensures result || (load64(q)==old(load64(q)) && load64(q+8)==old(load64(q+8))
    && load64(q+16)==old(load64(q+16)));
fn sb_prove_output_slot(q,tag,n) {return sb_stage(q,tag,n);}

ensures result==((tag==13 && shell==1) || (sent==0 && (tag==11 || tag==12)));
ensures !sent || !result || tag==13;
fn sb_prove_input(tag,shell,sent) {return sb_input_ok(tag,shell,sent);}

ensures result==((size&65535)!=0 && (size&0xffff0000)!=0 && !(size>>32));
fn sb_prove_geometry(size) {return sb_geometry(size);}

// Interpret the kernel's 16-bit mode and 32-bit owner fields. An accepted
// key can never be public, shared, executable, multiply linked or oversized.
requires mode>=0 && mode<=65535 && owner>=0 && owner<=0xffffffff;
ensures result==(uid>=0 && owner==uid && links==1 && n>0 && n<=65536 && (mode&0xff7f)==0x8100);
ensures !result || (n+9>n && n+9<=65545);
fn sb_prove_key_file(mode,uid,owner,links,n) {return sb_file_ok(2,mode,uid,owner,links,n);}

requires role!=2 && mode>=0 && mode<=65535 && owner>=0 && owner<=0xffffffff;
ensures result==(uid>=0 && (owner==uid || owner==0) && links==1 && (mode&0xfe12)==0x8000
    && ((role==1 && n>0 && n<=1048576) || (role==3 && n>=64 && (mode&0x49)!=0)));
ensures !result || role!=1 || (n+9>n && n+9<=1048585);
fn sb_prove_public_file(role,mode,uid,owner,links,n) {return sb_file_ok(role,mode,uid,owner,links,n);}

requires readable_bytes(4096,128) && readable_bytes(8192,128);
reads bytes(4096,128),bytes(8192,128);
modifies nothing;
ensures result==((forall i in 32..48: load8(4096+i)==load8(8192+i))
    && (forall j in 96..128: load8(4096+j)==load8(8192+j)));
fn sb_prove_stable() {return sb_stable(4096,8192);}

ensures result==(((fd==3 || fd==4) && flags>=0 && (flags&3)==2 && (flags&2048)!=0)
    || (fd!=3 && fd!=4 && flags== -1));
fn sb_prove_flags(fd,flags) {return sb_flags_ok(fd,flags);}

requires limit>=0;
ensures result>=0 && result<=limit && (previous<0 || result<=previous);
ensures result==previous || result==limit;
fn sb_prove_cap(previous,limit) {return sb_cap(previous,limit);}
