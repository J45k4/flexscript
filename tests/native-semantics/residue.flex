fn subject(x,y,z,a,b,c) {
    let overflow=(x==0x8000000000000000)&(y== -1);
    let divisor=y+(!y)+(overflow<<1);
    return x%divisor;
}
