import "../../libs/scene.flex";
fn check_branch(w,node,end,seen,depth) {
    h_assert(node+64<=end && depth<64,"instance node extent or depth");
    let tag=load64(node);
    if tag {
        h_assert(tag>0 && tag<=load64(w+512) && !load8(seen+tag-1),"leaf identity");
        store8(seen+tag-1,1);
        h_assert(h_bytes(node+8,load64(w+560)+(tag-1)*256+160,48),"leaf bounds");
        h_assert(load64(node+56)==64,"leaf stride");return node+64;
    }
    let left=node+64;let right=check_branch(w,left,end,seen,depth+1);
    let after=check_branch(w,right,end,seen,depth+1);
    h_assert(after==node+load64(node+56),"branch skip");
    let k=8;
    while k<32 {
        let lo=load64(left+k);let hi=load64(left+24+k);
        if load64(right+k)<lo {lo=load64(right+k);}
        if load64(right+24+k)>hi {hi=load64(right+24+k);}
        h_assert(load64(node+k)==lo && load64(node+24+k)==hi,"tight bounds");
        k=k+8;
    }
    return after;
}
fn check_instances() {
    let n=3137;let w=scene_new(n,1,1);let m=scene_material(w,1,0,3200,0);
    let i=0;
    while i<n {
        let v=(i*71513%401-200)*870001;
        if i<900 {v=0;}
        h_assert(scene_sphere(w,m,v,v/11,(v%1009)*97,12+i%71),"instance");i=i+1;
    }
    let bytes=scene_build(w);let nodes=load64(w+584);
    h_assert(bytes==64*(2*n-1),"size");
    let seen=alloc(n);let copy=alloc(bytes);
    h_assert(check_branch(w,nodes,nodes+bytes,seen,0)==nodes+bytes,"preorder");
    i=0;while i<n {h_assert(load8(seen+i),"lost instance");i=i+1;}
    sc_words(copy,nodes,bytes);
    h_assert(scene_build(w)==bytes && h_bytes(nodes,copy,bytes),"repeatable build");
    syscall(11,copy,bytes,0,0,0,0);syscall(11,seen,n,0,0,0,0);scene_drop(w);return 1;
}
fn main() {
    check_instances();
    let w=scene_new(4,4,3);
    h_assert(w && !scene_build(w),"empty world");
    let mat=scene_material(w,sc_rgb(4096,120,0),0,100,0);
    h_assert(!scene_sphere(w,0,0,0,0,1),"missing material");
    let a=scene_box(w,mat,65536,0,0,65536,32768,100);
    scene_rotate(a,0,0,1570796);
    let b=scene_sphere(w,mat,65536,0,0,1000);scene_attach(b,a);
    h_assert(sc_abs(load64(b+48)-65536)<=1,"rotation");
    scene_sphere(w,mat,0,-500000,0,4000);
    scene_cylinder(w,mat,0,500000,0,4000,4000);
    h_assert(!scene_box(w,mat,0,0,0,100,100,100),"capacity");
    h_assert(scene_build(w)==7*64,"tree size");
    let p=load64(w+584);let i=0;let visited=0;
    while i<7 {
        let q=p+i*64;let tag=load64(q);
        if tag {visited=visited|(1<<tag);}
        h_assert(load64(q+16)>=load64(p+16) && load64(q+40)<=load64(p+40),"bounds");i=i+1;
    }
    h_assert(visited==30,"node coverage");
    scene_drop(w);return 0;
}
