// Test-only binary interface for mlkem.py. All inputs are synthetic.
// One operation per process. Exit 10 means the public API returned 0.
import "../../libs/crypto/mlkem.flex";

fn mlkem_io(write,p,n) {
    while n>0 {
        let done=syscall(write,write,p,n,0,0,0);
        if done>0 {p=p+done;n=n-done;}
        else if done!=-4 {return 0;}
    }
    return 1;
}
fn mlkem_request(w) {
    let ek=w+cr_mlkem_work_size();let dk=ek+1184;
    let ct=dk+2400;let kr=ct+1088;let seed=kr+64;
    if !mlkem_io(0,seed,1) {return 1;}
    let op=load8(seed);
    if op==75 || op==71 {
        if op==75 {
            // K, public key generation.
            if !crypto_mlkem768_keypair(ek,dk) {return 10;}
        } else {
            // G, FIPS 203 Algorithm 16 with d || z supplied by the test.
            if !mlkem_io(0,seed,64) || !cr_mlkem_keygen(seed,dk,w) {return 2;}
            cr_copy(ek,dk+1152,1184);
        }
        return !mlkem_io(1,ek,3584);
    }
    if op==69 || op==77 {
        if !mlkem_io(0,ek,1184) {return 3;}
        if op==69 {
            // E, public encapsulation.
            if !crypto_mlkem768_encaps(ek,ct,kr) {return 10;}
        } else {
            // M, Algorithm 17 with m supplied by the test.
            if !mlkem_io(0,seed,32) || !cr_mlkem_canonical(ek)
                || !cr_mlkem_encaps(ek,seed,ct,kr,w) {return 4;}
        }
        return !mlkem_io(1,ct,1120);
    }
    if op==68 {
        // D, public decapsulation.
        if !mlkem_io(0,dk,3488) {return 5;}
        if !crypto_mlkem768_decaps(dk,ct,kr) {return 10;}
        return !mlkem_io(1,kr,32);
    }
    return 6;
}
fn main() {
    let size=cr_mlkem_work_size()+4801;
    let p=cr_alloc(size);
    if !p {return 7;}
    let rc=mlkem_request(p+1);
    cr_free(p,size);
    return rc;
}
