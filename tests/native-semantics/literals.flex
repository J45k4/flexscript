fn subject(x,y,z,a,b,c) {
    let low=(x+127)-(y-128);
    return (low^0x8000000000000001)+(-z*257);
}
