// Native host runner. Boot a diskless guest with no NIC using the same
// emulator settings and newc writer as the ARM64 checked runtime tests.
import "../../scripts/lib/arm64-guest.flex";
import "../../scripts/lib/arm64-image.flex";
import "../../libs/ssh/wire.flex";
import "../../libs/crypto/base64.flex";
import "../../libs/crypto/curve25519.flex";

global at_builder=0;
fn at_text(name,mode,text) {return ak_file(name,mode,text,h_len(text));}

// Two distinct public test identities. Encode standard unencrypted
// openssh-key-v1 records in memory. Nothing is installed on the host.
fn at_key(host) {
    let c=h_take(32);let data=h_take(234);let key=h_take(64);let i=0;
    while i<32 {store8(key+i,i+32*host);i=i+1;}
    t_assert(crypto_ed25519_public(key,key+32),"Ed25519 fixture key");
    sw_begin(c,data,234);
    t_assert(sw_bytes(c,"openssh-key-v1",15) && sw_text(c,"none") && sw_text(c,"none")
        && sw_text(c,"") && sw_word(c,1) && sw_ed_put(c,key+32,32) && sw_word(c,136)
        && sw_word(c,42) && sw_word(c,42) && sw_text(c,"ssh-ed25519")
        && sw_string(c,key+32,32) && sw_string(c,key,64) && sw_text(c,""),"private key fixture");
    i=1;while i<=5 {sw_byte(c,i);i=i+1;}
    let body=h_take(312);let pub=h_take(68);
    t_assert(sw_size(c)==234 && crypto_base64(data,234,body,312)==312
        && crypto_base64(data+43,51,pub,68)==68,"key encoding");
    let pem=h_cat3("-----BEGIN OPENSSH PRIVATE KEY-----\n",h_slice(body,312),"\n-----END OPENSSH PRIVATE KEY-----\n");
    let line=h_cat3("ssh-ed25519 ",h_slice(pub,68),"\n");
    if host {
        at_text("private/host",0x8180,pem);
        at_text("private/known",0x8180,h_cat("[hosts.test]:2222 ",line));
    }else {
        at_text("private/user",0x8180,pem);at_text("private/public",0x81a4,pem);
        at_text("private/link",0xa1ff,"user");at_text("authorized",0x81a4,line);
    }
    return 0;
}

fn at_args() {return h_args(at_builder,t_compiler,0,0,0,0);}
fn at_compile(name,source,socket) {
    let args=at_args();
    if socket {
        h_add(args,"--native-safety");h_add(args,"checked");
        h_add(args,"--native-allow");h_add(args,socket);
        if h_equal(socket,"socket:3") {h_add(args,"--native-allow");h_add(args,"socket:4");}
        h_add(args,"--native-allow");h_add(args,"clock");
        h_add(args,"--native-allow");h_add(args,"random");
    }
    h_add(args,source);h_add(args,"-o");h_add(args,t_binary);
    h_check(h_run(args),0,"");
    let p=h_read(t_binary);
    if socket {ta_headers(p,h_file_size);}
    else {ta_layout(p,h_file_size);}
    return ak_exe(name,p,h_file_size);
}
fn at_reject(text,output,why) {
    t_program(text);h_save(t_binary,"untouched");
    let p=h_check(h_run(h_args(at_builder,t_compiler,t_fixture,"-o",output,0)),1,0);
    t_assert(h_has(h_err(p),why),h_err(p));
    t_assert(h_equal(h_read(t_fixture),text) && h_equal(h_read(t_binary),"untouched"),"failed build changed input or output");
    return 0;
}
fn at_builder_tests() {
    at_reject("fn main(){return syscall(0x7fff,0,0,0,0,0,0);}",t_binary,"unsupported Linux syscall");
    at_reject("fn main(){return 0;}",t_fixture,"output aliases source");
    at_reject("import \"https://invalid.invalid/no.flex\";",t_binary,"local SSH import");
    at_reject("extend \"helper.flex\";",t_binary,"unsupported extension");
    at_reject("fn main(){return missing();}",t_binary,t_fixture);
    let lib=h_join(t_work,"helper.flex");
    h_save(lib,"import \"test.flex\";");
    at_reject("import \"helper.flex\";",t_binary,"circular import");
    h_save(lib,"fn bad(){return syscall // split call\n (9999,0,0,0,0,0,0);}");
    at_reject("import \"helper.flex\";fn main(){return bad();}",t_binary,"unsupported Linux syscall");
    let content="// syscall(9999,...) and import \"absent\";\nfn my_syscall(n){return syscall // comment\n (n,0,0,0,0,0,0);}";
    h_save(lib,content);
    at_reject("import \"helper.flex\";fn main(){return my_syscall(39);}",lib,"output aliases source");
    t_program("import \"helper.flex\";import \"./helper.flex\";import \"ssh/net.flex\";\nfn main(){return my_syscall(39)<2 || my_syscall(9999)!= -38 || load64(\"syscall(9999,\\\"\")!=0x286c6c6163737973;}");
    at_compile("probe",t_fixture,0);
    t_assert(h_equal(h_read(lib),content),"cross build changed a dependency");
    return 0;
}
fn at_proofs() {
    let args=h_args(t_compiler,"verify","tests/ssh/arm64-proof.flex","--no-trusted",
        "--defer-memory-aliases","--circuit-gates=524287");
    h_add(args,"--circuit-words=131072");
    let timeout=h_timeout;h_timeout=180000;
    let p=h_run(args);h_timeout=timeout;
    let report=h_cat(h_out(p),h_err(p));
    t_assert(!h_status(p) && h_has(report,"Verified roots: 9/9; trusted external assumptions: none"),report);
    h_print(1,"SSH ARM64 adapter contracts passed (9 roots, no trusted assumptions)\n");
    return 0;
}
fn suite(compiler) {
    tn_init(compiler);h_setenv("FLEXSCRIPT_LIB",h_absolute("libs"));
    at_proofs();
    at_builder=h_join(t_work,"build-ssh-arm64");
    h_compile(t_compiler,"scripts/build-ssh-arm64.flex",at_builder);
    h_elf(at_builder,1);
    ak_archive=h_buffer();ak_ino=0;
    at_builder_tests();
    h_ok(h_args(t_compiler,"--target","linux-arm64","tests/ssh/arm64-init.flex","-o",t_binary));
    let init=h_read(t_binary);ta_layout(init,h_file_size);ak_exe("init",init,h_file_size);
    at_compile("network","tests/ssh/arm64-network.flex",0);
    at_compile("checked","tests/native-safety/ssh.flex","socket:5");
    at_compile("client","libs/ssh/examples/client.flex",0);
    at_compile("flexssh-sandbox","libs/ssh/examples/launcher.flex",0);
    at_compile("flexssh-worker","libs/ssh/examples/worker.flex","socket:3");
    at_text("proc",0x41ed,"");at_text("etc",0x41ed,"");at_text("private",0x41c0,"");
    at_text("etc/hosts",0x81a4,"127.0.0.1 hosts.test\n");
    at_text("etc/passwd",0x81a4,"root:x:0:0:root:/private:/bin/sh\n");
    at_text("etc/resolv.conf",0x81a4,"nameserver 127.0.0.1\n");
    at_text("empty",0x81a4,"");at_key(0);at_key(1);
    ak_file("TRAILER!!!",0,"",0);
    let kernel=h_getenv("FLEXSCRIPT_ARM64_KERNEL");
    if kernel {ak_guest(kernel,"ARM64 SSH PASS");}
    else {h_print(1,"SKIP SSH guest execution (set FLEXSCRIPT_ARM64_KERNEL)\n");}
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
