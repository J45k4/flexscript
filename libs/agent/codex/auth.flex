// Only an explicitly supplied regular ChatGPT cache. No implicit home
// directory lookup, API key fallback, writes, token refresh or log output.
fn cx_read_cache(fd,p) {
    if syscall(5,fd,p,0,0,0,0)<0 || (load64(p+24)&61440)!=32768 ||
       load64(p+48)<1 || load64(p+48)>65536 {return 0;}
    let n=0;let got=1;
    while got {
        got=syscall(0,fd,p+n,65537-n,0,0,0);
        if got>0 {n=n+got;if n>65536 {return 0;}}
        else if got<0 && got!=-4 {return 0;}
    }
    store8(p+n,0);return n && net_length(p)==n && ws_utf8(p,n);
}
fn codex_from_file(path,mode) {
    if !path {return 0;}
    let fd=syscall(2,path,0x80800,0,0,0,0);if fd<0 {return 0;}
    let p=alloc(65537);let ok=p>0 && cx_read_cache(fd,p);
    syscall(3,fd,0,0,0,0,0);if p<=0 {return 0;}
    let c=0;
    if ok {
        let mark=cx_mark();c=codex_from_auth(cx_parse(p),mode);cx_clear_cache(mark);
    }
    cx_zero(p,65537);syscall(11,p,65537,0,0,0,0);return c;
}
