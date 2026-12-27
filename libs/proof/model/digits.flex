// Exact integer limbs use radix 10^9. Keep the scalar arithmetic pure so
// the machine-word verifier can check it independently of model proofs.
fn mi_product_digit(acc,x,y,carry) {return acc+x*y+carry;}
fn mi_extend_digit(rem,digit) {return rem*1000000000+digit;}
fn mi_sum_digit(a,b,carry,subtract) {
    if subtract {return a+carry-b;}
    return a+carry+b;
}
fn mi_carry_digit(d) {
    if d<0 {return -1;}
    if d>=1000000000 {return 1;}
    return 0;
}
fn mi_reduce_digit(d) {
    if d<0 {return d+1000000000;}
    if d>=1000000000 {return d-1000000000;}
    return d;
}
fn mi_next_decimal(value,digit) {return value*10+digit;}
fn mi_midpoint(lo,hi) {return (lo+hi)/2;}
