// Buffered Linux writer. Build a private sibling file, then rename it only
// after every write and the final close succeed. Avoid partially written data
// at the destination on parse, allocation or I/O errors.
import "input.flex";

fn ae_suffix(pool,path,suffix) {
    let n=ax_len(path);let m=ax_len(suffix);if !n || n+m>4095 {return 0;}
    let s=ax_take(pool,n+m+1);if !s {return 0;}
    ax_copy(s,path,n);ax_copy(s+n,suffix,m);return s;
}
// File descriptor, target path, private path, buffered length, logical size,
// failure flag, number scratch, followed by 64 KiB of staging space.
fn ae_open(pool,path) {
    let w=ax_take(pool,65632);let name=ae_suffix(pool,path,".flex-0000000000000000");
    if !w || !name || syscall(318,w+48,8,0,0,0,0)!=8 {return 0;}
    let word=load64(w+48);let i=0;let suffix=name+ax_len(path)+6;
    while i<16 {store8(suffix+i,load8("0123456789abcdef"+(word&15)));word=word>>4;i=i+1;}
    let fd=syscall(2,name,0xa00c1,420,0,0,0);if fd<0 {return 0;}
    ax_xyz(w,fd,path,name);return w;
}
fn ae_error(w) {store64(w+40,1);return 0;}
fn ae_flush(w) {
    if load64(w+40) {return 0;}
    let i=0;let n=load64(w+24);
    while i<n {
        let k=syscall(1,load64(w),w+96+i,n-i,0,0,0);
        if k>0 {i=i+k;}else if k!= -4 {return ae_error(w);}
    }
    store64(w+24,0);return 1;
}
fn ae_close(w,ok) {
    if !w {return 0;}
    ok=ok && ae_flush(w);
    if syscall(3,load64(w),0,0,0,0,0)<0 {ok=0;}
    if ok && syscall(82,load64(w+16),load64(w+8),0,0,0,0)==0 {return 1;}
    syscall(87,load64(w+16),0,0,0,0,0);return 0;
}
fn ae_bytes(w,s,n) {
    if load64(w+40) || n<0 || n>1073741824-load64(w+32) {return ae_error(w);}
    store64(w+32,load64(w+32)+n);
    while n {
        let used=load64(w+24);let take=ax_min(n,65536-used);
        ax_copy(w+96+used,s,take);s=s+take;n=n-take;
        store64(w+24,used+take);
        if used+take==65536 && !ae_flush(w) {return 0;}
    }
    return 1;
}
fn ae_char(w,c) {
    if load64(w+40) || load64(w+32)>=1073741824 {return ae_error(w);}
    let n=load64(w+24);store8(w+96+n,c);store64(w+24,n+1);store64(w+32,load64(w+32)+1);
    if n==65535 {return ae_flush(w);}return 1;
}
fn ae_text(w,s) {return ae_bytes(w,s,ax_len(s));}
fn ae_int(w,x) {
    if x==0x8000000000000000 {return ae_text(w,"-9223372036854775808");}
    if x<0 {ae_char(w,45);x=-x;}
    let p=w+96;
    while x>=10 {p=p-1;store8(p,48+x%10);x=x/10;}
    p=p-1;store8(p,x+48);return ae_bytes(w,p,w+96-p);
}
fn ae_ratio(w,x,d) {
    if d<=0 || d>1073741824 || x==0x8000000000000000 {return ae_error(w);}
    if x<0 {ae_char(w,45);x=-x;}
    ae_int(w,x/d);let rem=x%d;
    if rem {
        ae_char(w,46);let k=0;
        while rem && k<16 {rem=rem*10;ae_char(w,48+rem/d);rem=rem%d;k=k+1;}
    }
    return !load64(w+40);
}
fn ae_list(w,p,count,denom,separator) {
    let k=0;while k<count {if k {ae_text(w,separator);}ae_ratio(w,load64(p+k*8),denom);k=k+1;}
    return !load64(w+40);
}
fn ae_quoted(w,s) {
    ae_char(w,34);let digits="0123456789abcdef";
    if s {
        while load8(s) {
            let c=load8(s);s=s+1;
            if c<32 {
                ae_text(w,"\\u00");ae_char(w,load8(digits+(c>>4)));ae_char(w,load8(digits+(c&15)));
            }else {if c==34 || c==92 {ae_char(w,92);}ae_char(w,c);}
        }
    }
    return ae_char(w,34);
}
fn ae_u32(w,v) {
    let p=w+48;store8(p,v);store8(p+1,v>>8);store8(p+2,v>>16);store8(p+3,v>>24);return ae_bytes(w,p,4);
}
fn ae_rgb(w,m,denom,separator) {
    if load64(m+56) || load64(m+64) || load64(m+72) {return ae_list(w,m+56,3,denom,separator);}
    let c=load64(m+40);ae_ratio(w,c,denom);ae_text(w,separator);ae_ratio(w,c,denom);ae_text(w,separator);
    return ae_ratio(w,c,denom);
}
fn ae_emission(m) {
    return ax_max(load64(m+40),ax_max(load64(m+56),ax_max(load64(m+64),load64(m+72))));
}
fn ae_material_ok(m) {
    let i=0;while i<80 {
        let v=load64(m+i);if v<0 || v>1073741824 || ((i<40 || i==48) && v>4096) {return 0;}i=i+8;
    }
    return load64(m+80)>=0 && load64(m+80)<=2 && load64(m+88)>=0 && load64(m+88)<=1073741824;
}
