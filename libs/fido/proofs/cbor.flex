import "../cbor.flex";

ensures result==(at>=0 && at<=cap && n>=0 && n<=cap-at);
ensures !result || (at+n>=at && at+n<=cap);
fn fc_prove_fits(at,n,cap) {return fc_fits(at,n,cap);}

requires writable_bytes(w,24);
requires load64(w)>0 && load64(w+8)>=0 && load64(w+8)<=0x7fffffffffffffff-load64(w);
reads bytes(w,24);
modifies bytes(w+16,8);
ensures (result!=0)==(old(load64(w+16))>=0 && old(load64(w+16))<=load64(w+8)
    && n>=0 && n<=load64(w+8)-old(load64(w+16)));
ensures !result || (result==load64(w)+old(load64(w+16)) && load64(w+16)==old(load64(w+16))+n);
ensures result || load64(w+16)== -1;
fn fc_prove_take(w,n) {return fc_take(w,n);}

ensures (result==0)==(n<0);
ensures (result==1)==(n>=0 && n<24);
ensures (result==2)==(n>=24 && n<=255);
ensures (result==3)==(n>=256 && n<=65535);
ensures (result==5)==(n>=65536 && n<=0xffffffff);
ensures (result==9)==(n>0xffffffff);
fn fc_prove_width(n) {return fc_width(n);}

// Split by the five argument widths so each proof has a fixed wire layout.
requires (x>=0 && x<=23) || (x>= -24 && x<= -1);
requires writable_bytes(4096,24) && writable_bytes(8192,9);
reads bytes(4096,24),bytes(8192,9);
modifies bytes(4096,24),bytes(8192,9);
ensures result==x;
ensures (load8(8192)>>5)==(x<0);
ensures load64(4112)==1;
fn fc_prove_integer1(x) {
    let w=fc_writer(4096,8192,9);
    let ok=fc_int(w,x);assert ok;
    return fc_num(8192,8192+1,x^1);
}

requires (x>=24 && x<=255) || (x>= -256 && x<= -25);
requires writable_bytes(4096,24) && writable_bytes(8192,9);
reads bytes(4096,24),bytes(8192,9);
modifies bytes(4096,24),bytes(8192,9);
ensures result==x;
ensures (load8(8192)>>5)==(x<0);
ensures load64(4112)==2;
fn fc_prove_integer2(x) {
    let w=fc_writer(4096,8192,9);
    let ok=fc_int(w,x);assert ok;
    return fc_num(8192,8192+2,x^1);
}

requires (x>=256 && x<=65535) || (x>= -65536 && x<= -257);
requires writable_bytes(4096,24) && writable_bytes(8192,9);
reads bytes(4096,24),bytes(8192,9);
modifies bytes(4096,24),bytes(8192,9);
ensures result==x;
ensures (load8(8192)>>5)==(x<0);
ensures load64(4112)==3;
fn fc_prove_integer3(x) {
    let w=fc_writer(4096,8192,9);
    let ok=fc_int(w,x);assert ok;
    return fc_num(8192,8192+3,x^1);
}

requires (x>=65536 && x<=4294967295);
requires writable_bytes(4096,24) && writable_bytes(8192,9);
reads bytes(4096,24),bytes(8192,9);
modifies bytes(4096,24),bytes(8192,9);
ensures result==x;
ensures (load8(8192)>>5)==(x<0);
ensures load64(4112)==5;
fn fc_prove_integer5(x) {
    let w=fc_writer(4096,8192,9);
    let ok=fc_int(w,x);assert ok;
    return fc_num(8192,8192+5,x^1);
}

requires (x>= -4294967296 && x<= -65537);
requires writable_bytes(4096,24) && writable_bytes(8192,9);
reads bytes(4096,24),bytes(8192,9);
modifies bytes(4096,24),bytes(8192,9);
ensures result==(x^ -1);
ensures load8(8192)==58;
ensures load64(4112)==5;
fn fc_prove_negative5(x) {
    let w=fc_writer(4096,8192,9);
    let ok=fc_int(w,x);assert ok;
    return cr_load32be(8193);
}

requires readable_bytes(8192,5);
requires load8(8192)==58;
reads bytes(8192,5);
ensures result==1;
fn fc_prove_decode_negative5() {
    let word=cr_load32be(8193);
    let n=fc_num(8192,8197,0);
    if word<=65535 {return n==0;}
    return n==(word^ -1);
}

// At the largest width, check the exact encoder and decoder on either
// side of a common nine-byte wire representation.
requires x>0xffffffff;
requires writable_bytes(4096,24) && writable_bytes(8192,9);
reads bytes(4096,24),bytes(8192,9);
modifies bytes(4096,24),bytes(8192,9);
ensures result==x && load8(8192)==27 && load64(4112)==9;
fn fc_prove_integer9(x) {
    let w=fc_writer(4096,8192,9);
    let ok=fc_int(w,x);assert ok;
    return cr_load64be(8193);
}

requires x< -4294967296;
requires writable_bytes(4096,24) && writable_bytes(8192,9);
reads bytes(4096,24),bytes(8192,9);
modifies bytes(4096,24),bytes(8192,9);
ensures result==(x^ -1) && load8(8192)==59 && load64(4112)==9;
fn fc_prove_negative9(x) {
    let w=fc_writer(4096,8192,9);
    let ok=fc_int(w,x);assert ok;
    return cr_load64be(8193);
}

requires readable_bytes(8192,9);
requires load8(8192)==27 || load8(8192)==59;
reads bytes(8192,9);
ensures result==1;
fn fc_prove_decode9() {
    let word=cr_load64be(8193);
    let n=fc_num(8192,8201,0);
    if word<=0xffffffff {return n==0;}
    if load8(8192)==27 {return n==word;}
    return n==(word^ -1);
}

// A header, even if truncated, never exposes memory past its span.
requires n>=0 && n<=65535 && readable_bytes(8192,n);
reads bytes(8192,n);
ensures !result || (result>8192 && result<=8192+n && (load8(8192)>>5)==2);
fn fc_prove_bytes(n) {return fc_data(8192,8192+n,2);}
