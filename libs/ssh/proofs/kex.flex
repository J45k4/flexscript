import "../kex.flex";

ensures !strict || result==(sequence==1);
ensures strict || result;
fn kx_prove_first(strict,sequence) {return kx_first_ok(strict,sequence);}

ensures result==(!(!guess || (kex==2 && host==2)));
fn kx_prove_discard(guess,kex,host) {return kx_discard(guess,kex,host);}

// One scan step over an arbitrary supported or unknown name. Clients
// choose the highest supported rank and servers retain the first match.
requires selected>=0 && selected<=3 && next>=0 && next<=3;
ensures result==selected || result==next;
ensures (!result)==(!selected && !next);
ensures !server || !selected || result==selected;
ensures server || (result>=selected && result>=next);
fn kx_prove_preference(server,selected,next) {return kx_prefer(server,selected,next);}

ensures result==(cipher==1 || cipher==2 || (cipher==3 && strict==1));
fn kx_prove_allowed(cipher,strict) {return sp_allowed(cipher,strict);}

// Exact wire spellings, using little-endian words independent of the
// executable byte comparison. The final eight-byte spans overlap their
// predecessors so the last byte is covered for both name lengths.
requires readable_bytes(4096,22);
reads bytes(4096,22);
modifies nothing;
ensures result>=0 && result<=2;
ensures (result==1)==(load64(4096)==0x672d383231736561
    && load64(4104)==0x736e65706f406d63 && load64(4110)==0x6d6f632e6873736e);
ensures (result==2)==(load64(4096)==0x672d363532736561
    && load64(4104)==0x736e65706f406d63 && load64(4110)==0x6d6f632e6873736e);
fn kx_prove_gcm_id() {return kx_cipher_id(4096,22);}

requires readable_bytes(4096,29);
reads bytes(4096,29);
modifies nothing;
ensures !result || result==3;
ensures (result==3)==(load64(4096)==0x3032616863616863
    && load64(4104)==0x303331796c6f702d && load64(4112)==0x73736e65706f4035
    && load64(4117)==0x6d6f632e6873736e);
fn kx_prove_chacha_id() {return kx_cipher_id(4096,29);}

requires n!=22 && n!=29;
reads nothing;
modifies nothing;
ensures result==0;
fn kx_prove_unknown_size(n) {return kx_cipher_id(4096,n);}

// Each side installs the other's transmit key for its own receive
// direction, without aliasing the two 64-byte traffic key slots.
requires server==0 || server==1;
requires sending==0 || sending==1;
ensures (result==0)==(server!=sending);
ensures (result==1)==(server==sending);
fn kx_prove_direction(server,sending) {
    let direction=kx_direction(server,sending);
    let peer=kx_direction(!server,!sending);
    let reverse=kx_direction(server,!sending);
    let key=kx_key(4096,direction);let other=kx_key(4096,reverse);
    assert direction==peer && direction!=reverse;
    assert key>=4096+1728 && key+64<=4096+1856;
    assert key+64<=other || other+64<=key;
    return direction;
}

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

// Only the initial verified signature belongs to the retained session ID.
requires readable_bytes(4096,48) && readable_bytes(8192,64);
requires writable_bytes(598288,64);
reads bytes(4096,48),bytes(8192,64),bytes(598288,64);
modifies bytes(598288,64);
ensures result==(verified==1);
ensures !result || load64(4136) || (forall i in 0..64: load8(598288+i)==load8(8192+i));
ensures (result && !load64(4136)) || (forall i in 0..64: load8(598288+i)==old(load8(598288+i)));
fn kx_prove_signature(verified) {return kx_record_signature(4096,8192,verified);}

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

// A rekey can change the cipher. Check all key bytes and the unused
// portions of the old key, starting from arbitrary prior state.
requires writable_bytes(4096,128) && readable_bytes(8192,16) && readable_bytes(12288,12);
reads bytes(4096,128),bytes(8192,16),bytes(12288,12);
modifies bytes(4096,128);
ensures result==1 && load64(4128)==0 && load64(4136)==0 && load64(4152)==1;
ensures (strict && load64(4144)==0) || (!strict && load64(4144)==old(load64(4144)));
ensures forall i in 0..16: load8(4096+i)==load8(8192+i);
ensures forall i in 0..12: load8(4112+i)==load8(12288+i);
ensures forall i in 0..64: load8(4160+i)==0;
fn kx_prove_install128(strict) {return sp_install_cipher(4096,8192,12288,strict,1);}

requires writable_bytes(4096,128) && readable_bytes(8192,32) && readable_bytes(12288,12);
reads bytes(4096,128),bytes(8192,32),bytes(12288,12);
modifies bytes(4096,128);
ensures result==1 && load64(4128)==0 && load64(4136)==0 && load64(4152)==2;
ensures (strict && load64(4144)==0) || (!strict && load64(4144)==old(load64(4144)));
ensures forall i in 0..16: load8(4096+i)==0;
ensures forall i in 0..12: load8(4112+i)==load8(12288+i);
ensures forall i in 0..32: load8(4160+i)==load8(8192+i) && load8(4192+i)==0;
fn kx_prove_install256(strict) {return sp_install_cipher(4096,8192,12288,strict,2);}

requires writable_bytes(4096,128) && readable_bytes(8192,64);
reads bytes(4096,128),bytes(8192,64);
modifies bytes(4096,128);
ensures result==1 && load64(4128)==0 && load64(4136)==0 && load64(4144)==0 && load64(4152)==3;
ensures forall i in 0..32: load8(4096+i)==0;
ensures forall i in 0..64: load8(4160+i)==load8(8192+i);
fn kx_prove_install_chacha() {return sp_install_cipher(4096,8192,0,1,3);}

// A missing choice, an unknown cipher, or non-strict ChaCha cannot
// access key material or change a live direction.
requires cipher<1 || cipher>3 || (cipher==3 && strict!=1);
reads nothing;
modifies nothing;
ensures result==0;
fn kx_prove_invalid_install(strict,cipher) {
    return sp_install_cipher(4096,8192,12288,strict,cipher);
}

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
