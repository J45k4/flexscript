import "../compress.flex";

// Each input and output ends immediately before an inaccessible page.
// The optional stdin/stdout modes also use those exact packet bounds.
fn szt_pages(w,mode) {
    let i=0;
    while i<3 {
        if syscall(10,w+266240+270336*i,4096,mode,0,0,0) {return 0;}
        i=i+1;
    }
    return 1;
}
fn szt_vector(z,w,hex,expected,n) {
    let k=sw_len(hex)/2;let p=w+266240-k;let out=w+536576-n;
    if crypto_unhex(hex,2*k,p,k)!=k || sz_decode(z,p,k,out,n)!=n {return 0;}
    return crypto_equal(out,expected,n);
}
// One Python zlib.compressobj(6), each payload followed by Z_PARTIAL_FLUSH.
// Includes a repeated packet encoded with a distance into its predecessor,
// a dynamic block, an overlapping match and changes in bit alignment.
fn szt_vectors(z,w) {
    if !szt_vector(z,w,"789c4a0408","a",1)
        || !szt_vector(z,w,"a08cd49c9c7c8000","hello",5)
        || !szt_vector(z,w,"02130001","hello",5) {return 10;}
    let p=w+540672;let i=0;
    while i<15000 {cr_copy(p+i,"hello",5);i=i+5;}
    if !szt_vector(z,w,"d88963010000008041fed65318401d49922449922449922449922449922449922449922449a704",p,15000) {return 11;}
    cr_fill(p,0,1024);
    if !szt_vector(z,w,"10c3281805a360c4028000",p,1024)
        || !szt_vector(z,w,"2acf2fca490108","world",5) {return 12;}
    if sz_encode(z,p,5,p+32,128)!= -1 {return 13;}
    return 0;
}
fn szt_round(tx,rx,w,n,limit) {
    let p=w+266240-n;let out=w+536576-limit;let raw=w+806912-n;
    let count=sz_encode(tx,p,n,out,limit);
    if count<=0 || count>limit || sz_decode(rx,out,count,raw,n)!=n {return 0;}
    if !crypto_equal(p,raw,n) {return 0;}
    return count;
}
fn szt_packets(tx,rx,w) {
    let p=w+4096;let i=0;
    while i<262144 {store8(p+i,i);i=i+1;}
    if !szt_round(tx,rx,w,262144,4096) {return 20;}
    if sz_decode(tx,p,1,p+16,16)!= -1 {return 21;}
    i=1;
    while i<512 {
        if !szt_round(tx,rx,w,i,1024) {return 22;}
        i=i+1;
    }
    // Two stored blocks, followed by incompressible bytes that become a
    // strong match only when the previous packet's history is retained.
    let seed=123;i=0;
    while i<65536 {
        seed=1664525*seed+1013904223;store8(w+200704+i,seed>>24);i=i+1;
    }
    if szt_round(tx,rx,w,65536,65551)!=65551 {return 23;}
    if !szt_round(tx,rx,w,16384,1024) {return 24;}
    return 0;
}
fn szt_errors(w) {
    let z=sz_new();if !z {return 30;}
    let p=w+266200;let out=w+536544;
    if sz_encode(0,p,1,out,16)!= -1 || sz_encode(z,p,0,out,16)!= -1
        || sz_encode(z,p,262145,out,16)!= -1 || sz_decode(z,p,1,out,262145)!= -1
        || sz_decode(z,p,1,out,0)!= -1 || sz_decode(z,p,2,p+1,1)!= -1
        || sz_encode(z,z,1,out,16)!= -1 || sz_decode(z,p,1,z,16)!= -1
        || sz_decode(z,0,1,out,16)!= -1 || sz_encode(z,p,1,0,16)!= -1 {return 31;}
    if sz_encode(z,p,10,out+31,1)!= -1 || sz_encode(z,p,1,out,32)!= -1 {return 32;}
    sz_free(z);z=sz_new();if !z {return 33;}
    if !szt_vector(z,w,"789c4a0408","a",1) {return 34;}
    // A nonzero continuation bit invalidates the previous empty block.
    if crypto_unhex("a18cd49c9c7c8000",16,p,8)!=8 || sz_decode(z,p,8,out,5)!= -1
        || sz_decode(z,p,8,out,5)!= -1 {return 35;}
    sz_free(z);z=sz_new();if !z {return 36;}
    if crypto_unhex("789c4a0408",10,p,5)!=5 || sz_decode(z,p,4,out+31,1)!= -1
        || sz_decode(z,p,5,out+31,1)!= -1 {return 37;}
    sz_free(z);return 0;
}
fn szt_native(w) {
    let tx=sz_new();let rx=sz_new();if !tx || !rx {return 1;}
    let rc=szt_vectors(rx,w);
    sz_free(rx);rx=sz_new();if !rx {return 2;}
    if !rc {rc=szt_packets(tx,rx,w);}
    sz_free(tx);sz_free(rx);
    if !rc {rc=szt_errors(w);}
    return rc;
}

fn szt_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 && k<=n {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
// Python peer protocol: two big-endian uint32s (length and capacity),
// followed by the packet. (0,1) resets and (0,0) ends. Each result is
// a signed big-endian count, then the payload on success.
fn szt_peer(w,encode) {
    let z=sz_new();
    while z {
        if !szt_io(0,w,8) {return 40;}
        let n=cr_load32be(w);let cap=cr_load32be(w+4);
        if !n {
            sz_free(z);if !cap {return 0;}
            z=sz_new();
        }else {
            if n>262144 || !cap || cap>262144 {return 41;}
            let p=w+266240-n;let out=w+536576-cap;
            if !szt_io(0,p,n) {return 42;}
            let count=0;
            if encode {count=sz_encode(z,p,n,out,cap);}
            else {count=sz_decode(z,p,n,out,cap);}
            if !count || count< -1 || count>cap {return 43;}
            cr_store32be(w,count);
            if !szt_io(1,w,4) || (count>0 && !szt_io(1,out,count)) {return 44;}
        }
    }
    return 45;
}
fn main(argc,argv) {
    let w=cr_alloc(811008);
    if !w || !szt_pages(w,0) {return 50;}
    let code=51;
    if argc==1 {code=szt_native(w);}
    if argc==2 {
        let arg=load64(argv+8);
        if sw_eq(arg,sw_len(arg),"encode") {code=szt_peer(w,1);}
        if sw_eq(arg,sw_len(arg),"decode") {code=szt_peer(w,0);}
    }
    if !szt_pages(w,3) {return 52;}
    cr_free(w,811008);
    return code;
}
