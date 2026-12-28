fn subject(x,y,z,a,b,c) {
    if x>=128 {return x-2147483648;}
    return x+(-129);
}
