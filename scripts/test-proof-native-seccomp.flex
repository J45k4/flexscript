// Build with Flexscript and pass the compiler(s) under test as arguments.
// The raw kernel probe gets the bytes referenced by the checked program's
// startup, independently of the compiler's internal policy representation.
import "lib/native-proofs.flex";
import "lib/seccomp-test.flex";

fn ps_grant(args,value) {h_add(args,"--native-allow");h_add(args,value);return 0;}
fn ps_args(mode,full) {
    let args=h_args(t_compiler,"--native-safety","checked",0,0,0);
    if mode&1 {ps_grant(args,"stdio");}
    if full {
        // Fill all three lists. Put the live FDs at the last comparisons.
        let i=0;
        while i<127 {
            if i<125 {
                ps_grant(args,h_cat("read:",h_int(1000+i)));
                ps_grant(args,h_cat("write:",h_int(2000+i)));
            }
            ps_grant(args,h_cat("socket:",h_int(3000+i)));
            i=i+1;
        }
        ps_grant(args,"read:2147483647");
    }
    if mode&2 {ps_grant(args,"socket:21");}
    if mode&4 {ps_grant(args,"read:19");ps_grant(args,"write:20");}
    if mode&8 {ps_grant(args,"clock");}
    if mode&16 {ps_grant(args,"random");}
    if full {
        // Idempotence at capacity, including decimal leading zeroes.
        ps_grant(args,"stdio");ps_grant(args,"read:019");
        ps_grant(args,"socket:21");ps_grant(args,"write:20");
    }
    return args;
}
fn ps_compile(args,status) {
    h_add(args,t_fixture);h_add(args,"-o");h_add(args,t_binary);
    let p=h_check(h_run(args),status,"");
    if status {t_assert(h_has(h_err(p),"--native-allow"),h_err(p));}
    else {t_assert(!h_len(h_err(p)),h_err(p));}
    return 0;
}

fn ps_reject() {
    let bad=h_args("","read:","read:-1","write:+1","socket:1x","stdio:1");
    h_add(bad,"read: 3");h_add(bad,"write:2147483648");h_add(bad,"socket:18446744073709551616");
    h_add(bad,"read:0x10");h_add(bad,"clock,random");h_add(bad,"network");
    let i=0;
    while i<h_count(bad) {
        let mark=h_mark();
        let args=ps_args(0,0);ps_grant(args,h_at(bad,i));ps_compile(args,1);
        h_reset(mark);i=i+1;
    }
    let large=ps_args(31,1);ps_grant(large,"socket:999");ps_compile(large,1);
    return 0;
}

fn ps_sweep(p,n,mode) {
    let d=h_take(64);
    let nr=0;
    while nr<1024 {
        h_zero(d,64);
        let allow=nr==60 || nr==231 || nr==11;
        if nr==9 {
            store64(d+24,4096);store64(d+32,3);store64(d+40,34);store64(d+48,-1);allow=1;
        }else if nr==0 || nr==1 {store64(d+16,19+nr);allow=mode&4;}
        else if nr==44 || nr==45 || nr==48 || nr==3 || nr==72 {
            store64(d+16,21);if nr==72 {store64(d+24,3);}
            allow=mode&2;
        }else if nr==7 {store64(d+24,1);allow=mode&2;}
        else if nr==228 {allow=mode&8;}
        else if nr==318 {allow=mode&16;}
        let expected=0x50001;if allow {expected=0x7fff0000;}
        store64(d,nr|(0xc000003e<<32));
        if ps_eval(p,n,d)!=expected {return nr;}
        store64(d,nr|0x40000000|(0xc000003e<<32));
        if ps_eval(p,n,d)!=0x50001 {return nr|0x40000000;}
        store64(d,nr|(0x40000003<<32));
        if ps_eval(p,n,d)!=0x50001 {return nr|(1<<32);}
        nr=nr+1;
    }
    return -1;
}

// Check every entry, including INT_MAX in the full policy. A hit in
// another descriptor list must confer no permission.
fn ps_member(p,n,d,nr,fd,expected) {
    h_zero(d,64);store64(d,nr|(0xc000003e<<32));store64(d+16,fd);
    if nr==72 {store64(d+24,3);}
    let action=0x50001;if expected {action=0x7fff0000;}
    return ps_eval(p,n,d)==action;
}
fn ps_lists(p,n,readers,writers,sockets,full) {
    let d=h_take(64);
    let socket=h_args(3,44,45,48,72,0);
    let i=0;
    while i<=128 {
        let r=1000+3*i;let w=2000+5*i;let s=3000+7*i;
        if full {
            r=1000+i;w=2000+i;s=3000+i;
            if i==125 {r=0;w=1;}
            if i==126 {r=2147483647;w=2;}
            if i==127 {r=19;w=20;s=21;}
        }
        if !ps_member(p,n,d,0,r,i<readers) || !ps_member(p,n,d,1,w,i<writers) ||
            !ps_member(p,n,d,0,w,0) || !ps_member(p,n,d,1,r,0) ||
            !ps_member(p,n,d,0,(1<<32)+r,0) || !ps_member(p,n,d,1,(1<<32)+w,0) {return 0;}
        let j=0;
        while j<h_count(socket) {
            let nr=h_at(socket,j);
            if !ps_member(p,n,d,nr,s,i<sockets) || !ps_member(p,n,d,nr,r,0) ||
                !ps_member(p,n,d,nr,w,0) || !ps_member(p,n,d,nr,(1<<32)+s,0) {return 0;}
            j=j+1;
        }
        i=i+1;
    }
    return 1;
}

fn ps_start(image,size) {
    t_assert(size>=8192 && load64(image+56)==4,"expected a static checked PIE");
    let end=4096+load64(image+64+56+32);
    t_assert(end>4096 && end<size,"bad code segment");
    let at=4096;
    while at<=end-77 {
        if load64(image+at)==0x0001be00000026bf &&
            (load64(image+at+18)&0xffffffffffffff)==0x050f0000009db8 &&
            (load64(image+at+57)&0xffffffffffffff)==0x050f0000013db8 {return at;}
        at=at+1;
    }
    h_die("missing seccomp startup in checked executable");
    return 0;
}
fn ps_filter(image,size,at,count) {
    let start=at+41+((load64(image+at+37)<<32)>>32);
    let data=load64(image+64+2*56+8);
    t_assert(count>0 && count<=4096 && data>=8192 && start>=data && start<=size-count*8,
        "seccomp program must fit in the file-backed data segment");
    return image+start;
}

// Each list visits every length 0..128 once. The multipliers are
// coprime to 129, so the three counts vary in different orders.
fn ps_sizes() {
    let modes=h_args("ir","legacy-ir","direct","registers",0,0);
    let r=0;
    while r<=128 {
        let mark=h_mark();
        let w=(31*r+97)%129;let s=(127*r+11)%129;
        let args=ps_args(0,0);
        h_add(args,"--native-pipeline");h_add(args,h_at(modes,r%4));
        let i=0;
        while i<128 {
            if i<s {ps_grant(args,h_cat("socket:",h_int(3000+7*i)));}
            if i<r {ps_grant(args,h_cat("read:",h_int(1000+3*i)));}
            if i<w {ps_grant(args,h_cat("write:",h_int(2000+5*i)));}
            i=i+1;
        }
        ps_compile(args,0);
        h_check(h_run(h_args(t_binary,0,0,0,0,0)),42,"");
        let image=h_read(t_binary);let size=h_file_size;
        let at=ps_start(image,size);
        let n=load64(image+at+43)&0xffffffff;
        let p=ps_filter(image,size,at,n);
        let expected=59;
        if r {expected=expected+7+r;}
        if w {expected=expected+7+w;}
        if s {expected=expected+111+5*s;}
        t_assert(n==expected,h_cat("incorrect filter length in case ",h_int(r)));
        t_assert(ps_lists(p,n,r,w,s,0),h_cat("incorrect descriptor membership in case ",h_int(r)));
        h_reset(mark);r=r+1;
    }
    return 0;
}
fn ps_fault(image,size,at,invalid) {
    // Either give Linux an invalid argument for a real error, or replace
    // mov eax,NR / syscall with mov eax,1 / nop / nop for a positive result.
    let original=load64(image+at);
    if invalid {store64(image+at,original&0xffffffff00000000);}
    else {store64(image+at,(original&0xff00000000000000)|0x909000000001b8);}
    h_save_bytes(t_binary,image,size,448);
    h_check(h_run(h_args(t_binary,0,0,0,0,0)),127,"");
    store64(image+at,original);
    t_checks=t_checks+1;
    return 0;
}
fn ps_image(probe,mode,full,pipeline) {
    let mark=h_mark();
    let args=ps_args(mode,full);
    h_add(args,"--native-pipeline");h_add(args,pipeline);
    ps_compile(args,0);
    h_check(h_run(h_args(t_binary,0,0,0,0,0)),42,"");
    let image=h_read(t_binary);let size=h_file_size;
    let at=ps_start(image,size);
    let count=load64(image+at+43)&0xffffffff;
    let p=ps_filter(image,size,at,count);
    if full {
        t_assert(count==1080,"unexpected maximum filter length");
        t_assert(ps_lists(p,count,128,128,128,1),"incorrect descriptor membership in maximum filter");
    }
    let mismatch=ps_sweep(p,count,mode);
    t_assert(mismatch== -1,h_cat("unexpected BPF decision on syscall ",h_int(mismatch)));
    let path=h_join(t_work,"filter");
    h_save_bytes(path,p,count*8,384);
    let child=h_run(h_args(probe,path,h_int(mode),0,0,0));
    if h_status(child)==7 {h_die("host policy blocks sendto on a local socket pair before seccomp installation");}
    if h_status(child) {h_print(2,h_cat3("raw kernel probe, mode ",h_int(mode),"\n"));}
    h_check(child,0,"");t_checks=t_checks+1;
    if !mode {
        ps_fault(image,size,at+6,1);ps_fault(image,size,at+43,1); // zero prctl flag and filter length
        ps_fault(image,size,at+18,0);ps_fault(image,size,at+57,0);
    }
    h_reset(mark);
    return 0;
}
fn ps_kernel() {
    t_program("fn main(){return 42;}");
    let probe=h_join(t_work,"kernel");
    h_compile(t_compiler,"tests/native-seccomp/kernel.flex",probe);
    ps_reject();
    ps_image(probe,0,0,"ir");ps_image(probe,1,0,"direct");
    ps_image(probe,2,0,"registers");ps_image(probe,4,0,"legacy-ir");
    ps_image(probe,8,0,"direct");ps_image(probe,16,0,"registers");
    ps_image(probe,31,0,"legacy-ir");ps_image(probe,31,1,"ir");
    ps_sizes();
    h_print(1,"Checked ELF seccomp filters passed classic BPF and raw kernel tests\n");
    return 0;
}

fn ps_roots() {
    let mark=h_mark();
    let out=tn_verify("compiler/proofs/native-seccomp.flex",0);
    h_print(1,out);
    let roots=h_args("sc_prove_prefix","sc_prove_mmap","sc_prove_read","sc_prove_send",
        "sc_prove_poll","sc_prove_fcntl");
    h_add(roots,"sc_prove_write");h_add(roots,"sc_prove_close");
    h_add(roots,"sc_prove_receive");h_add(roots,"sc_prove_choice");h_add(roots,"sc_prove_end");h_add(roots,"sc_prove_default");
    h_add(roots,"ns_fd_choice");h_add(roots,"ns_fd_choices");h_add(roots,"sc_prove_start");
    h_add(roots,"sc_prove_shutdown");h_add(roots,"sc_prove_length");h_add(roots,"sc_prove_io_rule");
    h_add(roots,"sc_prove_connected_rule");h_add(roots,"sc_prove_shutdown_rule");h_add(roots,"sc_prove_fcntl_rule");
    h_add(roots,"sc_u32");h_add(roots,"sc_rip");h_add(roots,"nx_store_disp");
    tn_expect_roots(out,roots);
    h_reset(mark);
    return 0;
}

// Verify only disposable source copies. A parse error, proof budget
// exhaustion or counterexample in an unrelated root cannot pass.
fn ps_change(profile,module,before,after,root) {
    let mark=h_mark();
    let source=h_read(h_join("compiler",module));
    t_assert(h_has(source,before),h_cat("missing mutation site in ",module));
    h_save(h_join(t_work,module),h_replace(source,before,after));
    let proofs=h_read(h_join("compiler/proofs",profile));
    h_save(t_fixture,h_replace(proofs,"import \"../","import \""));
    let out=tn_verify(t_fixture,1);
    tn_reproduced(out,root);
    h_print(1,h_cat3("Replayed ",root,"\n"));
    h_reset(mark);
    return 0;
}
fn ps_replays() {
    h_save(h_join(t_work,"seccomp-words.flex"),h_read("compiler/proofs/seccomp-words.flex"));
    let profile="native-seccomp-bpf.flex";let filter="seccomp-filter.flex";
    ps_change(profile,filter,"0xc000003e","0x40000003","sc_prove_prefix");
    ps_change(profile,filter,"p=ns_arg(p,3,34);","p=ns_arg(p,3,33);","sc_prove_mmap");
    ps_change(profile,filter,"p=ns_require(p,20,0);","p=ns_require(p,20,1);","sc_prove_read");
    ps_change(profile,filter,"p=ns_arg(p+8,4,0);","p=ns_arg(p+8,5,0);","sc_prove_send");
    ps_change(profile,filter,"~0x162","~0x163","sc_prove_receive");
    ps_change(profile,filter,"~0x4040","~0x4041","sc_prove_send");
    ps_change(profile,filter,"p+8,1,0x25,2","p+8,1,0x25,3","sc_prove_shutdown");
    ps_change(profile,filter,"ns_arg(p+8,1,1)","ns_arg(p+8,1,2)","sc_prove_poll");
    ps_change(profile,filter,"ns_command(p,4,2050,1)","ns_command(p,4,2,1)","sc_prove_fcntl");
    ps_change(profile,filter,"ns_jeq(fd,n-i,0)","ns_jeq(fd,n-i-1,0)","ns_fd_choice");
    ps_change(profile,filter,"store64(q,ns_ret(0))","store64(q,ns_ret(1))","sc_prove_default");
    ps_change("native-seccomp-layout.flex",filter,"n>=0 && n<=128","n>=0 && n<=129","sc_prove_length");
    h_save(h_join(t_work,"native-guard.flex"),h_read("compiler/native-guard.flex"));
    h_save(h_join(t_work,"native-layout.flex"),h_read("compiler/native-layout.flex"));
    profile="native-seccomp-start.flex";filter="seccomp-start.flex";
    ps_change(profile,filter,"emit32(38)","emit32(39)","sc_prove_start");
    ps_change(profile,filter,"nx_abort_if(133)","nx_abort_if(132)","sc_prove_start");
    return 0;
}

fn suite(compiler) {
    tn_init(compiler);
    ps_kernel();
    let timeout=tn_proof_timeout();
    ps_roots();ps_replays();
    h_timeout=timeout;
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
