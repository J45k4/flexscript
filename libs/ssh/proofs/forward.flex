import "../forward.flex";

ensures result==(fd>=0 && fd<2147483648 && port>0 && port<65536 && ms>0 && ms<2147483648);
fn sfr_prove_options(fd,port,ms) {return sfr_options(fd,port,ms);}

// Check the actual session accessors. Only the authenticated client phase
// with an unused channel slot and a native descriptor can accept a caller.
requires s>0 && readable_bytes(s,120);
reads bytes(s,120);
modifies nothing;
ensures result==(load64(s+24)==0 && load64(s+32)==3 && load64(s+8)==0
    && load64(s+112)==0 && load64(s)>=0 && load64(s)<=2147483647);
fn sfr_prove_ready(s) {return sfr_eligible(s);}

// For all sockaddr bytes and returned lengths, an accepted endpoint is
// exactly IPv4 loopback with a nonzero, correctly decoded network port.
requires readable_bytes(p,16);
reads bytes(p,16);
modifies nothing;
ensures result>=0 && result<=65535;
ensures (result!=0)==(len==16 && (load64(p)&65535)==2 && load8(p+4)==127
    && (load8(p+2)!=0 || load8(p+3)!=0));
ensures !result || result==256*load8(p+2)+load8(p+3);
fn sfr_prove_endpoint(p,len) {return sfr_loopback_port(p,len);}

requires writable_bytes(p,3);
reads bytes(p,3);
modifies bytes(p,3);
ensures result==1+((x&255)>=10)+((x&255)>=100);
ensures load8(p)>=48 && load8(p)<=57 && (result==1 || load8(p)>48);
ensures result<2 || (load8(p+1)>=48 && load8(p+1)<=57);
ensures result<3 || (load8(p+2)>=48 && load8(p+2)<=57);
ensures result!=1 || load8(p)-48==(x&255);
ensures result!=2 || (load8(p)-48)*10+load8(p+1)-48==(x&255);
ensures result!=3 || (load8(p)-48)*100+(load8(p+1)-48)*10+load8(p+2)-48==(x&255);
fn sfr_prove_octet(p,x) {return sfr_octet(p,x&255);}

// Arbitrary network address bytes at disjoint model addresses. Include the
// final NUL in the 16-byte frame.
requires readable_bytes(4096,16) && writable_bytes(8192,16);
reads bytes(4096,16),bytes(8192,16);
modifies bytes(8192,16);
ensures result>=7 && result<=15 && load8(8192+result)==0;
fn sfr_prove_origin() {return sfr_origin(4096,8192);}

// Arbitrary receive result, including interrupted, oversized and short
// reads. A busy buffer can neither be replaced nor signal a premature FIN.
requires writable_bytes(q,16);
reads bytes(q,16);
modifies bytes(q,16);
ensures result>= -1 && result<=2;
ensures (result==0)==(old(load64(q+8))==0 && (n== -4 || n== -11));
ensures (result==1)==(old(load64(q+8))==0 && n>0 && n<=32768);
ensures (result==2)==(old(load64(q+8))==0 && n==0);
ensures result!=1 || (load64(q)==0 && load64(q+8)==n);
ensures result==1 || (load64(q)==old(load64(q)) && load64(q+8)==old(load64(q+8)));
fn sfr_prove_stage(q,n) {return sfr_stage(q,n);}

// A short send advances the prefix exactly once. The unread suffix stays
// in the original 32 KiB and no error or retry moves either cursor.
requires writable_bytes(q,16);
requires load64(q)>=0 && load64(q)<=32768;
requires load64(q+8)>=0 && load64(q+8)<=32768-load64(q);
reads bytes(q,16);
modifies bytes(q,16);
ensures result>= -1 && result<=1;
ensures (result==0)==(n== -4 || n== -11);
ensures (result==1)==(n>0 && n<=old(load64(q+8)));
ensures result!=1 || (load64(q)==old(load64(q))+n && load64(q+8)==old(load64(q+8))-n);
ensures result==1 || (load64(q)==old(load64(q)) && load64(q+8)==old(load64(q+8)));
ensures load64(q)>=0 && load64(q)<=32768 && load64(q+8)>=0 && load64(q+8)<=old(load64(q+8));
fn sfr_prove_advance(q,n) {return sfr_advance(q,n);}

requires left>=0 && left<=32768;
ensures result>=0 && result<=left;
ensures (result==0)==(left==0 || credit<=0);
ensures !result || (result<=credit && (result==credit || result==left));
fn sfr_prove_credit(left,credit) {return sfr_packet(left,credit);}

// No local read after local EOF or SSH CLOSE. A pending download can
// always drain, including after a close and while an upload is blocked.
ensures (result&1)==(!eof && !closed && up==0);
ensures ((result&4)!=0)==(down!=0);
ensures (result&5)==result;
fn sfr_prove_events(eof,closed,up,down) {return sfr_events(eof,closed,up,down);}

// Only readable or hung-up SSH sockets trigger the pump. EINTR retries
// without consuming a packet and a timed-out blocking poll stops the relay.
requires ms>=0 && ms<=2147483647;
ensures result>= -1 && result<=1;
ensures (result==1)==(ready>0 && !(local&40) && !(remote&32) && (remote&17)!=0);
ensures ready!= -4 || result==0;
ensures ready!=0 || (result== -1)==(ms>0);
ensures ready<=0 || !((local|remote)&32) || result== -1;
fn sfr_prove_polled(ready,ms,local,remote) {return sfr_polled(ready,ms,local,remote);}
