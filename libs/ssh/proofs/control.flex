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
ensures !result || ((op==1 && cn>=1 && cn<=32768) || ((op==2 || op==3) && cn==0));
ensures !result || (24+hn+un+cn>=26 && 24+hn+un+cn<=33302);
fn sctl_prove_request(op,hn,port,un,cn) {return sctl_shape(op,hn,port,un,cn);}

// Every operation, including stop, requires an exact destination and a
// fully consumed request. Exec alone requires a nonempty command.
ensures result>=0 && result<=3;
ensures !result || (result==op && expected==port && port>0 && port<=65535 && host && user && !left);
ensures (result==1)==(op==1 && expected==port && port>0 && port<=65535
    && host && user && cn>=1 && cn<=32768 && !left);
ensures (result>1)==((op==2 || op==3) && expected==port && port>0 && port<=65535
    && host && user && !cn && !left);
fn sctl_prove_authorize(op,port,expected,host,user,cn,left) {
    return sctl_authorize(op,port,expected,host,user,cn,left);
}

// Header reads suffice for arbitrary actual record sizes including negative
// syscall results. Check magic, exact length and all direction-specific caps.
requires readable_bytes(p,8);
reads bytes(p,8);
modifies nothing;
ensures !result || (n>=8 && n<=33302 && load8(p)==70 && load8(p+1)==83
    && load8(p+2)==49 && load8(p+3)==result);
ensures !result || n==8+(load8(p+4)<<24)+(load8(p+5)<<16)+(load8(p+6)<<8)+load8(p+7);
ensures !result || (result>=1 && result<=8) || (result>=129 && result<=131);
ensures result!=1 || n>=27;
ensures (result!=2 && result!=3) || (n>=26 && n<=534);
ensures (result!=4 && result!=6 && result!=7) || (n>8 && n<=32776);
ensures (result!=5 && result<129) || n==8;
ensures result!=8 || n==12;
fn sctl_prove_frame(p,n) {return sctl_frame(p,n);}

requires writable_bytes(p,8);
reads bytes(p,8);
modifies bytes(p,8);
ensures !result || (result>=8 && result<=33302 && result==n+8);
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
ensures result==4096+34816+i*65632;
fn sctl_prove_row(i) {
    let p=sctl_poll(4096,i);let q=sctl_row(4096,i);
    let max=sctl_max();let out=sctl_record(q);let next=sctl_row(4096,i+1);
    let end=4096+34816+sctl_limit()*sctl_row_size();
    assert p>=4096+552 && p+8<=4096+832;
    assert 4096+1024+32+max+1<=q;
    assert q+48+24+32768==out;
    assert out+32776<=next;
    assert next<=end;
    return q;
}
