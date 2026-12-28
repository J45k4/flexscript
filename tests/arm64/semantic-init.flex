// PID 1 in the offline test image. Compare the output of the exact raw and
// checked ELFs that passed the leaf proofs with 512 interpreter words each.
import "compare.flex";

fn main(argc,argv) {
    guest_pages(argc,argv);
    let expected=alloc(4097);let actual=alloc(4097);let path=alloc(32);let args=alloc(64);
    if expected<=0 || actual<=0 || path<=0 || args<=0 {return stop("allocation");}
    read_vector("/count",args,8);
    let n=load64(args);if n<=0 || n>256 {return stop("count");}
    store8(path,47);let i=0;
    while i<n {
        decimal(path+2,i);store8(path+1,118);read_vector(path,expected,4096);
        store8(path+1,114);check(path,expected,actual,args,0,4096);
        store8(path+1,99);check(path,expected,actual,args,0,4096);
        i=i+1;
    }
    show("ARM64 SEMANTICS PASS ");number(2*n);show("\n");
    finish();return 0;
}
