import "../wire.flex";

// Reject invalid lengths even when a naive at+n would wrap.
ensures result==(at>=0 && n>=0 && at<=limit && n<=limit-at);
ensures !result || (at+n>=at && at+n<=limit);
fn sw_prove_fits(at,n,limit) {return sw_fits(at,n,limit);}

requires writable_bytes(c,32);
requires load64(c)>0 && load64(c+8)>=0 && load64(c+8)<=0x7fffffffffffffff-load64(c);
reads bytes(c,32);
modifies bytes(c+16,16);
ensures (result!=0)==(old(load64(c+16))>=0 && old(load64(c+16))<=load64(c+8)
    && n>=0 && n<=load64(c+8)-old(load64(c+16)));
ensures result || (load64(c+16)== -1 && load64(c+24)==0);
ensures !result || (result==load64(c)+old(load64(c+16)));
ensures !result || load64(c+16)==old(load64(c+16))+n;
fn sw_prove_take(c,n) {return sw_take(c,n);}

requires writable_bytes(4096,32) && writable_bytes(8192,4);
requires x>=0 && x<=0xffffffff;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32),bytes(8192,4);
ensures result==x && load64(4112)==4;
fn sw_prove_word(x) {
    sw_begin(4096,8192,4);
    let ok=sw_word(4096,x);assert ok;
    sw_begin(4096,8192,4);
    return sw_get32(4096);
}

// Symbolic four-byte header. The field body need not be readable merely
// to validate its bounds. A declared length past the buffer must never expose a pointer.
requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires remaining>=0 && remaining<=262140;
requires ((load8(8192)<<24)|(load8(8193)<<16)|(load8(8194)<<8)|load8(8195))<=remaining;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures result==8196;
ensures load64(4112)==load64(4120)+4;
ensures load64(4112)<=remaining+4;
ensures load64(4120)==((load8(8192)<<24)|(load8(8193)<<16)|(load8(8194)<<8)|load8(8195));
fn sw_prove_field(remaining) {return sw_field(sw_begin(4096,8192,remaining+4));}

requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires remaining>=0 && remaining<=262140;
requires ((load8(8192)<<24)|(load8(8193)<<16)|(load8(8194)<<8)|load8(8195))>remaining;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures !result && load64(4112)== -1 && load64(4120)==0;
fn sw_prove_long_field(remaining) {return sw_field(sw_begin(4096,8192,remaining+4));}

// No header bytes need to be readable if fewer than four remain.
requires writable_bytes(4096,32);
requires n>=0 && n<4;
reads bytes(4096,32);
modifies bytes(4096,32);
ensures !result && load64(4112)== -1 && load64(4120)==0;
fn sw_prove_short_field(n) {return sw_field(sw_begin(4096,8192,n));}
