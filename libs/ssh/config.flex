// Native Linux x86-64 OpenSSH-style client configuration. No process
// environment, shell, command execution, public-key reads or network I/O.
import "config-expand.flex";

// Linux x86-64 struct stat. Require a singly linked, owner-readable
// regular file owned by root or the effective user. No special bits or
// group/other writes. Empty configurations are valid.
fn scfg_file_meta(st,uid) {
    let mode=cr_load32le(st+24);let owner=cr_load32le(st+28);
    let n=load64(st+48);
    return uid>=0 && uid<=0xffffffff && (owner==uid || !owner)
        && (mode&0xff12)==0x8100 && load64(st+16)==1 && n>=0 && n<=1048576;
}
fn scfg_read(c,fd,uid,before) {
    let st=scfg_buf(c);
    if syscall(5,fd,st,0,0,0,0) || !scfg_file_meta(st,uid) || !crypto_equal(st,before,32) {return 0;}
    let n=load64(st+48);
    let data=cr_alloc(n+1);if !data {return 0;}
    let ok=shost_read(fd,data,n) && !syscall(5,fd,st+144,0,0,0,0)
        && scfg_file_meta(st+144,uid) && shost_file_stable(st,n) && scfg_scan(c,data,n);
    cr_free(data,n+1);
    return ok;
}
fn scfg_open(c,dir,leaf,uid,st,optional) {
    // Check type and ownership before opening a potentially special file.
    // A name disappearing after this check is an error, even for defaults.
    let r=syscall(262,dir,leaf,st,256,0,0); // AT_SYMLINK_NOFOLLOW
    if r {return optional && r== -2;}
    if !scfg_file_meta(st,uid) {return 0;}
    // O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY.
    let fd=syscall(257,dir,leaf,0xa0900,0,0,0);
    if fd<0 {return 0;}
    let ok=scfg_read(c,fd,uid,st);
    return !syscall(3,fd,0,0,0,0,0) && ok;
}
fn scfg_file(c,path) {
    let optional=!path;
    if optional {path="~/.ssh/config";}
    let n=scfg_len(path,4096);
    if n<=0 || !scfg_clean(path,n) {return 0;}
    if n==4 && crypto_equal(path,"none",4) {return 1;}
    let out=scfg_buf(c);
    if load8(path)==126 {
        let at=scfg_prefix(c,path,n,out);
        n=scfg_append(out,4096,at,path+1);
        if n<=0 {return 0;}
    }else {scfg_save(out,path,n);}
    let leaf=scfg_leaf(out,n);if !load8(leaf) {return 0;}
    let uid=syscall(107,0,0,0,0,0,0);
    let st=c+2432; // uname workspace is unused until path expansion
    let dir=scfg_parent(out,leaf,uid,st);
    if dir<0 {return optional && dir== -2;}
    let ok=scfg_open(c,dir,leaf,uid,st,optional);
    return !syscall(3,dir,0,0,0,0,0) && ok;
}
fn scfg_alias(c,alias) {
    let n=scfg_len(alias,256);
    if scfg_bracketed(alias,n,c+112) {alias=alias+1;n=n-2;}
    if !scfg_name(alias,n,c+112) {return 0;}
    store64(c+64,n);
    scfg_save(c+384,alias,n);
    return scfg_fold(c+640,alias,n);
}

fn ssh_config_new(home,local_user) {
    let n=scfg_len(home,4096);let u=scfg_len(local_user,256);
    if n<=0 || load8(home)!=47 || !scfg_clean(home,n) || !scfg_user(local_user,u) {return 0;}
    while n>1 && load8(home+n-1)==47 {n=n-1;}
    let c=cr_alloc(scfg_size());if !c {return 0;}
    let i=8;
    while i<=48 {store64(c+i,-1);i=i+8;}
    scfg_save(scfg_home(c),home,n);
    scfg_save(c+128,local_user,u);
    return c;
}
fn ssh_config_free(c) {return cr_free(c,scfg_size());}
fn scfg_editable(c) {return cr_span(c,scfg_size()) && load64(c)==0;}
fn scfg_ready(c) {return cr_span(c,scfg_size()) && load64(c)==1;}
fn scfg_accept(c,ok) {
    if !ok {store64(c,-1);}
    return ok;
}
// Supply individual switches as already decoded argv values. -o uses the
// file grammar, with Host blocks and embedded line endings disallowed.
fn ssh_config_set(c,key,value) {
    if !scfg_editable(c) {return 0;}
    return scfg_accept(c,scfg_apply(c,key,scfg_len(key,65),value,scfg_len(value,4096),1));
}
fn ssh_config_option(c,option) {
    if !scfg_editable(c) {return 0;}
    let n=scfg_len(option,16385);
    return scfg_accept(c,n>0 && shost_line_size(option,n)==n && scfg_line(c,option,n,1,1)==1);
}
// One-shot resolution. Failed edits and partial parses never publish an
// option, even if a caller accidentally ignores an earlier failure.
fn ssh_config_resolve(c,alias,config_path) {
    if !scfg_editable(c) {return 0;}
    let ok=scfg_alias(c,alias) && scfg_file(c,config_path) && scfg_finish(c);
    if ok {store64(c,1);}else {store64(c,-1);}
    return ok;
}
fn scfg_get(c,at) {if !scfg_ready(c) {return 0;}return load64(c+at);}
fn scfg_string(c,at) {if !scfg_ready(c) || !load8(c+at) {return 0;}return c+at;}
fn ssh_config_host(c) {return scfg_string(c,640);}
fn ssh_config_user(c) {return scfg_string(c,896);}
fn ssh_config_port(c) {return scfg_get(c,8);}
fn ssh_config_explicit_identities(c) {return scfg_get(c,72)==1;}
fn ssh_config_identity(c,index) {
    if index<0 || index>=16 || index>=scfg_get(c,56) {return 0;}
    return scfg_id(c,index);
}
fn ssh_config_known(c) {return scfg_string(c,8192);}
fn ssh_config_ask(c) {return scfg_get(c,16)==1 && scfg_get(c,24)==0;}
fn ssh_config_batch(c) {return scfg_get(c,24);}
fn ssh_config_timeout(c) {return scfg_get(c,32);}
fn ssh_config_interval(c) {return scfg_get(c,40);}
fn ssh_config_count(c) {return scfg_get(c,48);}
fn ssh_config_jump(c) {return scfg_string(c,1408);}
fn ssh_config_control(c) {return scfg_string(c,12288);}
