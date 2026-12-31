// Linux x86-64 runner. From the repository root run build/tools/test-platforms build/stage2.
import "lib/native-harness.flex";

fn tp_check(ok,message) {
    return t_assert(ok,h_cat3(t_binary,": ",message));
}
fn tp_run(args,status,out) {
    let child=h_run(args);
    if h_status(child)!=status || !h_equal(h_out(child),out) {h_print(2,h_cat(t_binary,"\n"));}
    return h_check(child,status,out);
}
fn tp_u16(p) {return load8(p)|(load8(p+1)<<8);}
fn tp_u32(p) {return tp_u16(p)|(tp_u16(p+2)<<16);}

// Check the slots the startup code calls, including the terminating null thunk.
// The runtime also contains DLL names as string literals, so follow the directory.
fn tp_import(base,lo,hi,desc,dll,names) {
    let name=tp_u32(desc+12);
    tp_check(name>=lo && name<hi-h_len(dll) && h_bytes(base+name,dll,h_len(dll)+1),h_cat("expected import from ",dll));
    let lookup=tp_u32(desc);
    let iat=tp_u32(desc+16);
    let bytes=(h_count(names)+1)*8;
    tp_check(lookup>=lo && lookup<=hi-bytes && iat>=lo && iat<=hi-bytes &&
        h_bytes(base+lookup,base+iat,bytes) && !load64(base+iat+bytes-8),h_cat("invalid import tables for ",dll));
    let i=0;
    while i<h_count(names) {
        let hint=load64(base+lookup+i*8);
        let symbol=h_at(names,i);
        let n=h_len(symbol)+1;
        tp_check(hint>=lo && hint<=hi-2-n && h_bytes(base+hint+2,symbol,n),h_cat("expected PE import ",symbol));
        i=i+1;
    }
    return 0;
}

fn tp_windows(file,size) {
    tp_check(size>=64 && tp_u16(file)==0x5a4d,"expected DOS header");
    let pe=tp_u32(file+60);
    tp_check(pe>=64 && pe<=size-24 && tp_u32(file+pe)==0x4550 && tp_u16(file+pe+4)==0x8664 &&
        (tp_u16(file+pe+22)&0x2002)==2,"expected AMD64 PE executable");
    let opt=file+pe+24;
    let count=tp_u16(file+pe+6);
    let length=tp_u16(file+pe+20);
    tp_check(length>=128 && pe+24+length+count*40<=size && tp_u16(opt)==0x20b && tp_u32(opt+108)>=2,"invalid PE32+ headers");
    tp_check(tp_u16(opt+68)==3,"expected Windows console subsystem");
    tp_check((tp_u16(opt+70)&0x140)==0x140,"missing ASLR or NX flag");
    let entry=tp_u32(opt+16);
    let dir=tp_u32(opt+120);
    let code=0;let data=0;let imports=0;
    let i=0;
    while i<count {
        let s=opt+length+i*40;
        let rva=tp_u32(s+12);let bytes=tp_u32(s+16);let raw=tp_u32(s+20);
        let perms=load8(s+39)&0xe0;
        tp_check(raw<=size-bytes,h_cat("invalid range for section ",h_slice(s,8)));
        tp_check((perms&0xa0)!=0xa0,h_cat("writable executable section ",h_slice(s,8)));
        if perms==0x60 && entry>=rva && entry<rva+tp_u32(s+8) && entry<rva+bytes {code=1;}
        if perms==0xc0 && bytes && h_bytes(s,".data",6) {data=1;}
        if h_bytes(s,".reloc",7) {tp_check(perms==0x40,"expected read-only relocations");}
        if h_bytes(s,".idata",7) {
            let n=tp_u32(opt+124);
            tp_check(perms==0x40 && n>=60 && dir>=rva && dir<=rva+bytes-n,"expected read-only PE import directory");
            let base=file+raw-rva;
            tp_check(n%20==0 && h_bytes(base+dir+n-20,h_zero(h_take(20),20),20),"missing null import descriptor");
            let kernel=h_args("ExitProcess","LoadLibraryA","GetProcAddress","VirtualAlloc","VirtualProtect",0);
            tp_import(base,rva,rva+bytes,base+dir,"kernel32.dll",kernel);
            tp_import(base,rva,rva+bytes,base+dir+20,"bcrypt.dll",h_args("BCryptGenRandom",0,0,0,0,0));
            imports=1;
        }
        i=i+1;
    }
    tp_check(code,"expected RX entry point");
    tp_check(data,"expected RW data");
    return tp_check(imports,"missing read-only imports");
}

fn tp_compile(name,source,target,option,value,status) {
    t_binary=h_join(t_work,name);
    let select=0;if target {select="--target";}
    let args=h_args(t_compiler,select,target,option,value,source);
    h_add(args,"-o");h_add(args,t_binary);
    return tp_run(args,status,"");
}

fn tp_build(name,target,mode) {
    let option=0;if mode {option="--native-pipeline";}
    tp_compile(name,"tests/platforms/services.flex",target,option,mode,0);
    if h_equal(target,"windows-x86_64") {
        let file=h_read(t_binary);
        tp_windows(file,h_file_size);
    }else {
        tp_check(h_elf(t_binary,0),"expected dynamic Linux ELF for FFI");
        tp_run(h_args(t_binary,"libc.so.6","getpid",0,0,0),91,"ok\n");
    }
    return t_binary;
}

fn tp_same(path) {
    let before=h_read(path);let size=h_file_size;
    let after=h_read(t_binary);
    return tp_check(size==h_file_size && h_bytes(before,after,size),h_cat("output differs from ",path));
}

fn suite(compiler) {
    tn_init(compiler);
    // Out-of-tree compilers need the SDK path to link the Windows runtime.
    let env=h_env;
    if !h_len(h_getenv("FLEXSCRIPT_LIB")) {h_setenv("FLEXSCRIPT_LIB",h_absolute("libs"));}
    // Misleading suffixes must not select the target or change the output.
    let host=tp_build("host.exe",0,0);
    tp_build("linux","linux-x86_64",0);
    tp_same(host);
    let windows=tp_build("windows-default.elf","windows-x86_64",0);
    let modes=h_args("ir","direct","legacy-ir","registers",0,0);
    let i=0;
    while i<h_count(modes) {
        let mode=h_at(modes,i);
        tp_build(h_cat3("linux-",mode,".exe"),"linux-x86_64",mode);
        if h_equal(mode,"ir") {tp_same(host);}
        tp_build(h_cat3("windows-",mode,".elf"),"windows-x86_64",mode);
        if h_equal(mode,"ir") {tp_same(windows);}
        i=i+1;
    }
    // Keep this source valid in checked mode so the diagnostic identifies the OS.
    t_program("fn main(){return 42;}");
    tp_compile("checked.exe",t_fixture,"linux-x86_64","--native-safety","checked",0);
    h_elf(t_binary,1);
    let before=h_read(t_binary);let size=h_file_size;
    let child=tp_compile("checked.exe",t_fixture,"windows-x86_64","--native-safety","checked",1);
    tp_check(h_has(h_err(child),"checked native safety") && h_has(h_err(child),"Windows"),h_cat("unexpected diagnostic: ",h_err(child)));
    let after=h_read(t_binary);
    tp_check(size==h_file_size && h_bytes(before,after,size),"rejected Windows compilation overwrote the Linux executable");

    // Vary the CPU independently of the OS, then the image format on x86-64.
    tp_compile("arm64.exe",t_fixture,"linux-arm64",0,0,0);
    let arm=h_read(t_binary);
    tp_check(h_file_size>=64 && load64(arm)==0x10102464c457f && tp_u16(arm+18)==183,"expected AArch64 ELF64");
    tp_compile("bare.exe",t_fixture,"baremetal-x86_64",0,0,0);
    let bare=h_read(t_binary);
    tp_check(h_file_size>=32 && tp_u32(bare)==0x1badb002,"expected flat Multiboot image");
    h_env=env;
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
