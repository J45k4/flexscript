// Fault injection is confined to disposable copies of a known fixture.
// The production emitter has no test mode or switch to disable guards.
import "lib/native-harness.flex";

fn guard_run(image,size,status,word) {
    let path=h_join(t_work,"probe");
    h_save_bytes(path,image,size,448);
    let p=h_check(h_run(h_args(path,0,0,0,0,0)),status,0);
    t_assert(!h_size(load64(p+24)),"unexpected diagnostic from stack guard fixture");
    t_assert(h_size(load64(p+16))==word*8 && (!word || load64(h_out(p))==42),"wrong stack guard fixture output");
    return 0;
}
fn guard_target(p,at) {return at+4+((load64(p+at)<<32)>>32);}

// Replace a startup syscall with a deterministic result, leaving all the
// checks on the returned value and the contents of the new page intact.
fn guard_result(image,size,at,number,value) {
    let saved=load64(image+at);
    t_assert((saved&0xffffffffffffff)==(0x050f00000000b8|(number<<8)),"unexpected startup syscall");
    store64(image+at,(saved&0xff00000000000000)|0x909000000000b8|(value<<8));
    guard_run(image,size,127,0);
    store64(image+at,saved);
    return 0;
}
fn guard_test(image,size,dynamic,buffered) {
    let entry=load64(image+24);
    let end=4096+load64(image+64+(1+dynamic*2)*56+32);
    let page=((size+4095)/4096)*4096;
    t_assert(entry==4096+14 && end>entry+79 && end<size,"unexpected startup range");
    t_assert(load64(image+4096)==0x00e7b80000007fbf && (load64(image+4104)&0xffffffffffff)==0x0b0f050f0000,
        "guard failure must exit the thread group with 127 and trap if the syscall returns");
    t_assert(guard_target(image,entry+4)==page,"startup uses the wrong guard page");
    guard_run(image,size,42,buffered);
    guard_result(image,size,entry+15,318,7); // short random read
    guard_result(image,size,entry+15,318,8); // claimed success with an all-zero word
    guard_result(image,size,entry+62,10,1);  // unsuccessful read-only seal
    let frames=0;
    let checks=0;
    let at=entry;
    while at<end {
        if at+10<=end && (load64(image+at)&0xffffffffffff)==0x35ffe5894855 {
            t_assert(guard_target(image,at+6)==page,"frame saves the wrong guard word");
            // The adjacent BSS word is always zero. Make just this frame
            // save that value. Its normal return must take the failure edge.
            let saved=load64(image+at+6);
            store64(image+at+6,saved+8);
            // Buffered FIR emits the flush helper first. Its return check
            // runs after the write. Other mismatches must stop before it.
            guard_run(image,size,127,buffered && frames==0);
            store64(image+at+6,saved);
            frames=frames+1;
        }
        if at+17<=end && (load64(image+at)&0xffffffffffffff)==0x0d3b48f84d8b48 {
            t_assert(guard_target(image,at+7)==page && load8(image+at+11)==15 && load8(image+at+12)==133
                && guard_target(image,at+13)==4096,"invalid comparison or failure target");
            checks=checks+1;
        }
        at=at+1;
    }
    // main, a recursive function, the callback, its trampoline and ffi_call.
    // The FFI case adds the libc bridge, ffi_open and ffi_symbol.
    let expected=5+3*dynamic;
    if buffered {expected=3;} // flush, write and FIR main
    t_assert(frames==expected && checks>=frames,"missing stack guards on fixture frames");
    guard_run(image,size,42,buffered);
    return 0;
}
fn suite(compiler) {
    tn_init(compiler);
    let modes=h_args("ir","legacy-ir","direct","registers",0,0);
    let i=0;
    while i<2*h_count(modes) {
        let mark=h_mark();
        let dynamic=i%2;
        let extra="";
        if dynamic {extra="if !ffi_symbol(ffi_open(\"libc.so.6\"),\"getpid\") {return 1;}";}
        t_program(h_cat3("fn sum(a,b,c,d,e,f){return a+b+c+d+e+f;}fn down(n){if n {return down(n-1)+1;}return 0;}fn main(){",
            extra,"return down(21)+ffi_call(native_callback(sum),1,2,3,4,5,6);}"));
        h_ok(h_args(t_compiler,"--native-pipeline",h_at(modes,i/2),t_fixture,"-o",t_binary));
        let image=h_read(t_binary);
        guard_test(image,h_file_size,dynamic,0);
        h_reset(mark);i=i+1;
    }
    let words=h_join(t_work,"test.seta");
    h_save(words,"plugin native.words v1 {}\nfn main() -> i32 {\n let value = write_word(42)\n return value\n}\n");
    h_ok(h_args(t_compiler,"--word-io","buffered",words,"-o",t_binary));
    let image=h_read(t_binary);
    guard_test(image,h_file_size,0,1);
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
