// PID 1 checks both versions against the expected status and stdout
// packed by ak_example. No child sees a host file or a network device.
import "compare.flex";

fn main(argc,argv) {
    guest_pages(argc,argv);
    let record=alloc(513);let actual=alloc(4097);let path=alloc(32);let args=alloc(64);
    if record<=0 || actual<=0 || path<=0 || args<=0 {return stop("allocation");}
    read_vector("/count",record,8);
    let n=load64(record);if n<=0 || n>256 {return stop("count");}
    store8(path,47);let i=0;
    while i<n {
        decimal(path+2,i);store8(path+1,118);read_vector(path,record,512);
        let size=load64(record+16);let count=load64(record+24);
        if size<0 || size>224 || count<0 || count>4 {return stop("example record");}
        let j=0;
        while j<count {
            let s=record+256+j*64;
            if load8(s+63) {return stop("argument terminator");}
            store64(args+8+j*8,s);j=j+1;
        }
        store64(args+8+j*8,0);
        store8(path+1,99);check(path,record+32,actual,args,load64(record+8),size);
        // The checked file example ran before the raw process creates its file.
        if load64(record+8)==90 && syscall(56,-100,"/tmp/file.txt",0,0,0,0)!= -2 {
            return stop("ungranted file creation");
        }
        store8(path+1,114);check(path,record+32,actual,args,load64(record),size);
        i=i+1;
    }
    show("ARM64 EXAMPLES PASS ");number(2*n);show("\n");finish();return 0;
}
