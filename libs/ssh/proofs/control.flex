// Contracts over the production control codec and admission decisions.
// The kernel, filesystem and remote SSH peer are outside these claims.
import "../control.flex";

// Only an owner-searchable directory with no group/other permissions.
requires readable_bytes(st,32);
reads bytes(st,32);
modifies nothing;
ensures result==((load8(st+25)&240)==64 && (load8(st+24)&127)==64
    && ((load64(st+24)>>32)&0xffffffff)==uid);
fn sctl_prove_parent(st,uid) {return sctl_directory(st,uid);}

// Cleanup checks the full device/inode pair, original owner-only mode,
// owner and link count of the entry looked up without following symlinks.
requires readable_bytes(st,32);
reads bytes(st,32);
modifies nothing;
ensures result==(load64(st)==dev && load64(st+8)==ino && load64(st+16)==1
    && (load64(st+24)&0xffffffff)==mode && (mode&(~0x180))==0xc000
    && ((load64(st+24)>>32)&0xffffffff)==uid);
fn sctl_prove_cleanup(st,uid,dev,ino,mode) {return sctl_same(st,uid,dev,ino,mode);}

requires readable_bytes(st,32);
reads bytes(st,32);
modifies nothing;
ensures result==(load64(st+16)==1 && (load64(st+24)&0xffffffff)==0xc180
    && ((load64(st+24)>>32)&0xffffffff)==uid);
fn sctl_prove_private(st,uid) {return sctl_private(st,uid);}

// Both directions use exactly this SO_PEERCRED gate. Reject missing,
// truncated or oversized ucred and any other uid, including uid zero.
requires readable_bytes(p,8);
reads bytes(p,8);
modifies nothing;
ensures result==(n==12 && (load64(p)&0xffffffff)>0 && (load64(p)&0xffffffff)<2147483648
    && ((load64(p)>>32)&0xffffffff)==uid);
fn sctl_prove_credential(p,n,uid) {return sctl_credential(p,n,uid);}

// Quantify over all phases, roles, descriptors, selections and failures.
requires s>0 && s<=0x7fffffffffffffff-120 && readable_bytes(s,120);
reads bytes(s,120);
modifies nothing;
ensures result==(load64(s)>=0 && load64(s)<=2147483647 && !load64(s+8)
    && !load64(s+24) && load64(s+32)==3 && !load64(s+112));
fn sctl_prove_eligible(s) {return sctl_eligible(s);}

// Neither the host-verified pre-login client nor an authenticated server
// may reach the pathname, username or a syscall in the public entry point.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8),bytes(4120,16);
ensures result==0;
fn sctl_prove_no_master(path,user) {
    store64(4104,0);store64(4120,0);store64(4128,2);
    let a=ssh_control_master(4096,path,user);
    store64(4104,1);store64(4128,3);
    return a|ssh_control_master(4096,path,user);
}

ensures !result || (hn>=1 && hn<=255 && un>=1 && un<=255 && port>=1 && port<=65535);
ensures !result || (op==1 && cn>=1 && cn<=32768) || (op==10 && cn>=0 && cn<=32768)
    || ((op==2 || op==3 || op==9 || op==11 || op==13) && cn==0);
ensures !result || (24+hn+un+cn>=26 && 24+hn+un+cn<=33302);
ensures !result || op!=10 || 24+hn+un+cn+12+255<=33569;
fn sctl_prove_request(op,hn,port,un,cn) {return sctl_shape(op,hn,port,un,cn);}

// Every operation, including stop, requires an exact destination and a
// fully consumed request. Exec alone requires a nonempty command.
ensures result>=0 && result<=13;
ensures !result || (result==op && expected==port && port>0 && port<=65535 && host && user && !left);
ensures (result==1)==(op==1 && expected==port && port>0 && port<=65535
    && host && user && cn>=1 && cn<=32768 && !left);
ensures (result==10)==(op==10 && expected==port && port>0 && port<=65535
    && host && user && cn>=0 && cn<=32768 && !left);
ensures (result>1 && result!=10)==((op==2 || op==3 || op==9 || op==11 || op==13)
    && expected==port && port>0 && port<=65535 && host && user && !cn && !left);
fn sctl_prove_authorize(op,port,expected,host,user,cn,left) {
    return sctl_authorize(op,port,expected,host,user,cn,left);
}

// Header reads suffice for arbitrary actual record sizes including negative
// syscall results. Check magic, exact length and all direction-specific caps.
requires readable_bytes(p,8);
reads bytes(p,8);
modifies nothing;
ensures !result || (n>=8 && n<=33569 && load8(p)==70 && load8(p+1)==83
    && load8(p+2)==49 && load8(p+3)==result);
ensures !result || n==8+(load8(p+4)<<24)+(load8(p+5)<<16)+(load8(p+6)<<8)+load8(p+7);
ensures !result || (result>=1 && result<=15) || (result>=129 && result<=131)
    || (result>=137 && result<=139) || (result>=141 && result<=143);
ensures result!=1 || (n>=27 && n<=33302);
ensures (result!=2 && result!=3 && result!=9 && result!=11 && result!=13) || (n>=26 && n<=534);
ensures (result!=4 && result!=6 && result!=7) || (n>8 && n<=32776);
ensures (result!=5 && result!=15 && (result<129 || result==142)) || n==8;
ensures (result!=8 && result!=142) || n==12;
ensures result!=10 || n>=39;
ensures result!=12 || n==16;
ensures result!=14 || (n>=24 && n<=279);
fn sctl_prove_frame(p,n) {return sctl_frame(p,n);}

requires writable_bytes(p,8);
reads bytes(p,8);
modifies bytes(p,8);
ensures !result || (result>=8 && result<=33569 && result==n+8);
ensures result || load64(p)==old(load64(p));
fn sctl_prove_header(p,kind,n) {return sctl_header(p,kind,n);}

requires writable_bytes(4096,8);
requires n>=1 && n<=32768 && (stream==0 || stream==1);
reads bytes(4096,8);
modifies bytes(4096,8);
ensures result==n+8 && load8(4099)==6+stream;
fn sctl_prove_round_trip(stream,n) {
    let size=sctl_header(4096,6+stream,n);
    let parsed=sctl_frame(4096,size);
    assert parsed==6+stream;
    return size;
}

// For every packet length and arbitrary header bytes the client returns a
// nonnegative result only for the precise FS1 status record. All 32 bits
// reach the caller. A queued data slot has a valid stream and exact size.
requires writable_bytes(4096,28);
reads bytes(4096,28);
modifies bytes(4096,24);
ensures (result>=0)==(n==12 && old(load64(4112))==0x0400000008315346);
ensures result<0 || result==(load8(4120)<<24)+(load8(4121)<<16)+(load8(4122)<<8)+load8(4123);
ensures result>= -2 && result<=0xffffffff;
ensures result!= -2 || (n>8 && n<=32776 && load64(4096)==0 && load64(4104)==n-8
    && (load64(4112)==0 || load64(4112)==1));
fn sctl_prove_delivery(n) {return sctl_deliver(4096,n);}

// A stalled channel neither reads over an occupied input slot nor spins
// for SSH send credit. Closed sessions still drain pending output.
ensures (result&1)==(!eof && !closed && !left);
ensures ((result&4)!=0)==(out!=0);
ensures ((result&8)!=0)==(!eof && !closed && left!=0 && credit>0);
ensures (result&13)==result;
fn sctl_prove_interest(eof,closed,left,credit,out) {return sctl_interest(eof,closed,left,credit,out);}

// Concrete master workspace boundaries. The last row's maximum record
// ends inside the allocation. The shared request includes a private NUL.
requires i>=0 && i<33;
ensures result==4096+34816+i*65648;
fn sctl_prove_row(i) {
    let p=sctl_poll(4096,i);let q=sctl_row(4096,i);
    let max=sctl_max();let out=sctl_record(q);let next=sctl_row(4096,i+1);
    let end=sctl_polls(4096);
    let extra=sctl_extra(4096,0);let bytes=sctl_bytes();
    assert p>=end+24 && p+8<=extra;
    assert extra+i*320+320<=4096+bytes;
    assert 4096+1024+32+max+1<=q;
    assert q+64+24+32768==out;
    assert out+32776<=next;
    assert next<=end;
    return q;
}

// A PTY is the only session with a terminal name and dimensions, and
// the only one that can receive an update after standard input EOF.
ensures result==((op==10 && n>=1 && n<=255 && cols>=1 && cols<=65535 && rows>=1 && rows<=65535)
    || (op!=10 && !n && !cols && !rows));
fn sctl_prove_pty(op,n,cols,rows) {return sctl_pty(op,n,cols,rows);}

ensures result==((type==12 && pty==1) || (!eof && (type==4 || type==5)));
fn sctl_prove_input(type,pty,eof) {return sctl_input_ok(type,pty,eof);}

// Dynamic listeners carry no target. Fixed destinations must fit both
// the forwarder and the exact message length including its length word.
ensures result==(port>=0 && port<=65535 && ((kind==3 && !target && !hn)
    || ((kind==1 || kind==2) && target>=1 && target<=65535 && hn>=1 && hn<=255)));
ensures !result || (24+hn>=24 && 24+hn<=279);
fn sctl_prove_rule(kind,port,target,hn) {return sctl_rule_ok(kind,port,target,hn);}

ensures result==(op==1 || op==9 || op==10);
fn sctl_prove_group(op) {return sctl_group_op(op);}

ensures result==(a>2 && a<=2147483647 && b>2 && b<=2147483647 && a!=b);
fn sctl_prove_pair(a,b) {return sctl_pair(a,b);}

// Neither a check nor keepalive traffic starts a fresh idle interval.
// The first idle pass after the last operation is the only place to
// create a new deadline. Zero disables expiry and -1 expires immediately
// after the first real operation has cleared the initial grace period.
requires now>=0 && 30000<=0x7fffffffffffffff-now;
ensures result==now+30000;
fn sctl_prove_grace(now) {return sctl_start_idle(now,-1);}

requires now>=0 && ms>0 && ms<=0x7fffffffffffffff-now;
ensures result==now+ms;
fn sctl_prove_persist(now,ms) {return sctl_start_idle(now,ms);}

requires writable_bytes(4624,16);
requires active || !ms;
reads bytes(4624,16);
modifies bytes(4624,16);
ensures result==wait && load64(4632)==end;
fn sctl_prove_no_expiry(now,ms,end,active,wait) {
    store64(4624,ms);store64(4632,end);
    return sctl_idle(4096,now,active,wait);
}

requires now>=0 && now<end && wait>= -1 && wait<=2147483647;
ensures result>=0;
ensures wait<0 || result<=wait;
ensures result<=end-now;
fn sctl_prove_remaining(now,end,wait) {return sctl_remaining(now,end,wait);}

requires writable_bytes(4624,16) && load64(4624)!=0 && load64(4632)>0;
requires now>=load64(4632);
reads bytes(4624,16);
modifies nothing;
ensures result== -3;
fn sctl_prove_idle(now,wait) {return sctl_idle(4096,now,0,wait);}

requires writable_bytes(4624,16);
reads bytes(4624,16);
modifies bytes(4624,16);
ensures result== -3 && !load64(4632);
fn sctl_prove_last_client(now,wait) {
    store64(4624,-1);store64(4632,0);
    return sctl_idle(4096,now,0,wait);
}

requires writable_bytes(4624,16);
requires now>=0 && ms>0 && ms<=0x7fffffffffffffff-now;
reads bytes(4624,16);
modifies bytes(4624,16);
ensures load64(4632)==now+ms;
fn sctl_prove_restart(now,ms,wait) {
    store64(4624,ms);store64(4632,0);
    return sctl_idle(4096,now,0,wait);
}

// An SFTP parser may ask for a maximum 256 KiB packet. A read exposes
// only the available suffix of one data record, never the next record.
ensures result>=0 && result<=32768;
ensures (result!=0)==(at>=0 && at<32768 && left>=1 && left<=32768-at && n>0);
ensures !result || (result<=n && result<=left && (result==n || result==left));
ensures !result || (at+result<=32768 && left-result>=0);
fn sctl_prove_stream_part(at,left,n) {return sctl_stream_part(at,left,n);}

// An outstanding pipelined send leaves the tail of the previous receive
// untouched, including when both records hold a maximum-sized block.
requires at>=0 && at<32768 && n>0 && n<=32768-at;
ensures result==65592;
fn sctl_prove_stream_slots(at,n) {
    let end=sctl_stream_bytes();
    let tx=40;let rx=tx+32776;
    assert tx+8+at+n<=rx;
    assert rx+8+at+n<=end;
    return end;
}
