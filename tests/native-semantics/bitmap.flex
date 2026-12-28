fn subject(x,y,z,a,b,c) {
    let packed=(x&y)|(~x&z);
    return ((packed>>a)^(b<<c))&4294967295;
}
