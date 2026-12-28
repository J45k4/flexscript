// Execute the actual checked syscall encoders with the same bounded writer
// as the memory proofs. These roots check the routes up to the kernel call.
import "native-safety-access.flex";
import "../native-safety-io.flex";

fn sf_edge(p,op,target) {
    return load8(p)==15 && load8(p+1)==op && sf_target(p+2)==target;
}
fn sf_fd_target(p,fd) {
    if sf_3(p)!=0xff8148 || load8(p+7)!=15 || load8(p+8)!=132 {return 0;}
    let allowed=(sf_4(p+3)<<32)>>32; // CMP rdi, sign-extended imm32
    if fd==allowed {return sf_target(p+9);}
    return p+13;
}

// Each match reaches the common continuation after the final JMP. Every
// miss advances by one entry, ending at that JMP on the last comparison.
requires left>=1 && left<=128;
requires grant>=0 && grant<=2147483647;
requires writable_bytes(8192,13);
modifies output_size,bytes(8192,13);
ensures output_size==8205;
ensures (result==8205)==(fd!=grant);
ensures fd!=grant || result==8192+13*left+5;
fn sf_fd(grant,left,fd) {
    let p=8192;output_size=p;
    nm_fd_case(grant,left);
    let encoded=sf_target(p+9);
    assert encoded==p+13*left+5;
    let next=sf_fd_target(p,fd);
    assert next>=p+13 && next<=p+13*128+5;
    return next;
}

// Two adjacent comparison sites have exactly the same success address.
// The final site skips one JMP and every miss consumes one comparison.
requires left>=1 && left<=128;
ensures start+13*left+5==(start+13)+13*(left-1)+5;
ensures left!=1 || start+13*left+5==start+18;
lemma fn sf_fd_chain(start,left) {}

// R8 and R9 carry the optional peer address and length. TEST r10,imm32
// sign-extends the forbidden-bit mask. No high bit may pass either rule.
requires sending==0 || sending==1;
requires deny>=4096 && deny<8192 && writable_bytes(8192,31);
modifies output_size,bytes(8192,31);
ensures output_size==8223;
ensures result==(!addr && !len && ((sending && !(flags&(~0x4040))) || (!sending && !(flags&(~0x162)))));
fn sf_peer(sending,deny,addr,len,flags) {
    let p=8192;output_size=p;
    nm_peer_code(sending,deny);
    let field=sf_3(p)==0xc0854d && sf_edge(p+3,133,deny);assert field;
    field=sf_3(p+9)==0xc9854d && sf_edge(p+12,133,deny);assert field;
    field=sf_3(p+18)==0xc2f749 && sf_edge(p+25,133,deny);assert field;
    let mask=(sf_4(p+21)<<32)>>32;
    return !addr && !len && !(flags&mask);
}

// Return 1 for a null-buffer syscall, 2 for a translated span. Empty
// requests never interpret the caller's word as an address.
requires span>=4096 && span<8192 && writable_bytes(8192,22);
modifies output_size,bytes(8192,22);
ensures output_size==8214;
ensures (result==1)==(width==0) && (result==2)==(width!=0);
fn sf_io_route(span,width) {
    let p=8192;output_size=p;
    nm_buffer_call(span);
    let field=sf_3(p)==0xd28548 && sf_edge(p+3,133,p+14);assert field;
    field=sf_4(p+9)==0x050ff631 && load8(p+13)==195;assert field;
    field=load8(p+14)==232 && sf_target(p+15)==span && sf_3(p+19)==0xc3050f;assert field;
    if width {return 2;}
    return 1;
}

// Compose both nonempty paths (file and connected socket) with the exact
// directory predicate. The successful kernel buffer is within the mapping.
requires next>=1 && next<=4194304 && (((pointer>>40)&0xffffff)!=0 || !base);
requires n>=1 && n<=0xffffffff && base>=0 && base<=0x7fffffffffffffff-n;
requires writable_bytes(8192,75);
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,75);
ensures !width || (result!=0)==(((pointer>>40)&0xffffff)<next && base>0
    && width>0 && width<=n-(pointer&0xffffffffff));
ensures width || result==0;
ensures !result || (result>=base && result+width>=result && result+width<=base+n);
fn sf_io_address(pointer,width,next,base,n) {
    let route=sf_io_route(5120,width);
    if route==1 {return 0;}
    let ok=sf_span(16384,pointer,width,next,base,n);
    if !ok {return 0;}
    assert base>0 && (n&0xffffffff)==n;
    return sf_translation(base,n,pointer,width);
}

// One pollfd passes through the production control path, including a
// single granted descriptor. Revents (the upper 16 bits) is output only.
requires grant>=0 && grant<=2147483647;
requires deny>=4096 && deny<8192 && span>=4096 && span<8192;
requires writable_bytes(8192,85);
modifies output_size,bytes(8192,85);
ensures output_size==8277;
ensures result==(count==1 && timeout>=0 && timeout<=2147483647
    && (record&0xffffffff)==grant && !((record>>32)&0xfffa));
fn sf_poll(deny,span,grant,record,count,timeout) {
    let p=8192;output_size=p;
    nm_poll_begin(deny,span);
    nm_fd_case(grant,1);nm_jump(deny);
    nm_poll_end(deny);
    let field=sf_4(p)==0x01fe8348 && sf_edge(p+4,133,deny);assert field;
    field=sf_3(p+10)==0xfa8148 && sf_edge(p+17,135,deny);assert field;
    field=sf_3(p+23)==0xd28949 && sf_3(p+26)==0xfe8948;assert field;
    field=load8(p+29)==186 && sf_4(p+30)==8 && load8(p+34)==232 && sf_target(p+35)==span;assert field;
    field=load8(p+39)==139 && load8(p+40)==62 && load8(p+54)==233 && sf_target(p+55)==deny;assert field;
    field=sf_4(p+59)==0x0446f766 && sf_edge(p+65,133,deny);assert field;
    field=sf_3(p+71)==0xf78948 && load8(p+74)==190 && sf_4(p+75)==1;assert field;
    field=sf_3(p+79)==0xd2894c && sf_3(p+82)==0xc3050f;assert field;
    if count!=load8(p+3) || timeout<0 || timeout>sf_4(p+13) {return 0;}
    let target=sf_fd_target(p+41,record&0xffffffff);
    assert target==p+54 || target==p+59;
    if target==p+54 {return 0;}
    let mask=load8(p+63)|(load8(p+64)<<8);
    return !((record>>32)&mask);
}

requires deny>=4096 && deny<8192 && span>=4096 && span<8192;
requires writable_bytes(8192,23);
modifies output_size,bytes(8192,23);
ensures output_size==8215;
ensures (result==16)==(clock==0 || clock==1);
ensures !result || result==16;
fn sf_clock(deny,span,clock) {
    let p=8192;output_size=p;
    nm_clock_code(deny,span);
    let field=sf_4(p)==0x01ff8348 && sf_edge(p+4,135,deny);assert field;
    field=load8(p+10)==186 && load8(p+15)==232 && sf_target(p+16)==span;assert field;
    field=sf_3(p+20)==0xc3050f;assert field;
    if clock<0 || clock>load8(p+3) {return 0;}
    return sf_4(p+11);
}

requires deny>=4096 && deny<8192 && span>=4096 && span<8192;
requires writable_bytes(8192,48);
modifies output_size,bytes(8192,48);
ensures output_size==8240;
ensures (result==0)==(flags<0 || flags>1);
ensures (result==1)==((flags==0 || flags==1) && width==0);
ensures (result==2)==((flags==0 || flags==1) && width!=0);
fn sf_random(deny,span,flags,width) {
    let p=8192;output_size=p;
    nm_random_code(deny,span);
    let field=sf_4(p)==0x01fa8348 && sf_edge(p+4,135,deny);assert field;
    field=load8(p+10)==82 && sf_3(p+11)==0xf28948 && sf_3(p+14)==0xfe8948;assert field;
    field=sf_3(p+17)==0xd28548 && sf_edge(p+20,133,p+33);assert field;
    field=sf_3(p+26)==0xe9f631 && sf_target(p+29)==p+38;assert field;
    field=load8(p+33)==232 && sf_target(p+34)==span;assert field;
    field=sf_3(p+38)==0xf78948 && sf_3(p+41)==0xd68948;assert field;
    field=sf_4(p+44)==0xc3050f5a;assert field;
    if flags<0 || flags>load8(p+3) {return 0;}
    if !width {return 1;}
    return 2;
}
