import "../jump.flex";

// Only distinct non-stdio descriptors can survive into the relay. The
// sorted gaps used by close_range contain neither live descriptor.
ensures result==(a>=3 && a<=2147483647 && b>=3 && b<=2147483647 && a!=b);
fn sj_prove_endpoints(a,b) {return sj_endpoints(a,b);}

requires writable_bytes(4096,32);
requires a>=3 && a<b && b<=2147483647;
reads bytes(4096,32);
modifies bytes(4096,32);
ensures result==1;
ensures load64(4096)==a-1 && load64(4104)==a+1;
ensures load64(4112)==b-1 && load64(4120)==b+1;
ensures load64(4096)>=2 && load64(4120)<=2147483648;
fn sj_prove_ranges(a,b) {return sj_ranges(a,b,4096);}

ensures result==(handler==0 && (flags&2)==0);
fn sj_prove_reaper(handler,flags) {return sj_disposition(handler,flags);}

// A failed connection and either pre-authentication phase cannot be
// eligible to open a first-hop direct-tcpip channel.
requires s>0 && readable_bytes(s,120);
requires load64(s+24)!=0 || load64(s+32)!=3 || load64(s+8)!=0 || load64(s+112)!=0;
reads bytes(s,120);
modifies nothing;
ensures !result;
fn sj_prove_requires_login(s) {return sfr_eligible(s);}
