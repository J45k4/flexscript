// Source checks over the actual entry gates, reply decisions, packet
// cursor, response limits and display filter. No trusted external calls.
import "../mfa.flex";

// Before host trust none of the client calls can inspect a username,
// credential, path, descriptor, reply, deadline or terminal. Permissions
// are limited to the session header, with arbitrary argument words.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8),bytes(4120,16);
ensures !result && load64(4128)==1 && !load64(4120);
fn sm_prove_no_credentials(user,path,pass,n,input,output) {
    store64(4104,0);store64(4120,0);store64(4128,1);
    let a=ssh_auth_interactive(4096,user)|ssh_auth_interactive_fd(4096,user,input,output);
    let b=ssh_auth_password(4096,user,pass,n)|ssh_auth_password_tty(4096,user);
    let c=ssh_auth_password_mfa(4096,user,pass,n)|ssh_auth_password_mfa_tty(4096,user);
    let d=ssh_auth_password_mfa_fd(4096,user,pass,n,input,output);
    let e=ssh_auth_key_mfa(4096,user,path,pass,n);
    let f=ssh_auth_key_mfa_fd(4096,user,path,pass,n,input,output);
    return a|b|c|d|e|f|su_interactive_tty(4096,user);
}

// The connection-sharing identity is a borrowed pointer to the session
// copy, visible only for a live authenticated client with a nonempty name.
requires s>0 && s<=0x7fffffffffffffff-597248;
requires readable_bytes(s,40) && readable_bytes(s+596992,1);
reads bytes(s,40),bytes(s+596992,1);
modifies nothing;
ensures (result!=0)==(!load64(s+24) && load64(s+32)==3 && !load64(s+8) && load8(s+596992)!=0);
ensures !result || result==s+596992;
fn sm_prove_user(s) {return ssh_authenticated_user(s);}

requires writable_bytes(601088,256) && readable_bytes(8192,16);
reads bytes(601088,256),bytes(8192,16);
modifies bytes(601088,17);
ensures result && load8(601104)==0;
ensures forall i in 0..16: load8(601088+i)==old(load8(8192+i));
fn sm_prove_user_copy() {return su_record_user(4096,8192,16);}

requires n<1 || n>255;
reads nothing;
modifies nothing;
ensures !result;
fn sm_prove_user_limit(s,user,n) {return su_record_user(s,user,n);}

// The name-list parser reports a positive match, zero for absence and
// a negative value on malformed input. Neither malformed framing nor an
// arbitrary nonzero partial flag may trigger a continuation.
ensures result>=0 && result<=2;
ensures (result==1)==(type==52 && n==1);
ensures (result==2)==(type==51 && partial==1 && offer>0 && left==0);
fn sm_prove_reply(type,n,partial,offer,left) {
    return su_login_decision(type,n,partial,offer,left);
}

// Run an arbitrary decision through the production deadline gate, phase
// transition and channel lookup. Partial success cannot grant access,
// even if a channel pointer was already present in the model header.
requires writable_bytes(4096,120);
reads bytes(4096,120);
modifies bytes(4104,8),bytes(4120,16),bytes(4208,8);
ensures result==(type==52 && n==1 && now>=0 && now<deadline);
ensures load64(4128)==2+result;
fn sm_prove_access(type,n,partial,offer,left,now,deadline) {
    store64(4104,0);store64(4120,0);store64(4128,2);store64(4208,8192);
    let reply=su_login_decision(type,n,partial,offer,left);
    let ok=su_complete(4096,sm_final(reply,now,deadline));
    let active=ssh_authenticated(4096);let channel=sc_get(4096);
    assert ok==active && channel==ok*8192;
    return ok;
}

// Count zero is a valid round. All field descriptors and a complete
// maximum-size response fit their respective fixed size allocations.
ensures result==(round>=0 && round<16 && count>=0 && count<=8);
ensures !result || (round+1>round && round+1<=16 && 32+count*24<=224);
ensures !result || (5+count*(4096+4)>=5 && 5+count*(4096+4)<=65536);
fn sm_prove_round(round,count) {
    let ok=sm_round(round,count);
    let limit=smp_limit();
    assert !ok || 5+count*(limit+4)<=65536;
    return ok;
}

// A field is borrowed only if its actual big-endian size fits both the
// caller's limit and the remaining packet. No access to its body needed.
requires remaining>=0 && remaining<=262140 && limit>=0 && limit<=4096;
requires writable_bytes(4096,32) && writable_bytes(8192,16) && readable_bytes(12288,4);
requires ((load8(12288)<<24)|(load8(12289)<<16)|(load8(12290)<<8)|load8(12291))<=remaining;
requires ((load8(12288)<<24)|(load8(12289)<<16)|(load8(12290)<<8)|load8(12291))<=limit;
reads bytes(4096,32),bytes(8192,16),bytes(12288,4);
modifies bytes(4096,32),bytes(8192,16);
ensures result==1;
ensures load64(8192)==12292;
ensures load64(4112)==load64(8200)+4;
ensures load64(8200)<=limit && load64(8200)<=remaining;
ensures load64(8200)==((load8(12288)<<24)|(load8(12289)<<16)|(load8(12290)<<8)|load8(12291));
fn sm_prove_field(remaining,limit) {
    return sm_field(sw_begin(4096,12288,remaining+4),8192,limit);
}

requires remaining>=0 && remaining<=262140 && limit>=0 && limit<=4096;
requires writable_bytes(4096,32) && readable_bytes(12288,4);
requires ((load8(12288)<<24)|(load8(12289)<<16)|(load8(12290)<<8)|load8(12291))<=remaining;
requires ((load8(12288)<<24)|(load8(12289)<<16)|(load8(12290)<<8)|load8(12291))>limit;
reads bytes(4096,32),bytes(12288,4);
modifies bytes(4096,32);
ensures !result;
fn sm_prove_over_limit(remaining,limit) {
    return sm_field(sw_begin(4096,12288,remaining+4),8192,limit);
}

// A declared field which runs off the packet cannot publish either
// descriptor word. Only its four-byte header is readable here.
requires remaining>=0 && remaining<=262140;
requires writable_bytes(4096,32) && readable_bytes(12288,4);
requires ((load8(12288)<<24)|(load8(12289)<<16)|(load8(12290)<<8)|load8(12291))>remaining;
reads bytes(4096,32),bytes(12288,4);
modifies bytes(4096,32);
ensures !result && load64(4112)== -1 && load64(4120)==0;
fn sm_prove_long_field(remaining,limit) {
    return sm_field(sw_begin(4096,12288,remaining+4),8192,limit);
}

// A truncated header requires no readable payload or output descriptor.
requires n>=0 && n<4 && writable_bytes(4096,32);
reads bytes(4096,32);
modifies bytes(4096,32);
ensures !result && load64(4112)== -1 && load64(4120)==0;
fn sm_prove_short_field(n,limit) {
    return sm_field(sw_begin(4096,12288,n),8192,limit);
}

// All uint32 counts and extents remaining after the three header strings.
// In particular, a truncated or suffixed zero count cannot acknowledge a push.
requires n>=0 && n<=262144;
requires writable_bytes(4096,32) && readable_bytes(8192,4);
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures result>= -1 && result<=8;
ensures result!=0 || n==4;
fn sm_prove_count(n,round) {
    let value=cr_load32be(8192);
    let count=sm_prompt_count(sw_begin(4096,8192,n),round);
    assert (count>=0)==(round>=0 && round<16 && n>=4 && value<=8 && (value!=0 || n==4));
    assert count<0 || count==value;
    return count;
}

// Complete zero-prompt push with empty name, instruction and language.
// Check the exact accepted frame and arbitrary round numbers.
requires writable_bytes(4096,32) && writable_bytes(8192,224) && writable_bytes(12288,17);
reads bytes(4096,32),bytes(8192,224),bytes(12288,17);
modifies bytes(4096,32),bytes(8192,32),bytes(12288,16);
ensures result== -1 || result==0;
ensures (result==0)==(round>=0 && round<16);
fn sm_prove_push(round) {
    cr_clear16(12288);
    return sm_header(sw_begin(4096,12288,16),round,8192);
}

// Final empty prompt field with arbitrary wire echo byte, truncations
// and an extra trailing byte. Only the exact frame is acceptable.
requires n>=0 && n<=6 && echo>=0 && echo<=255;
requires writable_bytes(4096,32) && writable_bytes(8192,24) && writable_bytes(12288,6);
reads bytes(4096,32),bytes(8192,24),bytes(12288,6);
modifies bytes(4096,32),bytes(8192,24),bytes(12288,5);
ensures result==(n==5 && echo<=1);
ensures !result || (load64(8192)==12292 && load64(8200)==0 && load64(8208)==echo);
fn sm_prove_prompt(n,echo) {
    cr_store32be(12288,0);store8(12292,echo);
    return sm_prompt(sw_begin(4096,12288,n),8192) && sw_left(4096)==0;
}

// Every output byte of the remote text filter is printable ASCII.
ensures result>=32 && result<=126;
ensures byte<32 || byte>126 || result==byte;
ensures (byte>=32 && byte<=126) || result==63;
fn sm_prove_display(byte) {return smp_printable(byte);}
