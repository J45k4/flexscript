import "seccomp-filter.flex";
import "seccomp-start.flex";

// Compiler-side grants. A descriptor table is a count and up to 128
// distinct, nonnegative Linux int values. Socket calls share one table.
global ns_readers=0;
global ns_writers=0;
global ns_sockets=0;
global ns_clock=0;
global ns_random=0;

fn ns_table(nr) {
    if nr==0 {return ns_readers;}
    if nr==1 {return ns_writers;}
    if nr==3 || nr==7 || nr==44 || nr==45 || nr==48 || nr==72 {return ns_sockets;}
    return 0;
}
fn ns_count(nr) {
    if nr==228 {return ns_clock;}
    if nr==318 {return ns_random;}
    return ns_table_count(ns_table(nr));
}
fn ns_fds(nr) {
    let table=ns_table(nr);
    if !table {return 0;}
    return table+8;
}
fn ns_fd(nr,i) {
    let fds=ns_fds(nr);
    if !fds || i<0 || i>=ns_count(nr) {return -1;}
    return load64(fds+i*8);
}

fn ns_add(table,fd) {
    if !table {
        table=alloc(129*8);
        if table<=0 {fail("cannot allocate native descriptor grants");}
        store64(table,0);
    }
    let n=load64(table);
    let i=0;
    while i<n {
        if load64(table+8+i*8)==fd {return table;}
        i=i+1;
    }
    if !ns_valid_count(n+1) {fail("too many --native-allow descriptors (maximum 128 per kind)");}
    store64(table+8+n*8,fd);
    store64(table,n+1);
    return table;
}
fn ns_number(text) {
    if !load8(text) {fail("missing --native-allow descriptor");}
    let fd=0;
    while load8(text) {
        let d=load8(text)-48;
        if d<0 || d>9 || fd>214748364 || (fd==214748364 && d>7) {
            fail("expected --native-allow descriptor in 0..2147483647");
        }
        fd=fd*10+d;
        text=text+1;
    }
    return fd;
}
fn ns_allow(value) {
    let n=length(value);
    if equal(value,n,"stdio",5) {
        ns_readers=ns_add(ns_readers,0);
        ns_writers=ns_add(ns_writers,1);
        ns_writers=ns_add(ns_writers,2);
    }else if equal(value,n,"clock",5) {ns_clock=1;}
    else if equal(value,n,"random",6) {ns_random=1;}
    else if n>=5 && equal(value,5,"read:",5) {ns_readers=ns_add(ns_readers,ns_number(value+5));}
    else if n>=6 && equal(value,6,"write:",6) {ns_writers=ns_add(ns_writers,ns_number(value+6));}
    else if n>=7 && equal(value,7,"socket:",7) {ns_sockets=ns_add(ns_sockets,ns_number(value+7));}
    else {fail("expected --native-allow stdio, read:N, write:N, socket:N, random or clock");}
    return 0;
}

fn ns_install() {
    let p=alloc(12288);
    if p<=0 {fail("cannot allocate native seccomp filter");}
    let n=ns_filter(p,ns_readers,ns_writers,ns_sockets,ns_clock,ns_random);
    if n<=0 || n>1080 {fail("invalid native seccomp filter size");}
    let symbol=nx_copy(p,n*8);
    syscall(11,p,12288,0,0,0,0);
    return ns_start(symbol,n);
}
