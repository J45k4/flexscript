import "../../../lib/gpu.flex";
// Packed linear HDR, 4 integer and 12 fractional bits per channel.
fn film_sat(x) {if x<0 {return 0;}if x>65535 {return 65535;}return x;}
fn film_pack(r,g,b) {return film_sat(r)|(film_sat(g)<<16)|(film_sat(b)<<32);}
fn film_abs(x) {if x<0 {return -x;}return x;}
fn film_hash(x) {
    let v=(x*747796405+2891336453)&4294967295;
    v=((v^(v>>16))*277803737)&4294967295;
    return (v^(v>>15))&4095;
}
fn film_sqrt(x) {
    let bit=65536;let r=0;
    while bit>0 {
        let q=r+bit;if q*q<=x {r=q;}
        bit=bit>>1;
    }
    return r;
}
fn film_scale(c,n) {
    return film_pack(((c&65535)*n)>>12,(((c>>16)&65535)*n)>>12,(((c>>32)&65535)*n)>>12);
}
fn film_sum(a,b) {return film_pack((a&65535)+(b&65535),((a>>16)&65535)+((b>>16)&65535),((a>>32)&65535)+((b>>32)&65535));}
