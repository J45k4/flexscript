import "arm64-checked-control.flex";
import "../seccomp-filter.flex";

// X8 holds the full syscall word. X0-X5 are in Linux argument order.
// All syscall numbers here are AArch64 Linux numbers. An unlisted call
// or a failed scalar check returns -EPERM without using a guest address.
fn am_case(number) {am_cmp_imm(8,number);return a64_cond(1);}
fn am_sysret() {am_svc();return am_ret();}
fn am_fd_miss() {return a64_ins(arm64_word_branch(am_deny-output_size,0));}
fn am_descriptor(reg,table) {
    let n=ns_table_count(table);let i=0;
    while i<n {
        am_fd_case(reg,load64(table+8+i*8),n-i);
        i=i+1;
    }
    return am_fd_miss();
}
fn am_buffer(handle,width) {
    am_compare(width,31);let empty=a64_cond(0);
    am_span(handle,width);am_sysret();
    a64_patch_cond(empty,output_size);
    am_imm(handle,0);return am_sysret();
}
fn am_io(number,table) {
    if !table {return 0;}
    let other=am_case(number);am_descriptor(0,table);
    if number==57 {am_sysret();}
    else if number==210 {
        am_cmp_imm(1,2);am_reject(8);am_sysret(); // shutdown how <= 2
    }else {
        if number==206 || number==207 {am_peer(number==206);}
        am_buffer(1,2);
    }
    return a64_patch_cond(other,output_size);
}
fn am_control(cmd,arg) {
    am_cmp_imm(1,cmd);let other=a64_cond(1);
    am_cmp_imm(2,arg);am_reject(1);am_sysret();
    return a64_patch_cond(other,output_size);
}
fn am_ppoll_begin() {
    am_cmp_imm(1,1);am_reject(1);               // one pollfd
    am_compare(2,31);am_reject(0);              // finite timeout required
    am_compare(3,31);am_reject(1);              // null signal mask
    am_cmp_imm(4,8);am_reject(1);               // kernel sigset size
    am_imm(6,8);am_span(0,6);
    return am_word(0,9,0,0);
}
fn am_ppoll_end() {
    a64_ins(0x79400809);                        // LDRH w9,[x0,#4]
    am_imm(10,0xfffa);a64_ins(0xea0a013f);am_reject(1); // POLLIN | POLLOUT
    am_imm(6,16);am_span(2,6);
    am_xy(0,9,2,0);am_wide(10,2147483647);am_compare(9,10);am_reject(8);
    am_xy(0,9,2,8);am_wide(10,1000000000);am_compare(9,10);am_reject(2);
    return am_sysret();
}
fn am_clock_code() {
    am_cmp_imm(0,1);am_reject(8);
    am_imm(6,16);am_span(1,6);return am_sysret();
}
fn am_random_code() {
    am_cmp_imm(2,1);am_reject(8);return am_buffer(0,1);
}
