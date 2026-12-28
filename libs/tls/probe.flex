// Look only as far as the cipher suite in the first ServerHello. In these
// profiles the TLS 1.2 and 1.3 suite sets are disjoint. This selects a
// parser, never an authenticated protocol. Replay the exact bytes (including
// the record headers) once to that parser for all checks and the transcript.
import "hello.flex";

// Wire length, header fill, body left, message length, seen CCS, current CCS,
// 73-byte handshake prefix at +48, raw bytes at +128. In the worst case
// each handshake byte has a 5-byte record header. Allow one 6-byte
// compatibility ChangeCipherSpec before ServerHello as well.
fn nt_probe_limit() {return 6*73+6;}
fn nt_probe_size() {return 128+nt_probe_limit();}
fn nt_probe_wire(p) {return p+128;}
fn nt_probe_msg(p) {return p+48;}
fn nt_probe_header(type,version,n,seen,have) {
    if version!=0x0303 {return 0;}
    if type==20 {return !seen && !have && n==1;}
    return type==22 && n>=1 && n<=16384;
}
fn nt_prefix_need(length,sid) {
    if sid<0 || sid>32 || length<40+sid || length>40+sid+65535 {return -1;}
    return 41+sid;
}
// Returns zero while incomplete, -1 if invalid, otherwise the suite code.
fn nt_prefix_suite(m,n) {
    if n<1 || n>73 || load8(m)!=2 {return -1;}
    if n<6 {return 0;}
    if ct13_u16(m+4)!=0x0303 {return -1;}
    if n<39 {return 0;}
    let need=nt_prefix_need(ct13_u24(m+1),load8(m+38));
    if need<0 || n>need {return -1;}
    if n<need {return 0;}
    let code=ct13_u16(m+n-2);
    if !code {return -1;}
    return code;
}
fn nt_probe_byte(p,c) {
    let count=load64(p);
    if count<0 || count>=nt_probe_limit() {return -1;}
    let at=nt_probe_wire(p)+count;
    store8(at,c);
    store64(p,count+1);
    let left=load64(p+16);
    let have=load64(p+24);
    if !left {
        let header=load64(p+8)+1;
        if header<5 {store64(p+8,header);return 0;}
        let type=load8(at-4);
        let size=ct13_u16(at-1);
        if !nt_probe_header(type,ct13_u16(at-3),size,load64(p+32),have) {return -1;}
        store64(p+8,0);
        store64(p+16,size);
        store64(p+40,type==20);
        return 0;
    }
    store64(p+16,left-1);
    if load64(p+40) {
        if c!=1 {return -1;}
        store64(p+32,1);
        return 0;
    }
    if have<0 || have>=73 {return -1;}
    let m=nt_probe_msg(p);
    store8(m+have,c);
    store64(p+24,have+1);
    return nt_prefix_suite(m,have+1);
}
