// These roots check the production codecs and arithmetic. Socket, clock,
// resolver configuration and entropy syscalls are exercised by native tests.
import "../net.flex";

ensures (result>=0)==(now>=0 && timeout>0 && now+timeout>now);
ensures result== -1 || (result==now+timeout && result>now);
fn sn_prove_deadline(now,timeout) {return sn_deadline(now,timeout);}

// In particular, a very distant deadline cannot turn into a negative
// Linux poll timeout (which would mean wait forever).
ensures result>=0 && result<=2147483647;
ensures (result>0)==(now>=0 && deadline>now);
ensures !result || (result<=deadline-now && (result==2147483647 || result==deadline-now));
fn sn_prove_left(now,deadline) {return sn_left(now,deadline);}

requires n>=0 && at>=0 && at<=n;
ensures (result!= -1)==(got>0 && at+got>at && at+got<=n);
ensures result== -1 || result==at+got;
fn sn_prove_progress(n,at,got) {return sn_progress(n,at,got);}

requires events==1 || events==4;
ensures result==(!(revents&32) && ((events&revents)!=0 || (revents&8)!=0 || (revents&16)!=0));
fn sn_prove_ready(events,revents) {return sn_ready(events,revents);}

// All local listener addresses, including the ephemeral-port request.
requires writable_bytes(p,32) && port>=0 && port<=65535;
reads bytes(p,32);
modifies bytes(p,32);
ensures result==p && load8(p)==2 && load8(p+1)==0;
ensures load8(p+2)*256+load8(p+3)==port;
ensures load8(p+4)==127 && load8(p+5)==0 && load8(p+6)==0 && load8(p+7)==1;
ensures load64(p+8)==0 && load64(p+16)==0 && load64(p+24)==0;
fn sn_prove_loopback(p,port) {return sn_loopback(p,port);}

requires writable_bytes(p,32) && port>=0 && port<=65535;
reads bytes(p,32);
modifies bytes(p,32);
ensures result==p+8 && load8(p)==10 && load8(p+1)==0;
ensures load8(p+2)*256+load8(p+3)==port;
ensures forall k in 4..32: load8(p+k)==0;
fn snd_prove_ipv6_address(p,port) {return snd_address(p,10,port);}

// Check every single-octet decimal encoding, including zero, leading
// zeroes, non-digits, exact 255 and numeric overflow.
requires n>=0 && n<=3 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>= -1 && result<=255;
ensures (result>=0)==(n>=1 && load8(p)>=48 && load8(p)<=57
    && (n<2 || (load8(p)>48 && load8(p+1)>=48 && load8(p+1)<=57))
    && (n<3 || (load8(p+2)>=48 && load8(p+2)<=57
        && 100*load8(p)+10*load8(p+1)+load8(p+2)<=5583)));
ensures result<0 || n!=1 || result==load8(p)-48;
ensures result<0 || n!=2 || result==10*load8(p)+load8(p+1)-528;
ensures result<0 || n!=3 || result==100*load8(p)+10*load8(p+1)+load8(p+2)-5328;
fn snd_prove_octet(p,n) {return snd_octet(p,n);}

requires c>=0 && c<=255;
ensures result>=0 && result<=255;
ensures result==c+32*(c>=65 && c<=90);
fn snd_prove_case(c) {return snd_lower(c);}

// Exact header policy, expressed in individual wire bytes. A truncated
// match may request a TCP retry, but cannot yield a UDP address.
requires n>=0 && n<=4097 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n>=12 && n<=4096 && 256*load8(p)+load8(p+1)==id
    && (load8(p+2)&248)==128 && (load8(p+3)&64)==0
    && ((load8(p+3)&15)==0 || (load8(p+3)&15)==3)
    && load8(p+4)==0 && load8(p+5)==1);
fn snd_prove_header(p,n,id) {return snd_header(p,n,id);}

requires n>=0 && n<=4096 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures (result>=0)==(at>=0 && at<=n-10 && at+10+(load8(p+at+8)*256+load8(p+at+9))<=n);
ensures result== -1 || result==at+10+(load8(p+at+8)*256+load8(p+at+9));
fn snd_prove_record_end(p,n,at) {return snd_rr_end(p,n,at);}

// Every label decoder step either fails, admits an in-bounds literal, or
// consumes a complete compression pointer. Includes the terminal root label.
requires limit>=13 && limit<=4096 && at>=12 && at<limit && used>=0 && used<=255;
requires readable_bytes(4096,limit);
reads bytes(4096,limit);
modifies nothing;
ensures result== -1 || (result>=0 && result<=63) || (result>=49152 && result<=65535);
ensures (result>=49152)==(load8(4096+at)>=192 && at+2<=limit);
ensures result<49152 || result==load8(4096+at)*256+load8(4097+at);
ensures (result>=0 && result<=63)==(load8(4096+at)<=63
    && at+1+load8(4096+at)<=limit && used+1+load8(4096+at)<=255);
ensures result<0 || result>63 || result==load8(4096+at);
fn snd_prove_label(at,limit,used) {return snd_label(4096,at,limit,used);}

requires at>=12 && at<=4094 && hops>=0;
requires readable_bytes(marks,at);
reads bytes(marks,at);
modifies nothing;
ensures !result || (target>=12 && target<=4093 && at-target>0 && hops+1<=16);
ensures result==(target>=12 && target<at && hops<16 && load8(marks+target)!=0);
fn snd_prove_pointer(marks,at,target,hops) {return snd_pointer(marks,at,target,hops);}

// The selector receives a zero type for non-IN records. Aliases, opposite
// address families and records belonging to another name cannot supply data.
ensures result==0 || result== -1 || result==1 || result==5 || result==28;
ensures (result==1)==(same && rr==1 && kind==1);
ensures (result==28)==(same && rr==28 && kind==28);
ensures (result==5)==(same && rr==5);
ensures (result== -1)==(same && (rr==1 || rr==28) && kind!=rr);
fn snd_prove_answer_kind(same,rr,kind) {return snd_answer_kind(same,rr,kind);}
