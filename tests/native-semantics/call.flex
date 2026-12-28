fn subject(x,y,z,a,b,c) {
    let keep=(x+y)^c;
    let folded=fold(a,z,c,y,b,x);
    return folded-keep;
}
fn fold(q,r,s,t,u,v) {
    return ((q-r)^(s+t))+(u-v);
}
