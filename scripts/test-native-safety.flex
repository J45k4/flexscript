// All compilation, execution, ELF inspection and private descriptor setup
// is native Flexscript. Run at the repository root, even with an empty PATH.
import "lib/native-harness.flex";

fn ts_options(mode) {
    return h_args(t_compiler,"--native-pipeline",mode,"--native-safety","checked",0);
}
fn ts_grant(args,cap) {h_add(args,"--native-allow");return h_add(args,cap);}
fn ts_compile(args,src,dst) {
    h_add(args,src);h_add(args,"-o");h_add(args,dst);
    h_check(h_run(args),0,"");
    let image=h_read(dst);
    t_assert(h_file_size>8192 && (load64(image+16)&65535)==3 && load64(image+56)==4,
        "checked output must be a static PIE");
    t_assert(load64(image+64)==0x400000001 && load64(image+120)==0x500000001
        && load64(image+176)==0x600000001 && load64(image+232)==0x66474e551,
        "checked output must separate R, RX and RW mappings and keep the stack NX");
    return image;
}
fn ts_run(args,input,status,out) {
    let p=h_wait(h_spawn(args,input,0));
    if h_status(p)!=status {
        h_print(2,h_cat3("fixture ",h_at(args,0)," "));
        if h_count(args)>1 {h_print(2,h_at(args,1));}
        h_print(2,h_cat3(" returned ",h_int(h_status(p)),"\n"));
    }
    h_check(p,status,out);
    t_assert(!h_size(load64(p+24)),"unexpected checked program diagnostic");
    return 0;
}
fn ts_raw(mode) {
    let source="tests/native-safety/checked.flex";
    let args=h_args(t_compiler,"--native-pipeline",mode,source,"-o",t_binary);
    h_check(h_run(args),0,"");
    let original=h_read(t_binary);let n=h_file_size;
    args=h_args(t_compiler,"--native-pipeline",mode,"--native-safety","raw",source);
    h_add(args,"-o");h_add(args,t_binary);
    h_check(h_run(args),0,"");
    let explicit=h_read(t_binary);
    t_assert(n==h_file_size && h_bytes(original,explicit,n),"raw option changed the native executable");
    return 0;
}
fn ts_examples(mode) {
    let valid=j_need(j_parse(h_read("tests/cases.json")),"valid");
    let i=0;
    while i<j_count(valid) {
        let mark=h_mark();
        let item=j_at(valid,i);let source=j_s(item,"source");
        let args=ts_grant(ts_options(mode),"write:1");
        ts_compile(args,h_join("tests",source),t_binary);
        let params=j_need(item,"args");let k=0;
        let run=h_args(t_binary,0,0,0,0,0);
        while k<j_count(params) {
            h_add(run,h_replace(j_value(j_at(params,k)),"{work}",t_work));k=k+1;
        }
        let status=j_n(item,"exit");
        // These two raw examples ask for open and close. Both are denied
        // before Linux can open the path or report EBADF for a negative fd.
        if h_equal(source,"valid/file-io.flex") {status=90;}
        if h_equal(source,"valid/errno.flex") {status=0;}
        ts_run(run,"",status,j_s(item,"stdout"));
        t_assert(!h_exists(h_join(t_work,"file.txt")),"checked file example created an ungranted file");
        h_reset(mark);i=i+1;
    }
    return 0;
}
fn ts_probes(mode,opt) {
    let args=ts_options(mode);
    h_add(args,"--ir-opt");h_add(args,opt);
    ts_grant(args,"stdio");ts_grant(args,"clock");ts_grant(args,"random");
    ts_compile(args,"tests/native-safety/checked.flex",t_binary);
    ts_run(h_args(t_binary,"0",0,0,0,0),"ABCD",42,"ready\nABCD");
    let cases="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuv";
    let i=0;
    while load8(cases+i) {
        let mark=h_mark();
        let key=h_slice(cases+i,1);
        ts_run(h_args(t_binary,key,0,0,0,0),"",127,"ready\n");
        h_reset(mark);i=i+1;
    }
    return 0;
}
fn ts_literals(mode,shared) {
    let args=ts_options(mode);
    if shared {h_add(args,"--native-literals");h_add(args,"shared");}
    h_add(args,"--native-link");h_add(args,"all");
    h_add(args,"--lowering-mode");h_add(args,"reference");
    t_program("fn unused(){return \"unused\";}fn s(){return \"a\";}fn main(){let x=s();let y=\"a\";if load8(x)!=97||load8(y)!=97{return 9;}store8(x,98);if load8(s())!=98||load8(y+1)!=0{return 8;}return load8(y);}");
    ts_compile(args,t_fixture,t_binary);
    ts_run(h_args(t_binary,0,0,0,0,0),"",97+shared,"");
    return 0;
}
fn ts_fault(image,n,off,value) {
    let saved=load8(image+off);
    store8(image+off,value);
    let path=h_join(t_work,"fault");
    h_save_bytes(path,image,n,448);
    store8(image+off,saved);
    ts_run(h_args(path,0,0,0,0,0),"",127,"");
    return 0;
}
fn ts_shadow(mode) {
    // Alter only shadow records in a disposable copy. The process stack
    // and its canaries remain intact, so each mismatch has its own check.
    t_program("fn recurse(n){if n{return recurse(n-1)+1;}return 0;}fn main(){return recurse(42);}");
    let image=ts_compile(ts_options(mode),t_fixture,t_binary);let n=h_file_size;
    let run=h_args(t_binary,0,0,0,0,0);
    ts_run(run,"",42,"");
    let end=4096+load64(image+152);
    let p=4096;let found=0;
    while p+19<=end {
        if (load64(image+p)&0xffffff)==0x298948 && load64(image+p+3)==0x0851894800558b48
            && load64(image+p+11)==0x1051894808558b48 {
            ts_fault(image,n,p+2,33);  // store RSP instead of RBP
            ts_fault(image,n,p+10,24); // skip the saved parent frame
            ts_fault(image,n,p+18,24); // skip the saved return PC
            found=found+1;
        }
        p=p+1;
    }
    t_assert(found==1,"missing or duplicate shadow stack encoder");
    h_child_memory=16777216;ts_run(run,"",127,"");h_child_memory=0;
    ts_run(run,"",42,"");
    return 0;
}
fn ts_capacity(mode) {
    // Start near the end of the ID space in a disposable copy. The vector
    // and argv[0] consume two IDs before main. There are no string literals.
    // At 96 MiB the directory fits, but the largest valid mapping fails.
    // The failed mmap must leave the last ID available for a smaller object.
    t_program("fn main(){if alloc(0xffffffff)!= -12{return 8;}let p=alloc(1);if p!=(4194303<<40){return 9;}store8(p,42);let v=load8(p);if syscall(11,p,1,0,0,0,0) || alloc(1)!= -12{return 10;}return v;}");
    let image=ts_compile(ts_options(mode),t_fixture,t_binary);let n=h_file_size;
    let data=load64(image+184);
    t_assert(data>=8192 && data+56<=n && load64(image+data+16)==1 &&
        !load64(image+data+40),"unexpected directory or literal count");
    let run=h_args(t_binary,0,0,0,0,0);
    h_child_memory=96*1024*1024;
    ts_run(run,"",9,"");
    store64(image+data+16,4194301);h_save_bytes(t_binary,image,n,448);
    ts_run(run,"",42,"");
    h_child_memory=0;
    store64(image+data+16,4194303);h_save_bytes(t_binary,image,n,448);
    ts_run(run,"",127,"");
    return 0;
}
fn ts_file(mode,writing) {
    let path=h_join(t_work,"data");
    let which="read";let contents="ABCDEFGH";
    if writing {which="write";contents="--------";}
    h_save(path,contents);
    let fd=syscall(2,path,0x80002,0,0,0,0);
    t_assert(fd>=3,"cannot prepare inherited file");
    let args=ts_options(mode);
    ts_grant(args,h_cat3(which,":",h_int(fd)));
    ts_compile(args,"tests/native-safety/descriptors.flex",t_binary);
    h_inherit_fd=fd;
    ts_run(h_args(t_binary,which,h_int(fd),0,0,0),"",0,"");
    h_inherit_fd= -1;h_close(fd);
    t_assert(h_equal(h_read(path),"ABCDEFGH"),"inherited file contents differ");
    return 0;
}
fn ts_peer(mode,fd,role) {
    let path=h_join(t_work,role);
    let args=ts_options(mode);
    ts_grant(args,"random");ts_grant(args,"clock");ts_grant(args,h_cat("socket:",h_int(fd)));
    ts_compile(args,"tests/native-safety/ssh.flex",path);
    return h_args(path,role,h_int(fd),0,0,0);
}
fn ts_ssh(mode) {
    let pair=h_take(8);
    t_assert(!syscall(53,1,0x80001,0,pair,0,0),"socketpair unavailable");
    let a=load64(pair)&0xffffffff;let b=load64(pair)>>32;
    let server=ts_peer(mode,a,"server");
    let client=ts_peer(mode,b,"client");
    h_inherit_fd=a;let sp=h_spawn(server,"",0);
    h_inherit_fd=b;let cp=h_spawn(client,"",0);
    h_inherit_fd= -1;h_close(a);h_close(b);
    h_wait(cp);h_wait(sp);
    t_assert(!h_status(sp) && !h_status(cp),h_cat3("checked SSH server/client exit ",
        h_int(h_status(sp)),h_cat("/",h_int(h_status(cp)))));
    t_assert(!h_size(load64(sp+16)) && !h_size(load64(sp+24)) &&
        !h_size(load64(cp+16)) && !h_size(load64(cp+24)),"unexpected SSH output");
    return 0;
}
fn ts_reject(args,why) {
    let dst=h_join(t_work,"preserve");
    h_save(dst,"untouched");
    h_add(args,t_fixture);h_add(args,"-o");h_add(args,dst);
    let p=h_check(h_run(args),1,0);
    t_assert(h_has(h_err(p),why),h_err(p));
    t_assert(h_equal(h_read(dst),"untouched"),"rejected source changed destination");
    return 0;
}
fn ts_invalid() {
    t_program("fn main(){return 0;}");
    ts_reject(h_args(t_compiler,"--native-allow","stdio",0,0,0),"requires --native-safety checked");
    ts_reject(h_args(t_compiler,"--native-safety","raw","--native-allow","stdio",0),"requires --native-safety checked");
    ts_reject(h_args(t_compiler,"--native-safety","unknown",0,0,0),"expected raw or checked");
    ts_reject(h_args(t_compiler,"--native-safety","checked","--native-safety","raw",0),"only one native safety");
    ts_reject(h_args(t_compiler,"--native-safety","checked","--lowering-mode","hardware",0),"requires reference lowering");
    let targets=h_args("android-arm64","baremetal-x86_64","linux-cxx","wasm32","ir","esp32");
    let i=0;
    while i<h_count(targets) {
        ts_reject(h_args(t_compiler,"--native-safety","checked","--target",h_at(targets,i),0),
            "native safety requires native Linux x86-64");
        i=i+1;
    }
    ts_reject(h_args(t_compiler,"--language","seta","--native-safety","checked",0),
        "native safety requires native Linux x86-64");
    ts_reject(h_args(t_compiler,"--native-safety","checked","--language","ir",0),
        "native safety requires native Linux x86-64");
    ts_reject(h_args(t_compiler,"--frontend",t_fixture,"--native-safety","checked",0),
        "native safety requires native Linux x86-64");
    ts_reject(h_args(t_compiler,"--native-safety","checked","--word-io","buffered",0),
        "native safety requires native Linux x86-64");
    ts_reject(h_args(t_compiler,"--native-safety","checked","--native-allow","socket:3,4",0),"--native-allow");
    let bad=h_args("all","read:","read:-1","write:2147483648","socket:1x","open");
    i=0;
    while i<h_count(bad) {ts_reject(ts_grant(ts_options("ir"),h_at(bad,i)),"--native-allow");i=i+1;}
    let args=ts_options("ir");
    i=0;
    while i<129 {ts_grant(args,h_cat("read:",h_int(i)));i=i+1;}
    ts_reject(args,"too many --native-allow descriptors");
    return 0;
}
fn ts_mode(mode) {
    ts_raw(mode);ts_examples(mode);
    ts_probes(mode,"basic");ts_probes(mode,"none");
    ts_literals(mode,0);
    if !h_equal(mode,"direct") {ts_literals(mode,1);}
    ts_shadow(mode);ts_capacity(mode);
    ts_compile(ts_options(mode),"tests/native-safety/denied.flex",t_binary);
    ts_run(h_args(t_binary,0,0,0,0,0),"",42,"");
    ts_compile(ts_options(mode),"libs/ssh/tests/hosts.flex",t_binary);
    ts_run(h_args(t_binary,"--checked-objects",0,0,0,0),"",0,"");
    let environment=h_env;
    h_setenv("FLEXSCRIPT_LIB",h_absolute("libs"));
    ts_compile(ts_options(mode),"libs/crypto/tests/buffers.flex",t_binary);
    h_env=environment;
    ts_run(h_args(t_binary,"--checked-objects",0,0,0,0),"",0,"");
    ts_file(mode,0);ts_file(mode,1);
    t_program("fn main(){return ffi_open(\"libc.so.6\");}");
    ts_reject(ts_options(mode),"dynamic FFI is unavailable");
    t_program("fn unused(){return ffi_symbol(0,\"missing\");}fn main(){return 0;}");
    ts_reject(ts_options(mode),"dynamic FFI is unavailable");
    t_program("fn ffi_open(name){return load8(name);}fn main(){return ffi_open(\"*\");}");
    ts_compile(ts_options(mode),t_fixture,t_binary);
    ts_run(h_args(t_binary,0,0,0,0,0),"",42,"");
    return 0;
}
fn suite(compiler) {
    tn_init(compiler);ts_invalid();
    let modes=h_args("ir","legacy-ir","direct","registers",0,0);
    let i=0;
    while i<h_count(modes) {
        let mark=h_mark();let mode=h_at(modes,i);
        ts_mode(mode);
        ts_ssh(mode);
        h_reset(mark);i=i+1;
    }
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
