import "../../libs/proof/model/digits.flex";

// The mask covers every radix-10^9 digit and a larger set up to 2^30-1.
// Every intermediate sum of these nonnegative values fits in a signed word.
reads nothing;
modifies nothing;
ensures result >= 0 && result < 2305843009213693952;
fn check_product(acc,x,y,carry) {
    return mi_product_digit(acc&1073741823,x&1073741823,y&1073741823,carry&1073741823);
}
reads nothing;
modifies nothing;
ensures result >= 0 && result < 1152921504606846976;
fn check_extend(rem,digit) {
    return mi_extend_digit(rem&1073741823,digit&1073741823);
}

reads nothing;
modifies nothing;
ensures result>=0 && result<2000000000;
fn check_add(x,y,carry) {
    let a=x&1073741823;let b=y&1073741823;
    if a>=1000000000 || b>=1000000000 {return 0;}
    return mi_sum_digit(a,b,carry&1,0);
}
reads nothing;
modifies nothing;
ensures result>= -1000000000 && result<1000000000;
fn check_sub(x,y,borrow) {
    let a=x&1073741823;let b=y&1073741823;
    if a>=1000000000 || b>=1000000000 {return 0;}
    return mi_sum_digit(a,b,-(borrow&1),1);
}
requires v>= -1000000000 && v<2000000000;
reads nothing;
modifies nothing;
ensures result>=0 && result<1000000000;
fn check_carry(v) {
    let c=mi_carry_digit(v);
    let r=mi_reduce_digit(v);
    if v<0 {assert c== -1 && r==v+1000000000;}
    else if v>=1000000000 {assert c==1 && r==v-1000000000;}
    else {assert !c && r==v;}
    return r;
}
requires n>=0 && n<100000000 && d>=0 && d<=9;
reads nothing;
modifies nothing;
ensures result>=0 && result<1000000000;
fn check_decimal(n,d) {return mi_next_decimal(n,d);}
reads nothing;
modifies nothing;
ensures result>=0 && result<1073741824;
fn check_midpoint(a,b) {
    let lo=a&1073741823;let hi=b&1073741823;
    if hi-lo<2 {return 0;}
    let mid=mi_midpoint(lo,hi);
    assert lo+hi<2147483648;
    assert lo<mid;
    assert mid<hi;
    return mid;
}
