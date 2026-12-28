// Offline adapter for trust.py. Print a little-endian uint64 length and
// the exact bytes for each entry. Status 1 with no output means rejection.
import "../../libs/tls/trust.flex";

fn ttf_write(p,n) {
    while n {
        let k=syscall(1,1,p,n,0,0,0);
        if k>0 && k<=n {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn ttf_emit(t) {
    if !t {return 1;}
    let word=cr_alloc(8);let i=0;
    let ok=word && tls_trust_count(t)>0;
    while ok && i<tls_trust_count(t) {
        let p=tls_trust_data(t,i);let n=tls_trust_size(t,i);
        store64(word,n);
        ok=p && n>0 && ttf_write(word,8) && ttf_write(p,n);
        i=i+1;
    }
    cr_free(word,8);
    tls_trust_free(t);
    if !ok {return 2;}
    return 0;
}

// The driver supplies short, exact and overlong streams independently
// of fstat. Only the exact four bytes followed by EOF may succeed.
fn ttf_probe() {
    let p=cr_alloc(7);
    if !p {return 7;}
    cr_fill(p,165,7);
    let ok=tt_read(0,p+1,4);
    let guards=load8(p)==165 && load8(p+6)==165;
    if ok {guards=guards && crypto_equal(p+1,"abcd",4) && load8(p+5)==165;}
    cr_free(p,7);
    if !guards {return 8;}
    return !ok;
}

// Each successful load must still fit after all preceding successes and
// failures. The harness limits the available descriptors and address space.
fn ttf_repeat(good,bad) {
    let i=0;
    while i<24 {
        let t=tls_trust_file(bad);
        if t {tls_trust_free(t);return 3;}
        t=tls_trust_file(good);
        if !t {return 4;}
        tls_trust_free(t);
        i=i+1;
    }
    return 0;
}
fn main(argc,argv) {
    if argc==1 {return ttf_emit(tls_trust_system());}
    let path=load64(argv+8);
    if argc==2 && load8(path)==45 && !load8(path+1) {return ttf_probe();}
    if argc==2 {return ttf_emit(tls_trust_file(path));}
    let mode=load8(load64(argv+16));
    if argc==3 && mode==48 {
        if syscall(3,0,0,0,0,0,0) {return 5;}
        return ttf_emit(tls_trust_file(path));
    }
    if argc==3 && mode==104 {
        let fd=tt_open(-100,path);
        if fd<0 {return 1;}
        return ttf_emit(tt_load(fd,2));
    }
    if argc==4 && mode==114 {return ttf_repeat(path,load64(argv+24));}
    return 6;
}
