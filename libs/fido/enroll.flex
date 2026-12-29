// Enrollment with a fresh proof-of-possession assertion. This is separate
// from manufacturer attestation, and works even with attestation "none".
import "credential.flex";

fn fido_enroll(dev,rp,user,user_n,name,alg,resident,uv,pin,pin_n) {
    let w=cr_alloc(104);if !w {return 0;}
    let c=fido_make_credential(dev,rp,user,user_n,name,alg,resident,uv,pin,pin_n);
    if c && (!crypto_random(w,32) ||
        fido_assert(dev,c,w,uv,pin,pin_n,fido_cred_counter(c),w+32)<0) {c=fido_cred_free(c);}
    cr_free(w,104);
    return c;
}
