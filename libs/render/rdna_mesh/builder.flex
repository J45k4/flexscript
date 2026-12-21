// Sort original indices by centroid along the longest box axis. A stable
// merge keeps the split balanced even for coincident triangles.
fn mesh_key(src,id,axis) {
    let a=src+id*80+axis;
    return load64(a)+load64(a+24)+load64(a+48);
}
fn mesh_sort(src,ids,tmp,n,axis) {
    if n<2 {return 0;}
    let m=n/2;
    mesh_sort(src,ids,tmp,m,axis);
    mesh_sort(src,ids+m*8,tmp,n-m,axis);
    let i=0;let j=m;let k=0;
    while k<n {
        if j==n || (i<m && mesh_key(src,load64(ids+i*8),axis)<=mesh_key(src,load64(ids+j*8),axis)) {
            store64(tmp+k*8,load64(ids+i*8));i=i+1;
        } else {
            store64(tmp+k*8,load64(ids+j*8));j=j+1;
        }
        k=k+1;
    }
    k=0;
    while k<n {store64(ids+k*8,load64(tmp+k*8));k=k+1;}
    return 0;
}
fn mesh_node(src,ids,tmp,n,p) {
    if n==1 {
        let id=load64(ids);
        let t=src+80*id;
        store64(p,(id<<48)|(load64(t+72)<<32));
        let k=0;
        while k<72 {store64(p+8+k,load64(t+k));k=k+8;}
        return 0;
    }
    store64(p,0);
    store64(p+56,(2*n-1)*80);
    let axis=0;let span=-1;let a=0;
    while a<24 {
        let lo=268435456;let hi=-268435456;let i=0;
        while i<n {
            let t=src+load64(ids+8*i)*80+a;
            let v=0;
            while v<72 {
                let x=load64(t+v);
                if x<lo {lo=x;}
                if x>hi {hi=x;}
                v=v+24;
            }
            i=i+1;
        }
        store64(p+8+a,lo);store64(p+32+a,hi);
        if hi-lo>span {axis=a;span=hi-lo;}
        a=a+8;
    }
    mesh_sort(src,ids,tmp,n,axis);
    let m=n/2;
    mesh_node(src,ids,tmp,m,p+80);
    mesh_node(src,ids+m*8,tmp,n-m,p+m*160);
    return 0;
}
fn mesh_build(triangles,count) {
    if count<0 || count>65535 || (count>0 && triangles==0) {return 0;}
    let i=0;
    while i<count {
        let t=triangles+i*80;
        if load64(t+72)<1 || load64(t+72)>65535 {return 0;}
        let j=0;
        while j<72 {
            let x=load64(t+j);
            if x< -268435456 || x>=268435456 {return 0;}
            j=j+8;
        }
        i=i+1;
    }
    let bytes=8;
    if count>0 {bytes=bytes+(2*count-1)*80;}
    let tree=alloc(bytes+16*count);
    if tree<=0 {return 0;}
    store64(tree,bytes);
    let ids=tree+bytes;
    i=0;
    while i<count {store64(ids+i*8,i);i=i+1;}
    if count>0 {mesh_node(triangles,ids,ids+8*count,count,tree+8);}
    return tree;
}
fn mesh_bytes(tree) {
    if !tree {return 0;}
    return load64(tree);
}
