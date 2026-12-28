fn subject(x,y,z,a,b,c) {
    let r=x+y;
    if r>=z {r=r-a;} else {r=r+b;}
    return r^c;
}
