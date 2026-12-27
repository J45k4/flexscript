// All observable values must be ordinary words, including across host calls.
import "../../lib/bytes.flex";
lowering test_active "lowering.active" "native-x86_64";
lowering test_call "machine.call1" "native-x86_64";
lowering test_prefetch "memory.prefetch_read" "native-x86_64";
lowering test_divide "f64.div" "native-x86_64";
lowering test_root "f32.sqrt" "native-x86_64";
global total= -1;
global high=0x8000000000000000;
fn test_active() {return 0;}
fn test_call(f,p) {return ffi_call(f,p,0,0,0,0,0);}
fn test_prefetch(p) {return 0;}
fn test_divide(a,b) {return 0x7ff8000000000000;}
fn test_root(a) {return 0x7fc00000;}
fn count(n) {total=total+1;if n {return n+count(n-1);}return 0;}
fn weighted(a,b,c,d,e,f) {return a+2*b+3*c+4*d+5*e+6*f;}
fn eight(a,b,c,d,e,f,g,h) {return weighted(a,b,c,d,e,f)+7*g+8*h;}
fn create() {return native_callback(weighted);}
fn unreachable() {return 7654;}
fn main(argc,argv) {
    if argc!=2 || load64(argv+16) || load8(load64(argv+8))!=97 {return 1;}
    if total!= -1 || count(7)!=28 || total!=7 {return 2;}
    if eight(1,2,3,4,5,6,7,8)!=204 || high-1!=0x7fffffffffffffff {return 3;}
    if (high>>65)!=0xc000000000000000 || (-13/5)!= -2 || (-13%5)!= -3 {return 4;}
    let c=ffi_open("libc.so.6");let length=ffi_symbol(c,"strlen");let close=ffi_symbol(c,"close");
    if !length || !close || test_call(length,"ab\0c")!=2 {return 5;}
    if ffi_call_i32(close,-1,0,0,0,0,0)!= -1 || ffi_call_u32(close,-1,0,0,0,0,0)!=4294967295 {return 6;}
    if ffi_call(create(),1,2,3,4,5,6)!=91 || syscall(3,-1,0,0,0,0,0)!= -9 {return 7;}
    let p=alloc(65536);if p<=0 || load64(p+65528) || test_prefetch(p) {return 8;}
    let q=p+1;store64(q,high);if load64(q)!=high {return 9;}
    if bytes_fill(q,65,21)!=q || bytes_store32(q,0x44434241)!=0x44434241 {return 10;}
    if bytes_copy(q+4,q,16)!=q+4 || bytes_common_prefix(q,q+4,16)!=16 {return 11;}
    if bytes_load32(q+16)!=0x44434241 || word_high_bit(high)!=63 {return 12;}
    if test_root(0xbf800000)!=0x7fc00000 || test_divide(0,0)!=0x7ff8000000000000 {return 13;}
    syscall(1,1,q,20,0,0,0);
    if syscall(11,p,65536,0,0,0,0) {return 14;}
    return 40+test_active();
}
