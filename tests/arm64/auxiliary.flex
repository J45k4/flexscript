// Linux initial process stack, accessible only to the raw ARM64 probes.
fn pie_aux(argc,argv,tag) {
    let p=argv+(argc+1)*8;
    while load64(p) {p=p+8;}
    p=p+8;
    while load64(p) {
        if load64(p)==tag {return load64(p+8);}
        p=p+16;
    }
    return 0;
}
