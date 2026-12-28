// Linux AArch64 classic BPF. The two Linux targets share grant storage,
// scalar and descriptor comparisons and the deny-by-default return action.
import "../seccomp-filter.flex";

fn am_prefix(p,clock,random) {
    p=ns_require(p,4,0xc00000b7); // AUDIT_ARCH_AARCH64
    store64(p,ns_ld(0));p=p+8;
    p=ns_action(p,93,1);         // exit
    p=ns_action(p,94,1);         // exit_group
    p=ns_action(p,215,1);        // munmap
    p=ns_optional(p,113,0,clock);
    return ns_optional(p,278,2,random);
}
fn am_ppoll_rule(p,sockets) {
    if !sockets {return p;}
    // ppoll(pollfd,1,timespec,NULL,sizeof(kernel_sigset_t)). The wrapper
    // checks both memory spans, the descriptor, event mask and timeout.
    store64(p,ns_jeq(73,0,19));
    p=ns_arg(p+8,1,1);
    p=ns_arg(p,3,0);
    p=ns_arg(p,4,8);
    store64(p,ns_ret(1));
    return p+8;
}
fn am_length(r,w,s) {
    let count=ns_length(r,w,s);
    if count && s {return count+6;} // ppoll uses three exact argument checks
    return count;
}
fn am_filter(p,readers,writers,sockets,clock,random) {
    let r=ns_table_count(readers);
    let w=ns_table_count(writers);
    let s=ns_table_count(sockets);
    let count=am_length(r,w,s);
    if !count || count>1086 {return 0;}
    let q=am_prefix(p,clock,random);
    q=ns_mmap_rule(q,222);
    q=ns_rule(q,63,readers,r);
    q=ns_rule(q,64,writers,w);
    q=ns_rule(q,206,sockets,s);
    q=ns_rule(q,207,sockets,s);
    q=ns_rule(q,210,sockets,s);
    q=ns_rule(q,57,sockets,s);
    q=ns_rule(q,25,sockets,s);
    q=am_ppoll_rule(q,s);
    store64(q,ns_ret(0));
    if q+8-p!=count*8 {return 0;}
    return count;
}
