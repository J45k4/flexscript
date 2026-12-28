// Run the exact ELF used by a cross-target proof against the restricted
// interpreter. Full-system ARM64 runs use the same pair of images in initramfs.
import "native-semantics.flex";
import "arm64-guest.flex";
import "../../compiler/proofs/native-semantics/validate.flex";
import "../../compiler/proofs/arm64-semantics/validate.flex";

global li_kernel=0;
global li_qemu=0;
global li_size=0;

fn li_init(compiler) {
    tn_init(compiler);tn_proof_timeout();
    li_kernel=h_getenv("FLEXSCRIPT_ARM64_KERNEL");
    li_qemu=ta_user_emulator();
    return 0;
}
fn li_build(mode,checked,source,driver) {
    return li_compile(mode,checked,source,driver,0);
}
fn li_compile(mode,checked,source,driver,prior_calls) {
    let arm=h_equal(mode,"arm64");
    let abi="raw";if checked {abi="checked";}
    h_print(1,h_cat3(mode," ",h_cat(abi," ")));
    let args=h_args(t_compiler,"--native-safety",abi,0,0,0);
    if checked {h_add(args,"--native-allow");h_add(args,"write:1");}
    if arm {h_add(args,"--target");h_add(args,"linux-arm64");}
    else {h_add(args,"--native-pipeline");h_add(args,mode);}
    t_program(h_cat3(source,"\n",driver));
    h_add(args,t_fixture);h_add(args,"-o");h_add(args,t_binary);h_ok(args);
    let image=h_read(t_binary);li_size=h_file_size;
    if arm {av_bind(image,li_size,checked);}
    else if checked {nt_bind_site(image,li_size,prior_calls);}
    else {nt_bind(image,li_size);}
    return image;
}
fn li_execute(index,arm,checked,image,expected) {
    if arm && li_kernel {
        let id=h_int(index);let prefix="r";
        if checked {prefix="c";}
        else {h_save_bytes(h_join(t_work,h_cat("v",id)),expected,4096,384);}
        h_save_bytes(h_join(t_work,h_cat(prefix,id)),image,li_size,384);
    }
    if !arm || (!checked && li_qemu) {
        let run=h_args(t_binary,0,0,0,0,0);
        if arm {run=h_args(li_qemu,t_binary,0,0,0,0);}
        let child=h_ok(run);
        t_assert(h_size(load64(child+16))==4096 && h_bytes(h_out(child),expected,4096),
            "linked result vector differs from the interpreter");
    }
    return 0;
}
