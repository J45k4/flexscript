import "../sshsig.flex";

// For every 64-byte message digest the exact signed byte string is
// SSHSIG, string("git"), string(""), string("sha512"), string(digest).
requires writable_bytes(4128,27);
reads bytes(4128,27);
modifies bytes(4128,27);
ensures result==1;
ensures load64(4128)==0x474953485353 && load64(4136)==0x7469670300;
ensures load64(4144)==0x6168730600000000 && load8(4152)==53 && load8(4153)==49 && load8(4154)==50;
fn fsg_prove_preamble() {return fsg_preamble(4128);}

requires writable_bytes(4096,127) && readable_bytes(8192,64);
reads bytes(4096,127),bytes(8192,64);
modifies bytes(4096,32),bytes(4155,68);
ensures result==1 && load64(4112)==95;
ensures load8(4155)==0 && load8(4156)==0 && load8(4157)==0 && load8(4158)==64;
ensures forall i in 0..64: load8(4159+i)==old(load8(8192+i));
fn fsg_prove_digest() {
    let c=sw_begin(4096,4128,95);
    sw_take(c,27);
    return fsg_digest(c,8192);
}

ensures (result!=0)==(pn>=74 && pn<=378 && sn>=57 && sn<=121);
ensures !result || (result==39+pn+sn && result>=170 && result<=538);
fn fsg_prove_wire_size(pn,sn) {return fsg_wire_size(pn,sn);}

requires n<63 || n>1024;
reads nothing;
modifies nothing;
ensures result== -1;
fn fsg_prove_armor_size(p,n,out) {return fsg_unarmor(p,n,out);}

requires n<=0 || n>768;
reads nothing;
modifies nothing;
ensures result==0;
fn fsg_prove_encode_size(c,p,n) {return fsg_armor(c,p,n);}

// For either supported wire length, the embedded key matches exactly
// when every byte of the caller's pinned public key matches.
requires readable_bytes(4096,77) && readable_bytes(8192,77);
reads bytes(4096,77),bytes(8192,77);
modifies nothing;
ensures result==((forall i in 0..64: load8(4096+i)==load8(8192+i)) &&
                (forall i in 0..13: load8(4160+i)==load8(8256+i)));
fn fsg_prove_ed_pin() {return fsg_match_pin(4096,77,8192,77);}

requires readable_bytes(4096,130) && readable_bytes(8192,130);
reads bytes(4096,130),bytes(8192,130);
modifies nothing;
ensures !result || (forall i in 0..64: load8(4096+i)==load8(8192+i));
ensures !result || (forall i in 0..64: load8(4160+i)==load8(8256+i));
ensures !result || (load8(4224)==load8(8320) && load8(4225)==load8(8321));
fn fsg_prove_ec_pin() {return fsg_match_pin(4096,130,8192,130);}

requires readable_bytes(4096,130) && readable_bytes(8192,130);
requires forall i in 0..16: load64(4096+8*i)==load64(8192+8*i);
requires load8(4224)==load8(8320) && load8(4225)==load8(8321);
reads bytes(4096,130),bytes(8192,130);
modifies nothing;
ensures result==1;
fn fsg_prove_ec_equal() {return fsg_match_pin(4096,130,8192,130);}

reads nothing;
modifies nothing;
ensures result==((n==77 && pn==77) || (n==130 && pn==130));
fn fsg_prove_pin_size(n,pn) {return fsg_pin_size(n,pn);}
