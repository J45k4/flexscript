// The parent inspects this process's mappings, including anonymous pages,
// using its own copy of the file headers and these kernel-supplied addresses.
import "../../scripts/lib/host.flex";

global probe_state=0x1234567887654321;

fn probe_aux(argc,argv,tag) {
    let p=argv+(argc+1)*8;
    while load64(p) {p=p+8;}
    p=p+8;
    while load64(p) {
        if load64(p)==tag {return load64(p+8);}
        p=p+16;
    }
    return 0;
}

fn probe_literal() {return "ab\0cd";}
fn probe_add(value) {probe_state=probe_state+value;return probe_state;}

// Read the byte in the parent first. Each child then tests a single write
// in its private address space, with core dumps disabled before the store.
// For writable pages, require a changed value and a clean exit.
fn probe_write(p,writable,label) {
    let status=alloc(8);
    h_assert(status>0,"cannot allocate wait status");
    let before=load8(p);
    let child=syscall(57,0,0,0,0,0,0);
    h_assert(child>=0,"cannot fork write probe");
    if !child {
        h_assert(!syscall(157,4,0,0,0,0,0),"cannot disable probe core dumps");
        store8(p,before^1);
        let after=load8(p);
        store8(p,before);
        syscall(60,after!=(before^1),0,0,0,0,0);
        return 0;
    }
    let waited= -4;
    while waited== -4 {waited=syscall(61,child,status,0,0,0,0);}
    h_assert(waited==child && load8(p)==before,"write probe did not exit cleanly");
    if writable {h_assert(!load64(status),label);}
    else {h_assert((load64(status)&127)==11,label);} // SIGSEGV
    return 0;
}

fn probe_writes(argc,argv) {
    let phdr=probe_aux(argc,argv,3);
    let count=probe_aux(argc,argv,5);
    h_assert(phdr>64 && (count==4 || count==8),"missing program headers");
    let dynamic=count==8;
    let data=phdr+(2+dynamic*2)*56;
    let base=phdr-64;
    let rw=base+load64(data+16);
    let guard=rw+load64(data+40)-4096;
    probe_write(base,0,"header write did not fault");
    probe_write(base+4096,0,"text write did not fault");
    probe_write(guard,0,"stack guard write did not fault");
    if dynamic {
        probe_write(rw,0,"dynamic tag write did not fault");
        probe_write(rw+256,0,"GOT write did not fault");
        probe_write(rw+4095,0,"last RELRO byte write did not fault");
    }
    probe_write(rw+dynamic*4096,1,"first data byte is not writable");
    probe_write(probe_literal(),1,"literal is not writable");
    probe_write(argv,1,"stack is not writable");
    let heap=alloc(4096);
    h_assert(heap>0,"heap allocation failed");
    probe_write(heap,1,"heap is not writable");
    h_print(1,"writes passed\n");
    return 0;
}

fn probe(argc,argv) {
    if argc==2 && h_equal(load64(argv+8),"--writes") {return probe_writes(argc,argv);}
    h_assert(probe_state==0x1234567887654321,"incorrect global initializer");
    probe_add(argc);
    h_assert(probe_add(7)==0x1234567887654328+argc && probe_state==0x1234567887654328+argc,"global write lost");
    let a=probe_literal();
    let b="ab\0cd";
    h_assert(a!=b && h_bytes(a,b,6) && !load8(a+2) && !load8(a+5),"literal site identity or binary content");
    store8(a+3,90);
    store8(b,75);
    h_assert(probe_literal()==a && h_bytes(probe_literal(),"ab\0Zd",6) && h_bytes(b,"Kb\0cd",6),"literal write lost or aliased");

    // Nine little-endian words, then the complete /proc/self/maps snapshot.
    // Use an alloc() mapping for the report so its address tests the heap.
    let heap=alloc(4096);
    h_assert(heap>0,"alloc failed");
    store64(heap,probe_aux(argc,argv,3));     // AT_PHDR
    store64(heap+8,probe_aux(argc,argv,4));   // AT_PHENT
    store64(heap+16,probe_aux(argc,argv,5));  // AT_PHNUM
    store64(heap+24,probe_aux(argc,argv,7));  // AT_BASE (interpreter)
    store64(heap+32,probe_aux(argc,argv,9));  // AT_ENTRY
    store64(heap+40,argv);
    store64(heap+48,heap);
    store64(heap+56,a);
    store64(heap+64,b);
    h_assert(h_write(1,heap,72)==72,"report write failed");
    if argc==2 {
        h_assert(h_equal(load64(argv+8),"--maps"),"incorrect argv");
        let maps=h_read("/proc/self/maps");
        h_assert(h_write(1,maps,h_file_size)==h_file_size,"maps write failed");
    }
    return 0;
}
