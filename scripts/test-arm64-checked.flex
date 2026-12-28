// Independent image, policy and optional full-kernel tests. QEMU user mode
// cannot install seccomp filters. A Linux Image enables the guest tests.
import "lib/arm64-guest.flex";
import "lib/seccomp-test.flex";

global ak_filter=0;
global ak_count=0;
global ak_prctl=0;
global ak_seal=0;
global ak_shadow=0;
fn ak_u32(p) {return load64(p)&0xffffffff;}
fn ak_set(p,v) {store64(p,(load64(p)&-4294967296)|v);return 0;}

fn ak_grant(args,s) {h_add(args,"--native-allow");h_add(args,s);return 0;}
fn ak_args(full) {
    let target="linux-arm64";if full {target="aarch64";}
    let args=h_args(t_compiler,"--target",target,"--native-safety","checked",0);
    if full {
        // Put the live resources at the last comparison in all lists.
        let i=0;
        while i<127 {
            ak_grant(args,h_cat("read:",h_int(1000+i)));
            ak_grant(args,h_cat("write:",h_int(2000+i)));
            ak_grant(args,h_cat("socket:",h_int(3000+i)));
            i=i+1;
        }
        h_add(args,"--ir-opt");h_add(args,"none");
    }
    return args;
}
fn ak_compile(args,src) {
    h_add(args,src);h_add(args,"-o");h_add(args,t_binary);
    h_check(h_run(args),0,"");
    return h_read(t_binary);
}
fn ak_reject(args,why) {
    h_save(t_binary,"untouched");
    h_add(args,t_fixture);h_add(args,"-o");h_add(args,t_binary);
    let child=h_check(h_run(args),1,0);
    t_assert(h_has(h_err(child),why),h_err(child));
    t_assert(h_equal(h_read(t_binary),"untouched"),"failed compilation changed the output");
    return 0;
}
fn ak_options() {
    let mark=h_mark();
    let raw=h_args(t_compiler,"--target","linux-arm64",0,0,0);
    let explicit=h_args(t_compiler,"--target","aarch64","--native-safety","raw",0);
    let a=ak_compile(raw,"examples/arm64/hello.flex");let n=h_file_size;
    let b=ak_compile(explicit,"examples/arm64/hello.flex");
    t_assert(h_file_size==n && h_bytes(a,b,n),"explicit raw ARM64 ABI changed the image");
    let reference=ak_args(0);h_add(reference,"--lowering-mode");h_add(reference,"reference");
    a=ak_compile(ak_args(0),"tests/arm64/checked.flex");n=h_file_size;
    b=ak_compile(reference,"tests/arm64/checked.flex");
    t_assert(h_file_size==n && h_bytes(a,b,n),"checked ARM64 did not select reference lowering");
    t_program("fn main(){return 0;}");
    ak_reject(h_args(t_compiler,"--target","android-arm64","--native-safety","checked",0),
        "native safety requires native Linux");
    let args=ak_args(0);h_add(args,"--language");h_add(args,"seta");
    ak_reject(args,"native safety requires native Linux");
    args=ak_args(0);h_add(args,"--lowering-mode");h_add(args,"hardware");
    ak_reject(args,"requires reference lowering");
    ak_reject(h_args(t_compiler,"--target","linux-arm64","--native-allow","stdio",0),
        "requires --native-safety checked");
    t_program("fn main(){return ffi_open(\"x\");}");
    ak_reject(ak_args(0),"dynamic FFI is unavailable");
    t_program("fn unused(){return ffi_symbol(0,\"x\");}fn main(){return 0;}");
    ak_reject(ak_args(0),"dynamic FFI is unavailable");
    t_program("fn bad(x){return x;}fn unused(){return native_callback(bad);}fn main(){return 0;}");
    ak_reject(ak_args(0),"wrong function argument count");
    t_program("fn f(a,b,c,d,e,g){return a;}fn main(){return native_callback(f);}");
    ak_reject(h_args(t_compiler,"--target","linux-arm64",0,0,0),"native_callback requires");
    h_reset(mark);return 0;
}
fn ak_call(p,target) {
    let word=ak_u32(p);
    return (word>>26)==37 && p+((word<<38)>>36)==target;
}

// Decode the PC-relative reference to the kernel filter and the register
// holding sock_fprog.len. Also locate the three independent shadow stores.
fn ak_image(file,size) {
    t_assert(size>131072 && load64(file+16)==0x100b70003 && load64(file+24)==65552 &&
        load64(file+64)==0x400000001 && load64(file+120)==0x500000001 &&
        load64(file+176)==0x600000001 && load64(file+232)==0x66474e551,"ARM64 checked layout");
    let end=65536+load64(file+152);let data=load64(file+184);
    t_assert(end>65536 && end<=data && data<size && !(data&65535),"ARM64 checked segments");
    ak_filter=0;ak_count=0;ak_prctl=0;ak_seal=0;ak_shadow=0;
    let i=65536;let frames=0;let returns=0;
    while i+4<=end {
        let p=file+i;let word=ak_u32(p);
        if word==0xf900015d && i+20<=end && ak_u32(p+8)==0xf900054b && ak_u32(p+16)==0xf900094b {
            t_assert(!ak_shadow,"duplicate shadow helper");
            ak_shadow=p;
        }
        if word==0xf81f83a9 {
            h_assert(ak_shadow && i+8<=end && ak_call(p+4,ak_shadow-36),"wrong shadow entry after frame guard");
            frames=frames+1;
        }
        if word==0xa8c17bfd {
            h_assert(ak_shadow && i>=65584 && ak_call(p-48,ak_shadow+32),"wrong shadow exit before guarded return");
            returns=returns+1;
        }
        h_assert((word&0xfffffc1f)!=0xd63f0000 && (word&0xfffffc1f)!=0xd61f0000,
            "unexpected BLR or BR in checked code");
        if i+52<=end && (word&0x9f00001f)==0x9000000a && ak_u32(p+8)==0xd10043ff &&
            ak_u32(p+36)==0xd28022a8 && ak_u32(p+40)==0xd4000001 {
            t_assert(!ak_filter && i>=65572,"duplicate or misplaced filter");
            let add=ak_u32(p+4);let mov=ak_u32(p+12);
            t_assert((add&0xffc003ff)==0x9100014a && (mov&0xffe0001f)==0xd2800009,"invalid filter operands");
            let pages=(((word>>5)&0x7ffff)<<2)|((word>>29)&3);
            let at=(i&-4096)+pages*4096+((add>>10)&4095);
            ak_count=(mov>>5)&65535;
            t_assert(ak_count>0 && ak_count<=1086 && at>=data && at+8*ak_count<=size,"filter extent");
            ak_filter=file+at;ak_prctl=p-36;ak_seal=p+24;
            t_assert(ak_u32(ak_prctl)==0xd28004c0 && ak_u32(ak_seal)==0xd2800020,"missing no_new_privs or filter setup");
        }
        i=i+4;
    }
    t_assert(ak_filter && ak_shadow && frames && returns,"missing checked ARM64 protection");
    return 0;
}
fn ak_decisions(allowed,full) {
    let expected=59;
    if allowed {expected=197;if full {expected=1086;}}
    t_assert(ak_count==expected,h_cat("unexpected ARM64 filter count ",h_int(ak_count)));
    let d=h_take(64);let nr=0;
    while nr<1024 {
        h_zero(d,64);
        let ok=nr==93 || nr==94 || nr==215;
        if nr==222 {
            store64(d+24,4096);store64(d+32,3);store64(d+40,34);store64(d+48,-1);ok=1;
        }else if nr==63 || nr==64 {store64(d+16,nr-56);ok=allowed;}
        else if nr==25 || nr==57 || nr==206 || nr==207 || nr==210 {
            store64(d+16,5);if nr==25 {store64(d+24,3);}
            ok=allowed;
        }else if nr==73 {store64(d+24,1);store64(d+48,8);ok=allowed;}
        else if nr==113 || nr==278 {ok=allowed;}
        let result=0x50001;if ok {result=0x7fff0000;}
        store64(d,nr|(0xc00000b7<<32));
        t_assert(ps_eval(ak_filter,ak_count,d)==result,"bad AArch64 seccomp action");
        store64(d,nr|(0xc000003e<<32));
        t_assert(ps_eval(ak_filter,ak_count,d)==0x50001,"AArch64 filter accepted foreign ABI");
        nr=nr+1;
    }
    return 0;
}
fn ak_bad(image,n,site,name,op) {
    let saved=ak_u32(site);
    ak_set(site,op);ak_exe(name,image,n);ak_set(site,saved);
    return 0;
}
fn ak_checked(full) {
    let args=ak_args(full);
    ak_grant(args,"read:7");ak_grant(args,"write:8");ak_grant(args,"socket:5");
    ak_grant(args,"clock");ak_grant(args,"random");
    let p=ak_compile(args,"tests/arm64/checked.flex");let n=h_file_size;
    ak_image(p,n);ak_decisions(1,full);
    if full {
        ak_exe("full",p,n);ak_file("filter",0x81a4,ak_filter,ak_count*8);
    }else {
        ak_exe("app",p,n);
        // Keep the real stack and guard intact. Each substitution affects
        // only one field saved in the separate shadow record.
        ak_bad(p,n,ak_shadow,"frame",0xf900015f);
        ak_bad(p,n,ak_shadow+8,"parent",0xf900055f);
        ak_bad(p,n,ak_shadow+16,"return",0xf900095f);
        ak_bad(p,n,ak_prctl,"priv",0xd2800000); // invalid prctl operation
        ak_bad(p,n,ak_seal,"seal",0xd29fffe0);  // invalid seccomp operation
    }
    return 0;
}

// Keep the ordinary source fixtures and their expected results in one
// place. Adapt their four Linux x86-64 syscalls to the AArch64 ABI.
fn ak_example(i,item) {
    let src="examples/arm64/hello.flex";let status=0;let checked=0;
    let expected="Hello from native ARM64 Flexscript!\n";let args=0;
    if item {
        let path=j_s(item,"source");
        let s=h_read(h_join("tests",path));expected=j_s(item,"stdout");args=j_need(item,"args");
        status=j_n(item,"exit");checked=status;
        s=h_replace(s,"syscall(0,","syscall(63,");
        s=h_replace(s,"syscall(1,","syscall(64,");
        s=h_replace(s,"syscall(3,","syscall(57,");
        // The checked version has only write:1. Both openat and close
        // return -EPERM before the kernel can inspect the arguments.
        if h_equal(path,"valid/file-io.flex") {
            s=h_replace(s,"syscall(2,path,577,384,0,0,0)","syscall(56,-100,path,577,384,0,0)");
            s=h_replace(s,"syscall(2,path,0,0,0,0,0)","syscall(56,-100,path,0,0,0,0)");
            checked=90;
        }
        if h_equal(path,"valid/errno.flex") {checked=0;}
        t_program(s);src=t_fixture;
    }
    let id=h_int(i);
    let p=ak_compile(h_args(t_compiler,"--target","linux-arm64",0,0,0),src);
    ak_exe(h_cat("r",id),p,h_file_size);
    let options=ak_args(0);ak_grant(options,"write:1");
    p=ak_compile(options,src);ak_exe(h_cat("c",id),p,h_file_size);
    // examples-init reads four words, up to 224 bytes of expected stdout
    // and up to four NUL-terminated arguments of 64 bytes each.
    let n=h_len(expected);let count=0;if args {count=j_count(args);}
    h_assert(count<=4 && n<=224,"example fixture limits");
    let b=h_take(512);h_zero(b,512);store64(b,status);store64(b+8,checked);
    store64(b+16,n);store64(b+24,count);h_copy(b+32,expected,n);
    let at=0;
    while at<count {
        let arg=h_replace(j_value(j_at(args,at)),"{work}","/tmp");let size=h_len(arg);
        h_assert(size<64,"argument limit");
        h_copy(b+256+64*at,arg,size);at=at+1;
    }
    return ak_file(h_cat("v",id),0x81a4,b,512);
}
fn ak_examples(kernel) {
    let cases=j_need(j_parse(h_read("tests/cases.json")),"valid");
    let n=j_count(cases);let i=0;
    ak_pairs("tests/arm64/examples-init.flex",n+1);
    ak_file("tmp",0x41ed,"",0);
    while i<n {ak_example(i,j_at(cases,i));i=i+1;}
    ak_example(n,0);ak_file("TRAILER!!!",0,"",0);
    return ak_guest(kernel,h_cat("ARM64 EXAMPLES PASS ",h_int(2*(n+1))));
}
fn suite(compiler) {
    tn_init(compiler);ak_options();ak_archive=h_buffer();ak_ino=0;
    let init=ak_compile(h_args(t_compiler,"--target","linux-arm64",0,0,0),"tests/arm64/kernel-init.flex");
    ak_exe("init",init,h_file_size);
    let pie=ak_compile(h_args(t_compiler,"--target","linux-arm64",0,0,0),"tests/arm64/pie.flex");
    ak_exe("pie",pie,h_file_size);
    let none=ak_compile(ak_args(0),"tests/arm64/checked-denied.flex");let size=h_file_size;
    ak_image(none,size);ak_decisions(0,0);ak_exe("none",none,size);
    ak_checked(0);ak_checked(1);
    ak_file("data",0x81a4,"ABCDEFGH",8);ak_file("TRAILER!!!",0,"",0);
    let kernel=h_getenv("FLEXSCRIPT_ARM64_KERNEL");
    if kernel {ak_guest(kernel,"ARM64 CHECKED PASS 88");ak_examples(kernel);}
    else {h_print(1,"SKIP ARM64 kernel execution (set FLEXSCRIPT_ARM64_KERNEL)\n");}
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
