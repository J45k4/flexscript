import "thread.flex";
fn worker(p,b,c,d,e,f) {
    if b || c || d || e || f {return 1;}
    let i=0;
    while i<25000 {atomic_fetch_add64(p,3);atomic_fetch_add32(p+8,1);i=i+1;}
    return 0x8123456789abcdef;
}
fn main() {
    if !thread_supported() {return 1;}
    let p=alloc(24);
    if atomic_exchange64(p,42) || atomic_exchange32(p+8,-1) {return 2;}
    if atomic_compare_exchange64(p,7,11)!=42 || atomic_load64(p)!=42 {return 3;}
    if atomic_compare_exchange32(p+8,-1,5)!=4294967295 || atomic_load32(p+8)!=5 {return 4;}
    if atomic_compare_exchange64(p,42,99)!=42 || atomic_fetch_add64(p,1)!=99 {return 5;}
    let a=thread_start(native_callback(worker),p);let b=thread_start(native_callback(worker),p);
    if a<0 || b<0 {return 6;}
    if thread_join(a,p+16) || load64(p+16)!=0x8123456789abcdef || thread_destroy(a) {return 7;}
    if thread_join(b,p+16) || load64(p+16)!=0x8123456789abcdef || thread_destroy(b) {return 8;}
    if atomic_load64(p)!=150100 || atomic_load32(p+8)!=50005 {return 9;}
    return 0;
}
