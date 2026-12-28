// Linux x86-64 and AArch64 classic BPF. Each little-endian sock_filter is one word
// containing u16 code, u8 jt, u8 jf and u32 k. All jumps are forward.
fn ns_ld(offset) {return (offset<<32)|0x20;} // LD W ABS
fn ns_jeq(k,yes,no) {return (k<<32)|(no<<24)|(yes<<16)|0x15;}
fn ns_ret(allow) {
    if allow {return (0x7fff0000<<32)|6;} // SECCOMP_RET_ALLOW
    return (0x00050001<<32)|6;            // SECCOMP_RET_ERRNO | EPERM
}

// Load and require one 32-bit word. A mismatch terminates immediately.
fn ns_require(p,offset,k) {
    store64(p,ns_ld(offset));
    store64(p+8,ns_jeq(k,1,0));
    store64(p+16,ns_ret(0));
    return p+24;
}
fn ns_arg(p,index,k) {
    // seccomp_data.args begins at 16. Test both halves even for arguments
    // that the Linux syscall handler would silently truncate to an int.
    let offset=16+index*8;
    p=ns_require(p,offset,k);
    return ns_require(p,offset+4,k>>32);
}
// Reject a nonzero high word and then a disallowed low word. Use
// unsigned JGT (0x25) for bounds and JSET (0x45) for forbidden flags.
fn ns_restrict(p,index,op,k) {
    let offset=16+index*8;
    p=ns_require(p,offset+4,0);
    store64(p,ns_ld(offset));
    store64(p+8,(k<<32)|(1<<24)|op);
    store64(p+16,ns_ret(0));
    return p+24;
}
fn ns_action(p,nr,allow) {
    store64(p,ns_jeq(nr,0,1));
    store64(p+8,ns_ret(allow));
    return p+16;
}
fn ns_optional(p,nr,index,allow) {
    store64(p,ns_jeq(nr,0,7));
    p=ns_restrict(p+8,index,0x25,1);
    store64(p,ns_ret(allow));
    return p+8;
}
fn ns_prefix(p,clock,random) {
    p=ns_require(p,4,0xc000003e); // AUDIT_ARCH_X86_64
    // Leave the full syscall number in A on every nonmatching path.
    // Exact comparisons also exclude every __X32_SYSCALL_BIT number.
    store64(p,ns_ld(0));p=p+8;
    p=ns_action(p,60,1);       // exit
    p=ns_action(p,231,1);      // exit_group
    p=ns_action(p,11,1);       // munmap
    p=ns_optional(p,228,0,clock);   // CLOCK_REALTIME or CLOCK_MONOTONIC
    return ns_optional(p,318,2,random); // flags 0 or GRND_NONBLOCK
}
fn ns_mmap(p) {return ns_mmap_rule(p,9);}
fn ns_mmap_rule(p,nr) {
    // A nonmatch skips five 64-bit tests and the final ALLOW.
    store64(p,ns_jeq(nr,0,31));
    p=ns_arg(p+8,0,0);
    p=ns_arg(p,2,3);  // PROT_READ | PROT_WRITE
    p=ns_arg(p,3,34); // MAP_PRIVATE | MAP_ANONYMOUS
    p=ns_arg(p,4,-1);
    p=ns_arg(p,5,0);
    store64(p,ns_ret(1));
    return p+8;
}

// Check the count here. Only the wrapper can inspect the descriptor
// inside the caller's pollfd, since seccomp cannot dereference pointers.
fn ns_poll(p,sockets) {
    if !sockets {return p;}
    store64(p,ns_jeq(7,0,13));
    p=ns_arg(p+8,1,1);
    p=ns_restrict(p,2,0x25,2147483647); // nonnegative int timeout
    store64(p,ns_ret(1));
    return p+8;
}

// Each command match must have the paired argument. Success skips this
// DENY, the remaining pairs and the fallback DENY to reach the fd check.
fn ns_command(p,cmd,arg,remaining) {
    store64(p,ns_jeq(cmd,0,3));
    store64(p+8,ns_ld(32));
    store64(p+16,ns_jeq(arg,2+remaining*4,0));
    store64(p+24,ns_ret(0));
    return p+32;
}
fn ns_fcntl(p) {
    p=ns_require(p,28,0); // high half of command
    p=ns_require(p,36,0); // high half of argument
    store64(p,ns_ld(24));
    p=ns_command(p+8,3,0,2);  // F_GETFL
    p=ns_command(p,4,2050,1); // F_SETFL O_RDWR | O_NONBLOCK
    p=ns_command(p,2,1,0);    // F_SETFD FD_CLOEXEC
    store64(p,ns_ret(0));
    return p+8;
}

// Each descriptor rule ends in n JEQs, DENY, ALLOW. Jump distances are
// relative to the next instruction. The largest skip is 128+26=154.
fn ns_fd_header(p,nr,n) {
    if nr==44 || nr==45 || nr==206 || nr==207 {
        store64(p,ns_jeq(nr,0,n+24));
        p=ns_arg(p+8,4,0); // sendto/recvfrom on a connected socket only
        p=ns_arg(p,5,0);
        if nr==44 || nr==206 {p=ns_restrict(p,3,0x45,~0x4040);} // DONTWAIT, NOSIGNAL
        else {p=ns_restrict(p,3,0x45,~0x162);} // PEEK, TRUNC, DONTWAIT, WAITALL
    }else if nr==48 || nr==210 {
        store64(p,ns_jeq(nr,0,n+12));
        p=ns_restrict(p+8,1,0x25,2); // SHUT_RD, SHUT_WR, SHUT_RDWR
    }else if nr==72 || nr==25 {
        store64(p,ns_jeq(nr,0,n+26));
        p=ns_fcntl(p+8);
    }else {
        store64(p,ns_jeq(nr,0,n+6));p=p+8;
    }
    p=ns_require(p,20,0);
    store64(p,ns_ld(16));
    return p+8;
}

requires n>=1 && n<=128 && i>=0 && i<n;
requires writable_bytes(p,8);
reads bytes(p,8);
modifies bytes(p,8);
ensures (load64(p)&65535)==0x15 && ((load64(p)>>24)&255)==0;
ensures i+1+((load64(p)>>16)&255)==n+1;
ensures ((load64(p)>>32)&0xffffffff)==(fd&0xffffffff);
fn ns_fd_choice(p,fd,n,i) {
    store64(p,ns_jeq(fd,n-i,0));
    return 0;
}

requires n>=1 && n<=128;
requires readable_bytes(fds,n*8);
requires writable_bytes(p,n*8);
reads bytes(fds,n*8),bytes(p,n*8);
modifies bytes(p,n*8);
ensures result==p+n*8;
fn ns_fd_choices(p,fds,n) {
    let i=0;
    invariant i>=0 && i<=n;
    invariant readable_bytes(fds,n*8);
    invariant writable_bytes(p,n*8);
    decreases n-i;
    while i<n {
        ns_fd_choice(p+i*8,load64(fds+i*8),n,i);
        i=i+1;
    }
    return p+n*8;
}
fn ns_fd_end(p) {
    store64(p,ns_ret(0));
    store64(p+8,ns_ret(1));
    return p+16;
}
fn ns_rule(p,nr,table,n) {
    if !n {return p;}
    p=ns_fd_header(p,nr,n);
    p=ns_fd_choices(p,table+8,n);
    return ns_fd_end(p);
}
fn ns_table_count(table) {if !table {return 0;}return load64(table);}
fn ns_valid_count(n) {return n>=0 && n<=128;}

// Check the count before emission, then compare the actual cursor
// against it. The largest filter fits in 12 KiB and below BPF_MAXINSNS.
fn ns_length(r,w,s) {
    if !ns_valid_count(r) || !ns_valid_count(w) || !ns_valid_count(s) {return 0;}
    let size=59+r+w+5*s; // prefix, mmap, final denial and descriptor comparisons
    if r {size=size+7;}
    if w {size=size+7;}
    if s {size=size+2*25+13+7+27+14;} // send/recv, shutdown, close, fcntl, poll
    return size;
}
fn ns_filter(p,readers,writers,sockets,clock,random) {
    let r=ns_table_count(readers);
    let w=ns_table_count(writers);
    let s=ns_table_count(sockets);
    let count=ns_length(r,w,s);
    if !count || count>1080 {return 0;}
    let q=ns_prefix(p,clock,random);
    q=ns_mmap(q);
    q=ns_rule(q,0,readers,r);
    q=ns_rule(q,1,writers,w);
    q=ns_rule(q,44,sockets,s);
    q=ns_rule(q,45,sockets,s);
    q=ns_rule(q,48,sockets,s);
    q=ns_rule(q,3,sockets,s);
    q=ns_rule(q,72,sockets,s);
    q=ns_poll(q,s);
    store64(q,ns_ret(0)); // default, including x32 and unknown syscall IDs
    if q+8-p!=count*8 {return 0;}
    return count;
}
