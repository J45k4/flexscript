// Shared, diskless full-system Linux test harness for native AArch64 ELFs.
import "native-harness.flex";

global ak_archive=0;
global ak_ino=0;
// Build a flat, uncompressed newc initramfs, including the native /init.
// The guest receives no host filesystem, drives or network interfaces.
fn ak_hex(n) {
    let b=h_take(8);let i=8;
    while i {i=i-1;store8(b+i,load8("0123456789abcdef"+(n&15)));n=n>>4;}
    return h_append(ak_archive,b,8);
}
fn ak_pad() {
    while h_size(ak_archive)%4 {h_append(ak_archive,"",1);}
    return 0;
}
fn ak_file(name,mode,p,n) {
    ak_ino=ak_ino+1;
    h_text(ak_archive,"070701");
    ak_hex(ak_ino);ak_hex(mode);ak_hex(0);ak_hex(0);ak_hex(1);ak_hex(0);ak_hex(n);
    ak_hex(0);ak_hex(0);ak_hex(0);ak_hex(0);ak_hex(h_len(name)+1);ak_hex(0);
    h_append(ak_archive,name,h_len(name)+1);ak_pad();
    h_append(ak_archive,p,n);ak_pad();return 0;
}
fn ak_exe(name,p,n) {return ak_file(name,0x81ed,p,n);}

fn ak_pairs(init,count) {
    h_assert(count>0 && count<=256,"invalid number of ARM64 image pairs");
    ak_archive=h_buffer();ak_ino=0;
    h_ok(h_args(t_compiler,"--target","linux-arm64",init,"-o",t_binary));
    let p=h_read(t_binary);ak_exe("init",p,h_file_size);
    let size=h_take(8);store64(size,count);ak_file("count",0x81a4,size,8);
    return 0;
}

// Each pair consists of the verified raw and checked images plus the
// interpreter's 4096-byte vector. PID 1 compares both complete outputs.
fn ak_vectors(kernel,count) {
    if !kernel {h_print(1,"SKIP ARM64 kernel execution (set FLEXSCRIPT_ARM64_KERNEL)\n");return 0;}
    ak_pairs("tests/arm64/semantic-init.flex",count);
    let i=0;
    while i<count {
        let id=h_int(i);
        let raw=h_cat("r",id);let checked=h_cat("c",id);let vector=h_cat("v",id);
        let p=h_read(h_join(t_work,raw));ak_exe(raw,p,h_file_size);
        p=h_read(h_join(t_work,checked));ak_exe(checked,p,h_file_size);
        p=h_read(h_join(t_work,vector));ak_file(vector,0x81a4,p,h_file_size);
        i=i+1;
    }
    ak_file("TRAILER!!!",0,"",0);
    return ak_guest(kernel,h_cat("ARM64 SEMANTICS PASS ",h_int(count*2)));
}

fn ak_guest(kernel,expected) {
    let qemu=h_getenv("FLEXSCRIPT_QEMU_SYSTEM_AARCH64");
    if !qemu {qemu=h_executable("qemu-system-aarch64");}
    t_assert(h_exists(qemu) && h_exists(kernel),"expected QEMU system emulator and ARM64 Linux Image");
    let initrd=h_join(t_work,"initramfs");
    h_save_bytes(initrd,h_data(ak_archive),h_size(ak_archive),384);
    let args=h_args(qemu,"-machine","virt","-cpu","max","-smp");
    h_add(args,"1");h_add(args,"-m");h_add(args,"256M");
    h_add(args,"-kernel");h_add(args,kernel);h_add(args,"-initrd");h_add(args,initrd);
    h_add(args,"-append");h_add(args,"console=ttyAMA0 rdinit=/init random.trust_cpu=on panic=1");
    h_add(args,"-display");h_add(args,"none");h_add(args,"-nodefaults");
    h_add(args,"-serial");h_add(args,"stdio");h_add(args,"-monitor");h_add(args,"none");
    h_add(args,"-nic");h_add(args,"none");h_add(args,"-no-reboot");
    let timeout=h_timeout;h_timeout=180000;
    let child=h_run(args);h_timeout=timeout;
    let out=h_out(child);
    if h_status(child) || !(h_has(out,h_cat(expected,"\r\n")) || h_has(out,h_cat(expected,"\n"))) {
        h_print(2,h_err(child));h_print(2,out);h_die("ARM64 kernel test failed");
    }
    t_assert(!h_has(out,"ARM64 GUEST FAILURE") && !h_has(out,"Kernel panic"),"ARM64 guest terminated abnormally");
    let page=0;
    if h_has(out,"ARM64 PAGE SIZE 4096") {page=4096;}
    if h_has(out,"ARM64 PAGE SIZE 16384") {page=16384;}
    if h_has(out,"ARM64 PAGE SIZE 65536") {page=65536;}
    t_assert(page,"missing AT_PAGESZ in guest output");
    h_print(1,h_cat3(expected,", AT_PAGESZ ",h_cat3(h_int(page)," with ",h_cat(kernel,"\n"))));
    return 0;
}
