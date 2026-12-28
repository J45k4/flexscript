ensures result==y+(x&0x7fffffffffffffff);
fn subject(x,y,z,a,b,c) {
    let n=x&0x7fffffffffffffff;
    let sum=y;
    invariant n>=0;
    invariant sum+n==y+(x&0x7fffffffffffffff);
    decreases n;
    while n {
        sum=sum+1;
        n=n-1;
    }
    return sum;
}
