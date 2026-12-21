import "split.flex";
// Top-level BVH. Each 64-byte node contains a 1-based instance index
// (0 for a branch), bounds and a byte offset to skip that subtree.
fn sc_bounds(o) {
    let a=load64(o+136);let b=load64(o+144);let c=load64(o+152);
    let mesh=load64(o+240);let k=0;
    while k<24 {
        let v=o+64+k;let mid=load64(o+40+k);let x=a;let y=b;let z=c;
        if mesh {
            mid=mid+((sc_axis(v,load64(mesh+24),load64(mesh+32),load64(mesh+40))*a)>>16);
            x=(a*load64(mesh+48))>>16;y=(a*load64(mesh+56))>>16;z=(a*load64(mesh+64))>>16;
        }
        let extent=(sc_abs(load64(v))*x+sc_abs(load64(v+24))*y+sc_abs(load64(v+48))*z)>>16;
        extent=extent+8+(extent>>14);
        store64(o+160+k,mid-extent);store64(o+184+k,mid+extent);k=k+8;
    }
    return 0;
}
fn sc_sort(ids,tmp,n,axis) {
    if n<2 {return 0;}
    let m=n/2;sc_sort(ids,tmp,m,axis);sc_sort(ids+8*m,tmp,n-m,axis);
    let i=0;let j=m;let k=0;
    while k<n {
        if j==n || (i<m && load64(load64(ids+8*i)+axis)<=load64(load64(ids+8*j)+axis)) {
            store64(tmp+8*k,load64(ids+8*i));i=i+1;
        }else {store64(tmp+8*k,load64(ids+8*j));j=j+1;}
        k=k+1;
    }
    sc_words(ids,tmp,n*8);return 0;
}
fn sc_branch(base,node,ids,tmp,n,bins,depth) {
    let span=0;let axis=0;let a=0;
    while a<24 {
        let lo=load64(load64(ids)+160+a);let hi=load64(load64(ids)+184+a);let k=1;
        while k<n {
            let item=load64(ids+k*8);
            let l=load64(item+160+a);let h=load64(item+184+a);
            if l<lo {lo=l;}if h>hi {hi=h;}k=k+1;
        }
        store64(node+8+a,lo);store64(node+32+a,hi);
        if hi-lo>span {axis=a;span=hi-lo;}a=a+8;
    }
    store64(node+56,(2*n-1)*64);
    if n==1 {store64(node,1+(load64(ids)-base)/256);return 0;}
    store64(node,0);let m=0;
    if n>=6 && bins>0 && depth<32 {m=sc_split(ids,tmp,n,span,bins);}
    // Keep a balanced fallback for coincident centres and deep trees.
    if !m {sc_sort(ids,tmp,n,40+axis);m=n/2;}
    sc_branch(base,node+64,ids,tmp,m,bins,depth+1);
    sc_branch(base,node+128*m,ids+8*m,tmp,n-m,bins,depth+1);return 0;
}
fn scene_build(w) {
    let base=load64(w+560);let n=load64(w+512);
    if !n {store64(w+392,0);return 0;}
    let ids=load64(w+592);let i=0;
    while i<n {
        let o=base+i*256;sc_bounds(o);store64(ids+8*i,o);i=i+1;
    }
    let bins=0;if n>=6 {bins=alloc(1088);}
    sc_branch(base,load64(w+584),ids,ids+n*8,n,bins,0);
    if bins>0 {syscall(11,bins,1088,0,0,0,0);}
    let bytes=(2*n-1)*64;
    store64(w+392,bytes);return bytes;
}
