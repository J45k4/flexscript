// Contracts on the actual launch, IPC and signing helpers. No syscall,
// signature correctness or peer behavior is supplied as a trusted premise.
import "../sandbox-broker.flex";
import "../sandbox-worker.flex";

// Host and user names fit every staging slot. A local file operand
// exists exactly for get/put and never enters a terminal command frame.
ensures result==(host>0 && host<256 && port>0 && port<65536 && user>0 && user<256
    && protected>=0 && protected<=1 && text>0 && ((action==8 && text<=32768 && !local)
    || (action==9 && text<=255 && !local)
    || ((action==18 || action==19) && text<4096 && local>0 && local<4096)));
ensures !result || (host+1<=256 && user+97<=352 && user+143<=398);
ensures !result || ((action==8 && text+1<=32769) || (action==9 && text+5<=260)
    || (action==18 && text+1<=4096) || (action==19 && text+9<=4104));
ensures !result || 3+protected==3 || 3+protected==4;
fn sb_prove_arguments(host,port,user,protected,action,text,local) {
    return sb_arguments(host,port,user,protected,action,text,local);
}

// Exact record grammar over every signed word, including tags and sizes
// that would overflow a naive length-plus-header calculation. Split at
// the first file operation, retaining invalid tags on both sides.
requires tag<=17;
reads nothing;
modifies nothing;
ensures result==(((tag==1 || tag==5 || tag==7 || tag==10 || tag==12) && n==1)
    || (tag==2 && n>=29 && n<=921) || (tag==9 && n>=6 && n<=260)
    || (tag==3 && n>=39 && n<=2086)
    || (tag==6 && n>=98 && n<=352) || (tag==13 && n==5) || (tag==16 && n==2)
    || ((tag==4 || tag==8 || tag==11 || tag==14 || tag==15 || tag==17) && n>=2 && n<=32769));
ensures !result || (n>=1 && n-1<=32768);
fn sb_prove_frame(tag,n) {return sb_valid(tag,n);}

requires tag>17;
reads nothing;
modifies nothing;
ensures result==((tag==18 && n>=2 && n<=4096) || (tag==19 && n>=10 && n<=4104)
    || (tag==20 && n==9) || (tag==21 && n>=2 && n<=32257) || (tag==22 && n==1));
ensures !result || (n>=1 && n-1<=32256);
fn sb_prove_file_frame(tag,n) {return sb_valid(tag,n);}

// A MSG_TRUNC result above the receive capacity, an error, or EOF cannot
// trigger even a tag load from the destination.
requires n<1 || n>32769;
reads nothing;
modifies nothing;
ensures result==0;
fn sb_prove_truncation(p,n) {return sb_type(p,n);}

// Both variable lists and their terminators end before the bare hostname.
// The NUL scratch byte cannot overlap the first state word.
ensures (result!=0)==(host>=1 && host<=255 && kex>=0 && kex<=127 && keys>=0 && keys<=511);
ensures !result || (result==28+kex+keys+host && result>=29 && result<=921);
ensures !result || (28+kex+keys>=28 && 28+kex+keys<=666 && result+1<=32776);
fn sb_prove_destination(host,kex,keys) {return sb_target_size(host,kex,keys);}

requires at>=28 && at<=666 && host>=1 && host<=255;
ensures result==1;
fn sb_prove_host_extent(at,host) {return sb_hostname_fits(at+host,at);}

ensures !result || (n>=29 && n<=921 && kex>=0 && kex<=127 && keys>=0 && keys<=511);
ensures !result || (result==28+kex+keys && result<n && n-result<=255);
ensures !result || (26+kex<result && 27+kex+keys==result-1);
fn sb_prove_target_offset(n,kex,keys) {return sb_target_offset(n,kex,keys);}

ensures result==(port>0 && port<65536 && timeout>0 && timeout<=2147483647
    && interval>=0 && interval<=2147483647 && count>=1 && count<=1000 && compress>=0 && compress<=1);
fn sb_prove_transport(port,timeout,interval,count,compress) {
    return sb_transport_ok(port,timeout,interval,count,compress);
}

ensures (result!=0)==((id==1 && bn==51 && sn==83)
    || (id>=2 && id<=8 && bn>=1 && bn<=32768 && sn>=1 && sn<=2048));
ensures !result || (result==38+sn && result>=39 && result<=2086 && bn+1>=2 && bn+1<=32769);
fn sb_prove_proof_size(id,bn,sn) {return sb_proof_size(id,bn,sn);}

requires writable_bytes(4096,38) && readable_bytes(8192,32);
requires id>=1 && id<=8 && bn>=1 && bn<=32768 && sn>=1 && sn<=2048;
requires id!=1 || (bn==51 && sn==83);
reads bytes(4096,38),bytes(8192,32);
modifies bytes(4096,38);
ensures result==4134 && load8(4097)==id;
ensures forall i in 0..32: load8(4102+i)==old(load8(8192+i));
fn sb_prove_offer(id,bn,sn) {
    store8(4096,sb_proof());
    let sig=sb_offer(4096,id,bn,8192);
    let len=cr_load32le(4098);
    let ok=sb_header_ok(4096,sb_proof_size(id,bn,sn));
    assert len==bn && ok;
    return sig;
}

// A malformed proof needs neither a readable trust database nor readable
// key material, and cannot publish to the session ID destination.
requires n<39 || n>2086;
reads nothing;
modifies nothing;
ensures result==0;
fn sb_prove_reject_proof(known,host,port,n,sid) {
    return sb_validate(known,host,port,0,4096,n,8192,52,sid);
}

requires readable_bytes(4096,1) && load8(4096)!=3;
reads bytes(4096,1);
modifies nothing;
ensures result==0;
fn sb_prove_reject_tag(known,host,port,sid) {
    return sb_validate(known,host,port,0,4096,121,8192,52,sid);
}

// The second datagram's extent must exactly match the announced key or
// certificate length. No second-buffer access on mismatch.
requires bn<1 || bn>32768 || n!=bn+1;
reads nothing;
modifies nothing;
ensures result==0;
fn sb_prove_reject_blob(p,n,bn) {return sb_blob_frame(p,n,bn,sb_host());}

requires bn<1 || bn>32768 || n!=bn+1;
reads nothing;
modifies nothing;
ensures result==0;
fn sb_prove_reject_pin(p,n,blob,bn) {return sb_accepted_pin(p,n,blob,bn);}

// Exact ordinary Ed25519 pin. The tag and all 51 wire bytes must agree
// with the worker's retained K_S, including both length fields.
requires readable_bytes(4096,52) && readable_bytes(8192,51);
reads bytes(4096,52),bytes(8192,51);
modifies nothing;
ensures result==(load8(4096)==4 && (forall i in 0..51: load8(4097+i)==load8(8192+i)));
fn sb_prove_ed_pin() {return sb_accepted_pin(4096,52,8192,51);}

// The only release of the signed exchange hash to the broker's signing
// stage requires *both* independent checks. Preserve all bytes on failure.
requires writable_bytes(4096,32) && readable_bytes(8192,32) && writable_bytes(12288,8);
reads bytes(4096,32),bytes(8192,32),bytes(12288,8);
modifies bytes(4096,32),bytes(12288,8);
ensures result==(old(load64(12288))==23 && matched==1 && verified==1);
ensures load64(12288)==4*result;
ensures !result || (forall i in 0..32: load8(4096+i)==old(load8(8192+i)));
ensures result || (forall j in 0..32: load8(4096+j)==old(load8(4096+j)));
fn sb_prove_bind(matched,verified) {return sb_bind(12288,4096,8192,matched,verified);}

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

// Pending input cannot acknowledge a remote exit. A resize is permitted
// after EOF only for a PTY, and cannot reopen the input stream.
requires (eof==0 || eof==1) && status>=0 && status<=255;
ensures result>= -1 && result<=2;
ensures (result==2)==(tag==16 && value==status);
ensures (result==0)==(!eof && (tag==11 || (tag==13 && shell==1
    && (value&65535)!=0 && (value&0xffff0000)!=0 && !(value>>32))));
ensures (result==1)==((!eof && tag==12) || (eof && tag==13 && shell==1
    && (value&65535)!=0 && (value&0xffff0000)!=0 && !(value>>32)));
fn sb_prove_tail(tag,value,status,shell,eof) {return sb_tail(tag,value,status,shell,eof);}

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

// Every successful step has exactly one sender. A wrong tag, a terminal
// phase, the pre-trust barrier, and a previous failure have no successor.
reads nothing;
modifies nothing;
ensures (result!=0)==((worker==1 && (tag==1 || tag==3 || tag==17
    || tag==5 || tag==7 || tag==10 || tag==20))
    || (worker==0 && (tag==2 || tag==4 || tag==6 || tag==8)));
ensures (result==23)==(worker==1 && tag==17);
ensures (result==6)==(worker==1 && tag==5);
ensures (result==7)==(worker==0 && tag==6);
ensures (result==8)==(worker==1 && tag==7);
ensures (result==2)==(worker==1 && tag==1);
ensures (result==3)==(worker==0 && tag==2);
ensures (result==17)==(worker==1 && tag==3);
ensures (result==5)==(worker==0 && tag==4);
ensures (result==10)==(worker==0 && tag==8);
ensures (result==11)==(worker==1 && tag==10);
ensures (result==21)==(worker==1 && tag==20);
ensures result!=1 && result!=4;
fn sb_prove_phase(worker,tag) {return sb_phase(tag,worker,tag);}

// The only exception to phase==tag is selection after login.
requires phase!=tag;
reads nothing;
modifies nothing;
ensures (result==10)==(phase==8 && worker==0 && tag==9);
ensures (result==20)==(phase==8 && worker==0 && (tag==18 || tag==19));
ensures result==0 || result==10 || result==20;
fn sb_prove_mismatch(phase,worker,tag) {return sb_phase(phase,worker,tag);}

ensures (result==4)==(phase==23 && matched==1 && verified==1);
ensures result==4 || result==0;
fn sb_prove_gate(phase,matched,verified) {return sb_judge(phase,matched,verified);}

// Even a valid second credential request cannot reopen the signing step.
// On an invalid first event, no later event can recover that state.
requires writable_bytes(q,8);
reads bytes(q,8);
modifies bytes(q,8);
ensures !result && load64(q)==0;
fn sb_prove_once(q,sender,tag) {
    store64(q,6);
    let ok=sb_observe(q,sender,tag);
    assert ok==(sender==0 && tag==6);
    return sb_observe(q,0,6);
}

// Model delivery of an accepted record to both peers. Transport errors
// abort in the caller. Model only a live client header, not a TCP socket.
fn sb_pair_event(b,w,worker,tag) {
    return sb_observe(b,worker,tag) && sb_observe(w,worker,tag);
}
requires writable_bytes(4096,8) && writable_bytes(8192,8) && writable_bytes(12288,40);
reads bytes(4096,8),bytes(8192,8),bytes(12288,40);
modifies bytes(4096,8),bytes(8192,8),bytes(12296,8),bytes(12312,16);
ensures result==(epoch==1 && known==1 && signed==1 && pin==1 && login==1);
ensures result==(load64(4096)==8 && load64(8192)==8 && load64(12320)==3);
ensures result || (load64(4096)!=8 && load64(8192)!=8 && load64(12320)!=3);
ensures load64(12320)==1 || (known==1 && signed==1 && epoch==1 && pin==1);
fn sb_prove_login_trace(epoch,known,signed,pin,login) {
    let b=4096;let w=8192;let s=12288;
    store64(b,1);store64(w,1);
    store64(s+8,0);store64(s+24,0);store64(s+32,1);
    if !sb_pair_event(b,w,1,sb_hello()) || !sb_pair_event(b,w,0,sb_target())
        || !sb_pair_event(b,w,1,sb_proof()) || !sb_pair_event(b,w,1,sb_host()) {return 0;}
    assert load64(b)==23 && load64(w)==23;
    if !sb_review(b,known,signed) || !sb_review(w,st_untrusted(s),epoch)
        || !sb_pair_event(b,w,0,sb_pin()) || !st_mark_trusted(s,pin) {return 0;}
    assert load64(s+32)==2;
    if !sb_pair_event(b,w,1,sb_sign()) || !sb_pair_event(b,w,0,sb_auth()) {return 0;}
    assert load64(b)==7 && load64(w)==7;
    return su_complete(s,login) && ssh_authenticated(s) && sb_pair_event(b,w,1,sb_login());
}

ensures (result==11)==((action==8 || action==9) && reply==10);
ensures (result==21)==((action==18 || action==19) && reply==20);
ensures result==0 || result==11 || result==21;
fn sb_prove_action_trace(action,reply) {
    let selected=sb_phase(8,0,action);
    return sb_phase(selected,1,reply);
}

// An upload cannot be resized by the receiver. Downloads are bounded
// before any file data is accepted. Check every signed size including
// malicious high-bit lengths, and the zero-byte file in both directions.
ensures result==(size>=0 && size<=1073741824 && ((action==18 && offered==0)
    || (action==19 && offered==size)));
fn sb_prove_extent(action,offered,size) {return sb_size_match(action,offered,size);}

// One step of the actual streaming receiver, including terminal states.
// No short block, extra data or premature commit can advance the stream.
ensures (result== -2)==(left==0 && tag==22 && n==1);
ensures (result==0)==(left>=1 && left<=32256 && tag==21 && n==left+1);
ensures (result>0)==(left>32256 && left<=1073741824 && tag==21 && n==32257);
ensures result>= -2;
ensures result<0 || (n>=2 && n<=32257 && result<left);
ensures result<=0 || result==left-32256;
ensures left>=0 || result== -1;
fn sb_prove_stream(left,tag,n) {return sb_remaining(left,tag,n);}

requires left>=1 && left<=1073741824 && handle>=0 && handle<=256;
ensures result==left;
fn sb_prove_sender_receiver(left,handle) {
    let n=sb_block(left);
    let next=sb_remaining(left,sb_data(),n+1);
    assert n>=1 && n<=32256 && next>=0 && next<left;
    let valid=sb_valid(sb_data(),n+1);
    assert n+25+handle<=32768 && n+13<=32768 && valid;
    return next+n;
}

ensures result==(size>=0 && size<=1073741824 && n==size && (mode&0xf000)==0x8000
    && !(mode&0xe7f) && (named==0 || named==1) && links==named);
fn sb_prove_stage(mode,links,n,size,named) {return sb_staged(mode,links,n,size,named);}

// Neither a worker status alone nor a final data packet permits publication.
// Compose the actual receiver transition and both staging strategies.
ensures result==(left==0 && tag==22 && frame==1 && status==0 && reaped==1
    && size>=0 && size<=1073741824 && n==size && (mode&0xf000)==0x8000
    && !(mode&0xe7f) && (named==0 || named==1) && links==named);
fn sb_prove_publish(left,tag,frame,status,reaped,mode,links,n,size,named) {
    let terminal=sb_remaining(left,tag,frame);
    return sb_publishable(terminal,status,reaped,mode,links,n,size,named);
}
