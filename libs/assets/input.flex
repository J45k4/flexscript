// Length-delimited input. No file may change the process directory or cause
// network access. Dependencies are opened one component at a time under the
// input's directory, without following symbolic links.
import "core.flex";
import "../unicode/utf8.flex";
import "../../lib/platform/host.flex";

fn ax_digit(c) {return c>=48 && c<=57;}
fn ax_hex(c) {
    if ax_digit(c) {return c-48;}
    c=c|32;if c>=97 && c<=102 {return c-87;}return -1;
}
fn ax_starts(s,prefix) {
    let i=0;while load8(prefix+i) {if load8(s+i)!=load8(prefix+i) {return 0;}i=i+1;}return 1;
}
fn ax_ext(path,lower) {
    let n=ax_len(path);let k=ax_len(lower);if k>n {return 0;}
    let i=0;while i<k {
        let c=load8(path+n-k+i);if c>=65 && c<=90 {c=c+32;}
        if c!=load8(lower+i) {return 0;}i=i+1;
    }
    return 1;
}
fn ax_text(p,n) {
    let i=0;while i<n {
        let c=load8(p+i);if !c {return 0;}
        if c<128 {i=i+1;}else {
            let code=unicode_utf8_read(p,n,i);if code<0 {return 0;}i=i+(code&7);
        }
    }
    return 1;
}

// Parse a complete decimal token, retaining 18 significant digits. JSON uses
// the stricter grammar. OBJ also permits +1, .2 and 3. Reject non-finite data.
fn ax_decimal(s,end,json) {
    if s>=end || end-s>256 {return f64_nan();}
    let negative=load8(s)==45;if negative || (!json && load8(s)==43) {s=s+1;}
    if s>=end {return f64_nan();}
    if json && load8(s)==48 && s+1<end && ax_digit(load8(s+1)) {return f64_nan();}
    let digits=0;let sig=0;let power=0;let point=0;let frac=0;
    while s<end && (ax_digit(load8(s)) || load8(s)==46) {
        let c=load8(s);s=s+1;
        if c==46 {
            if point || (json && !digits) {return f64_nan();}point=1;
        }else {
            digits=digits+1;frac=frac+point;
            if sig<100000000000000000 {sig=sig*10+c-48;}else {power=power+1;}
        }
    }
    if !digits || (json && point && !frac) {return f64_nan();}
    power=power-frac;
    if s<end && (load8(s)|32)==101 {
        s=s+1;let minus=0;
        if s<end && (load8(s)==43 || load8(s)==45) {minus=load8(s)==45;s=s+1;}
        if s>=end || !ax_digit(load8(s)) {return f64_nan();}
        let e=0;
        while s<end && ax_digit(load8(s)) {e=ax_min(1000,e*10+load8(s)-48);s=s+1;}
        if minus {power=power-e;}else {power=power+e;}
    }
    if s!=end {return f64_nan();}
    if !sig {return 0;}
    if power>308 {return f64_nan();}
    if power< -343 {return 0;}
    if negative {sig=-sig;}
    let result=f64_from_i64(sig);let scale=0x4024000000000000;
    let e=ax_abs(power);
    while e {
        if e&1 {
            if power<0 {result=f64_div(result,scale);}else {result=f64_mul(result,scale);}
        }
        e=e>>1;if e {scale=f64_mul(scale,scale);}
    }
    if !f64_is_finite(result) {return f64_nan();}return result;
}
fn ax_q16(value) {
    if !f64_is_finite(value) {return 0x7fffffffffffffff;}
    return f64_to_i64_round(f64_mul(value,0x40f0000000000000));
}
fn ax_q12(value) {
    if !f64_is_finite(value) {return 0x7fffffffffffffff;}
    return f64_to_i64_round(f64_mul(value,0x40b0000000000000));
}
fn ax_word32(p) {return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);}
fn ax_close(fd) {if fd>=0 {syscall(3,fd,0,0,0,0,0);}return 0;}
fn ax_read_fd(pool,fd) {
    if fd<0 {return ax_error(pool,"Cannot open asset file");}
    let stat=ax_take(pool,144);
    if !stat || syscall(5,fd,stat,0,0,0,0)<0 || (ax_word32(stat+24)&0xf000)!=0x8000 {
        ax_close(fd);return ax_error(pool,"Expected regular asset file");
    }
    let size=load64(stat+48);
    if size<1 || size>134217728 {ax_close(fd);return ax_error(pool,"Empty or oversized asset file");}
    let data=ax_take(pool,size+17);if !data {return ax_close(fd);}
    store64(data,data+16);store64(data+8,size);
    let at=0;while at<size {
        let n=syscall(0,fd,data+16+at,size-at,0,0,0);
        if n>0 {at=at+n;}else if n!= -4 {ax_close(fd);return ax_error(pool,"Short asset file read");}
    }
    ax_close(fd);return data;
}
fn ax_read(pool,path) {
    if !path || !load8(path) || ax_len(path)>4095 {return ax_error(pool,"Invalid asset path");}
    return ax_read_fd(pool,syscall(2,path,0x80900,0,0,0,0));
}
fn ax_relative(pool,path,name,uri) {
    if !name || !load8(name) || ax_len(name)>4095 {return ax_error(pool,"Invalid dependency name");}
    let s=ax_take(pool,ax_len(name)+1);if !s {return 0;}
    let i=0;let n=0;while load8(name+i) {
        let c=load8(name+i);i=i+1;
        if uri && c==37 {
            let a=ax_hex(load8(name+i));if a<0 {return ax_error(pool,"Invalid percent escape");}
            let b=ax_hex(load8(name+i+1));if b<0 {return ax_error(pool,"Invalid percent escape");}
            c=a*16+b;i=i+2;
        }else if uri && (c==63 || c==35) {return ax_error(pool,"URI query or fragment unsupported");}
        if c<32 || c==127 || c==92 || c==58 {return ax_error(pool,"Unsafe dependency path");}
        store8(s+n,c);n=n+1;
    }
    if load8(s)==47 {return ax_error(pool,"Absolute dependency path");}
    // Only the caller's model path may use native Windows separators.
    // Untrusted dependency names above keep the same slash-only grammar.
    let win=platform_windows();let len=ax_len(path);
    while len>0 && load8(path+len-1)!=47 && (!win || load8(path+len-1)!=92) {len=len-1;}
    let dir=".";if len {dir=ax_slice(pool,path,len);if !dir {return 0;}}
    let fd=syscall(2,dir,0x90000,0,0,0,0);
    if fd<0 {return ax_error(pool,"Cannot open asset directory");}
    let start=s;i=0;
    while i<=n {
        if i==n || load8(s+i)==47 {
            store8(s+i,0);
            if !load8(start) || ax_same(start,"..") {
                ax_close(fd);return ax_error(pool,"Unsafe dependency component");
            }
            let flags=0xb0000;if i==n {flags=0xa0900;}
            let next=syscall(257,fd,start,flags,0,0,0);ax_close(fd);fd=next;
            if fd<0 {return ax_error(pool,"Missing or unsafe dependency");}
            start=s+i+1;
        }
        i=i+1;
    }
    return ax_read_fd(pool,fd);
}
fn ax_base_digit(c) {
    if c>=65 && c<=90 {return c-65;}
    if c>=97 && c<=122 {return c-71;}
    if ax_digit(c) {return c+4;}
    if c==43 {return 62;}if c==47 {return 63;}return -1;
}
// Canonical padded base64. The decoded length is checked before allocation.
fn ax_data_uri(pool,s,expect) {
    if !ax_starts(s,"data:") {return 0;}
    let i=5;while i<96 && load8(s+i) && load8(s+i)!=59 {i=i+1;}
    if !ax_starts(s+i,";base64,") {return ax_error(pool,"Unsupported data URI");}
    let mime=ax_slice(pool,s+5,i-5);if !mime {return 0;}
    s=s+i+8;let n=ax_len(s);
    if n<4 || (n&3) || n>178956972 {return ax_error(pool,"Invalid base64 length");}
    let size=n/4*3-(load8(s+n-1)==61)-(load8(s+n-2)==61);
    if expect>=0 && size!=expect {return ax_error(pool,"Embedded buffer length mismatch");}
    let blob=ax_take(pool,24+size);if !blob {return 0;}
    let d=blob+24;store64(blob,d);store64(blob+8,size);store64(blob+16,mime);
    i=0;let written=0;
    while i<n {
        let a=ax_base_digit(load8(s+i));let b=ax_base_digit(load8(s+i+1));
        let c=ax_base_digit(load8(s+i+2));let e=ax_base_digit(load8(s+i+3));
        if i+4==n && load8(s+i+3)==61 {
            e=0;
            if load8(s+i+2)==61 {if b&15 {return 0;}c=0;}else if c&3 {return 0;}
        }
        if a<0 || b<0 || c<0 || e<0 {return ax_error(pool,"Invalid base64 data");}
        store8(d+written,(a<<2)|(b>>4));
        if written+1<size {store8(d+written+1,(b<<4)|(c>>2));}
        if written+2<size {store8(d+written+2,(c<<6)|e);}
        i=i+4;written=written+3;
    }
    return blob;
}
