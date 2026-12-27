import "../kex.flex";

ensures !strict || result==(sequence==1);
ensures strict || result;
fn kx_prove_first(strict,sequence) {return kx_first_ok(strict,sequence);}

ensures result==(!(!guess || (kex==2 && host==2)));
fn kx_prove_discard(guess,kex,host) {return kx_discard(guess,kex,host);}

requires count>=0;
ensures !result || (epoch!=0 || !strict);
ensures !result || (type>=2 && type<=4 && count+1<=64);
ensures result || (epoch==0 && strict) || type<2 || type>4 || count>=64;
fn kx_prove_extra(epoch,strict,type,count) {return kx_allow_extra(epoch,strict,type,count);}

// Model two disjoint buffers with arbitrary contents, including arbitrary
// epoch, previous public key and proposed host key.
requires writable_bytes(4096,224) && readable_bytes(8192,32);
reads bytes(4096,224),bytes(8192,32);
modifies bytes(4288,32);
ensures result==(!load64(4136) || (forall i in 0..32: old(load8(4288+i))==load8(8192+i)));
ensures !result || (forall i in 0..32: load8(4288+i)==load8(8192+i));
ensures !load64(4136) || (forall i in 0..32: load8(4288+i)==old(load8(4288+i)));
fn kx_prove_host_binding() {return kx_accept_host(4096,8192);}

requires writable_bytes(4096,192) && readable_bytes(8192,32);
reads bytes(4096,192),bytes(8192,32);
modifies bytes(4256,32);
ensures result==4256;
ensures load64(4136) || (forall i in 0..32: load8(4256+i)==load8(8192+i));
ensures !load64(4136) || (forall i in 0..32: load8(4256+i)==old(load8(4256+i)));
fn kx_prove_session_id() {return kx_session_id(4096,8192);}

// Install a fresh key in exactly one direction. For a strict exchange the
// sequence resets. For a legacy peer the prior sequence is retained.
requires writable_bytes(4096,64) && readable_bytes(8192,16) && readable_bytes(12288,12);
reads bytes(4096,64),bytes(8192,16),bytes(12288,12);
modifies bytes(4096,28),bytes(4128,32);
ensures result==1 && load64(4128)==0 && load64(4136)==0 && load64(4152)==1;
ensures (strict && load64(4144)==0) || (!strict && load64(4144)==old(load64(4144)));
ensures forall i in 0..16: load8(4096+i)==old(load8(8192+i));
ensures forall i in 0..12: load8(4112+i)==old(load8(12288+i));
fn kx_prove_install(strict) {return sp_install(4096,8192,12288,strict);}

// The first nonzero octet of K decides whether the positive mpint needs
// a sign guard. All remaining bytes remain symbolic in either branch.
requires readable_bytes(8192,32) && writable_bytes(4096,37);
requires load8(8192)>=128;
reads bytes(4096,37),bytes(8192,32);
modifies bytes(4096,37);
ensures result==37 && load8(4096)==0 && load8(4097)==0 && load8(4098)==0 && load8(4099)==33 && load8(4100)==0;
ensures forall i in 0..32: load8(4101+i)==old(load8(8192+i));
fn kx_prove_positive() {return kx_positive(4096,8192,32);}

requires readable_bytes(8192,32) && writable_bytes(4096,37);
requires load8(8192)>0 && load8(8192)<128;
reads bytes(4096,37),bytes(8192,32);
modifies bytes(4096,36);
ensures result==36 && load8(4096)==0 && load8(4097)==0 && load8(4098)==0 && load8(4099)==32;
ensures forall i in 0..32: load8(4100+i)==old(load8(8192+i));
fn kx_prove_minimal() {return kx_positive(4096,8192,32);}
