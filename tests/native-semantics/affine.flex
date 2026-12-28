fn subject(x,y,z,a,b,c) {
    let n=(x+y)*3-(y<<2);
    if n<y {return n^x;}
    else {return y-n;}
}
