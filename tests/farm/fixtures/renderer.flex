// A tiny independent, headless RGB renderer. Pixel 0 stores the requested
// timestamp and sample count. Pixel 1 distinguishes a late worker in tests.
import "../../../scripts/lib/host.flex";

fn put32(p,x) {
    store8(p,x>>24);store8(p+1,x>>16);store8(p+2,x>>8);store8(p+3,x);return 0;
}
fn chunk_crc(p,n) {
    let c=0xffffffff;let i=0;
    while i<n {
        c=c^load8(p+i);let b=0;
        while b<8 {
            let bit=c&1;c=c>>1;
            if bit {c=c^0xedb88320;}
            b=b+1;
        }
        i=i+1;
    }
    return c^0xffffffff;
}
fn fixture_png(ms,samples,mode) {
    let header="89504e470d0a1a0a0000000d494844520000000200000001080200000000000000";
    let pixels="00000012494441547801010700f8ff000000000908070000000000000000";
    let p=h_unhex(h_cat3(header,pixels,"0000000049454e44ae426082"));
    store8(p+49,ms);store8(p+50,ms>>8);store8(p+51,samples);
    if h_equal(mode,"late") {store8(p+52,60);}
    if h_equal(mode,"wrong-size") {store8(p+19,3);}
    if h_equal(mode,"bad-depth") {store8(p+24,3);}
    let a=1;let b=0;let i=48;
    while i<55 {a=(a+load8(p+i))%65521;b=(b+a)%65521;i=i+1;}
    put32(p+55,(b<<16)|a);put32(p+29,chunk_crc(p+12,17));put32(p+59,chunk_crc(p+37,22));
    if h_equal(mode,"bad-crc") {store8(p+60,load8(p+60)^1);}
    return p;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==11 && h_equal(load64(argv+8),"--time") && h_equal(load64(argv+24),"--width") &&
        h_equal(load64(argv+40),"--height") && h_equal(load64(argv+56),"--samples") &&
        h_equal(load64(argv+72),"--capture"),"unexpected renderer arguments");
    let ms=h_number(load64(argv+16));let samples=h_number(load64(argv+64));
    h_assert(h_equal(load64(argv+32),"2") && h_equal(load64(argv+48),"1") && samples==7,"wrong render settings");
    let output=load64(argv+80);let mode=h_getenv("FARM_FIXTURE_MODE");
    let gate=h_getenv("FARM_FIXTURE_GATE");
    if gate {
        h_save(h_cat(output,".started"),h_int(syscall(39,0,0,0,0,0,0)));
        let until=net_now()+10000;
        while !h_exists(gate) && net_now()<until {h_sleep(5);}
        if !h_exists(gate) {return 79;}
    }
    if h_has(output,".1.png") {
        if h_equal(mode,"exit-first") {h_save(output,"truncated");return 31;}
        if h_equal(mode,"timeout-first") {h_sleep(10000);}
        if h_equal(mode,"signal-first") {syscall(62,syscall(39,0,0,0,0,0,0),9,0,0,0,0);}
    }
    if h_equal(mode,"empty") {return 0;}
    let n=75;if h_equal(mode,"truncated") {n=62;}
    h_save_bytes(output,fixture_png(ms,samples,mode),n,384);
    return 0;
}
