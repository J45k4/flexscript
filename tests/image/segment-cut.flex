// Check the cut solver against exhaustive energy minimization, including the
// intersection of all tied minimizers (the smallest foreground solution).
fn seg_test_energy(data,w,n,mask) {
    let k=0;let energy=0;
    while k<n {
        let p=data+k*24;let bit=(mask>>k)&1;
        if bit {energy=energy+load64(p);}
        if k%w && bit!=((mask>>(k-1))&1) {energy=energy+load64(p+8);}
        if k>=w && bit!=((mask>>(k-w))&1) {energy=energy+load64(p+16);}
        k=k+1;
    }
    return energy;
}

fn seg_test_next(v) {return (v*1664525+1013904223)&0xffffffff;}

fn seg_test_cut() {
    let nodes=alloc(9*20);
    let data=alloc(9*24);
    ft_assert(nodes>0 && data>0,"cut test allocation");
    let seed=1709;
    let trial=0;
    while trial<432 {
        let w=1+trial%3;let h=1+(trial/3)%3;
        let n=w*h;
        bytes_fill(nodes,0,9*20);
        let k=0;
        while k<n {
            let p=nodes+k*16;
            let d=data+k*24;
            seed=seg_test_next(seed);
            let cost=(seed>>16)%121-60;
            if (trial/9)%3==0 {cost=cost%4;}
            if trial<9 {cost=0;}
            store64(p,cost);store64(d,cost);
            if k%w {
                seed=seg_test_next(seed);
                let diff=(seed>>8)%34000;
                im_seg_edge(p,p-16,0,diff);
                store64(d+8,1+114000/(1200+diff));
            }
            if k>=w {
                seed=seg_test_next(seed);
                let diff=(seed>>8)%34000;
                im_seg_edge(p,p-w*16,2,diff);
                store64(d+16,1+114000/(1200+diff));
            }
            k=k+1;
        }
        let mask=0;let best=100000;let expected=0;
        while mask<(1<<n) {
            let e=seg_test_energy(data,w,n,mask);
            if e<best {best=e;expected=mask;}
            else if e==best {expected=expected&mask;}
            mask=mask+1;
        }
        im_seg_cut(nodes,w,h);
        let actual=0;k=0;
        while k<n {
            if bytes_load32(nodes+k*16+8)<n {actual=actual|(1<<k);}
            k=k+1;
        }
        ft_eq(actual,expected,"minimum-energy cut");
        trial=trial+1;
    }
    syscall(11,nodes,9*20,0,0,0,0);
    syscall(11,data,9*24,0,0,0,0);
    return 0;
}
