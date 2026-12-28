// Native Linux x86-64 OpenSSH-style client configuration. No process
// environment, shell, command execution, public-key reads or network I/O.
import "config-parse.flex";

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
    i=1416;
    while i<=1448 {store64(c+i,-1);i=i+8;}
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
fn scfg_resolve_in(c,alias,config_path,system,owner) {
    if !scfg_editable(c) {return 0;}
    let ok=scfg_alias(c,alias) && scfg_sources(c,config_path,system,owner) && scfg_finish(c);
    if ok {store64(c,1);}else {store64(c,-1);}
    return ok;
}
fn ssh_config_resolve(c,alias,config_path) {
    return scfg_resolve_in(c,alias,config_path,"/etc/ssh",-1);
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
fn ssh_config_jump(c) {return scfg_string(c,151552);}
fn ssh_config_control(c) {return scfg_string(c,12288);}
fn ssh_config_certificate(c,index) {
    if index<0 || index>=16 || index>=scfg_get(c,1408) {return 0;}
    return scfg_cert(c,index);
}
fn ssh_config_explicit_certificates(c) {return scfg_get(c,1808)==1;}
fn ssh_config_agent(c) {return scfg_string(c,155648);}
fn ssh_config_master(c) {return scfg_get(c,1416);}
fn ssh_config_persist(c) {
    let value=scfg_get(c,1424);
    if value==1 {return -1;}
    return value;
}
fn ssh_config_compression(c) {return scfg_get(c,1432);}
fn ssh_config_identities_only(c) {return scfg_get(c,1440);}
fn ssh_config_tty(c) {return scfg_get(c,1448);}
fn ssh_config_kex(c) {return scfg_string(c,159744);}
fn ssh_config_hostkeys(c) {return scfg_string(c,159872);}
