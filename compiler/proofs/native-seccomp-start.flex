// The production startup and failure jump use a bounded byte writer.
// As in the ELF proofs, resolve the RIP-relative symbol to its target
// immediately, with the production four-byte displacement writer.
import "../native-guard.flex";
import "../seccomp-start.flex";

global output_size=0;
global baremetal_target=0;
global nx_failure=0;
global nx_entry=0;

fn emit(b) {store8(output_size,b);output_size=output_size+1;return 0;}
fn emit32(n) {emit(n);emit(n>>8);emit(n>>16);emit(n>>24);return 0;}
fn nx_ref(target) {
    nx_store_disp(output_size,output_size,target);
    output_size=output_size+4;
    return 0;
}
requires readable_bytes(p,4);
reads bytes(p,4);
pure;
fn sc_u32(p) {
    return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);
}
requires readable_bytes(p,4);
reads bytes(p,4);
pure;
fn sc_rip(p) {return p+4+((sc_u32(p)<<32)>>32);}

// Accept only TEST RAX,RAX followed by a near JNE.
fn sc_after_test(p,rc) {
    if sc_u32(p)!=0x0fc08548 || load8(p+4)!=133 {return -1;}
    if rc!=0 {return sc_rip(p+5);}
    return p+9;
}

requires writable_bytes(8192,77);
requires target>=12288 && target<=268435456;
requires count>=1 && count<=4096;
modifies output_size,nx_failure,bytes(8192,77);
ensures output_size==8192+77;
ensures (result==4096)==(priv!=0 || install!=0);
ensures (result==8192+77)==(priv==0 && install==0);
fn sc_prove_start(target,count,priv,install) {
    let p=8192;
    output_size=p;nx_failure=4096;
    ns_start(target,count);
    // mov edi,38; mov esi,1; clear edx, r10d and r8d; prctl
    assert load8(p)==191 && sc_u32(p+1)==38 && load8(p+5)==190 && sc_u32(p+6)==1;
    assert load64(p+10)==0xc03145d23145d231;
    assert load8(p+18)==184 && sc_u32(p+19)==157 && load8(p+23)==15 && load8(p+24)==5;
    // LEA loads the resolved pointer. Push it, then the zero-padded
    // count. RDX addresses the resulting 16-byte struct sock_fprog.
    assert (sc_u32(p+34)&0xffffff)==0x158d48 && sc_rip(p+37)==target;
    assert load8(p+41)==82 && load8(p+42)==104 && sc_u32(p+43)==count;
    assert sc_u32(p+47)==0xbfe28948 && sc_u32(p+51)==1;
    assert load8(p+55)==49 && load8(p+56)==246;
    assert load8(p+57)==184 && sc_u32(p+58)==317 && load8(p+62)==15 && load8(p+63)==5;
    assert sc_u32(p+64)==0x10c48348; // add rsp,16 restores the entry stack
    let next=sc_after_test(p+25,priv);
    if next!=p+34 {return next;}
    return sc_after_test(p+68,install);
}
