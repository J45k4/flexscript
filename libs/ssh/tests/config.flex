// Standalone native tests use no files. The optional argv mode prints
// resolved values as NUL-separated fields for tests/ssh/config.py.
import "../config.flex";

fn scfg_test_eq(p,want) {
    let n=scfg_len(want,4096);
    return p && n>=0 && scfg_len(p,4096)==n && crypto_equal(p,want,n);
}
fn scfg_test_new() {return ssh_config_new("/home/local/","local");}
fn scfg_test_defaults() {
    if ssh_config_new(0,"u") || ssh_config_new("relative","u") || ssh_config_new("/","")
        || ssh_config_new("/home/a","../a") || ssh_config_new("/home/b\n","u") {return 1;}
    if ssh_config_set(0,"Port","22") || ssh_config_option(0,"User=u") || ssh_config_resolve(0,"h",0)
        || ssh_config_host(0) || ssh_config_user(0) || ssh_config_ask(0) || ssh_config_identity(0,0)
        || ssh_config_free(0) {return 2;}
    let c=scfg_test_new();
    if !c || ssh_config_port(c) || ssh_config_host(c) || ssh_config_user(c) || ssh_config_known(c)
        || ssh_config_timeout(c) || ssh_config_identity(c,0) || ssh_config_ask(c)
        || ssh_config_agent(c) || ssh_config_master(c) || ssh_config_persist(c) || ssh_config_tty(c)
        || ssh_config_identities_only(c) || ssh_config_compression(c) || ssh_config_kex(c)
        || ssh_config_hostkeys(c) || ssh_config_certificate(c,0) || ssh_config_explicit_certificates(c) {return 3;}
    if !ssh_config_set(c,"IdentityFile","none") || !ssh_config_resolve(c,"ALiAS","none")
        || !scfg_test_eq(ssh_config_host(c),"alias") || !scfg_test_eq(ssh_config_user(c),"local")
        || !scfg_test_eq(ssh_config_known(c),"/home/local/.ssh/known_hosts")
        || ssh_config_port(c)!=22 || ssh_config_timeout(c)!=15000 || ssh_config_interval(c)
        || ssh_config_count(c)!=3 || ssh_config_ask(c)!=1 || ssh_config_batch(c)
        || ssh_config_jump(c) || ssh_config_control(c) || ssh_config_identity(c,0)
        || ssh_config_agent(c) || ssh_config_master(c) || ssh_config_persist(c) || ssh_config_tty(c)
        || ssh_config_identities_only(c) || ssh_config_compression(c) || ssh_config_kex(c)
        || ssh_config_hostkeys(c) || ssh_config_certificate(c,0) || ssh_config_explicit_certificates(c) {return 4;}
    if ssh_config_option(c,"Port=2") || ssh_config_set(c,"User","other")
        || ssh_config_resolve(c,"other","none") || ssh_config_port(c)!=22 {return 5;}
    ssh_config_free(c);
    c=scfg_test_new();
    if !c || !ssh_config_option(c,"User=selected") || ssh_config_option(c,"StrictHostKeyChecking=no")
        || ssh_config_option(c,"StrictHostKeyChecking=yes") || ssh_config_resolve(c,"host","none")
        || ssh_config_user(c) || ssh_config_port(c) || ssh_config_ask(c) {return 6;}
    ssh_config_free(c);
    return 0;
}
fn scfg_test_block(c,data) {
    let n=scfg_len(data,16385);
    return n>=0 && scfg_scan(c,data,n);
}
fn scfg_test_rules() {
    let c=scfg_test_new();
    if !c || !ssh_config_set(c,"pORT","2222") || !ssh_config_option(c,"  Port = 3333")
        || !ssh_config_set(c,"IdentityFile","~/cli key %p") || !ssh_config_option(c,"BatchMode=no")
        || !scfg_alias(c,"Dev-A") {return 10;}
    if !scfg_test_block(c,"# header\r\n\tHost * !dEv-?\r\nUser excluded\nHost !other\nUser negative-only\nHost !dev-a *\nUser excluded\n")
        || !scfg_test_block(c,"Host ignored dE*-? # here\nHoStNaMe = %h.Example\nuser 'Bob'\nIdentityFile \"~/%n/%r@%h #%p\" # tail\n")
        || !scfg_test_block(c,"Host *.example\nUserKnownHostsFile wrong\nHost *\nUser fallback\nPort 222\nBatchMode yes\nIdentityFile ~/last\\ key\n")
        || !scfg_test_block(c,"Host DEV-A\nProxyJump admin@[::1]:2200\nControlPath %d/%u/%%-%j-%p\nConnectTimeout 1m5s\nServerAliveInterval 2M\nServerAliveCountMax 1000\nStrictHostKeyChecking YES")
        || !ssh_config_resolve(c,"Dev-A","none") {return 11;}
    if !scfg_test_eq(ssh_config_host(c),"dev-a.example") || !scfg_test_eq(ssh_config_user(c),"Bob")
        || ssh_config_port(c)!=2222 || !scfg_test_eq(ssh_config_jump(c),"admin@[::1]:2200")
        || !scfg_test_eq(ssh_config_control(c),"/home/local/local/%-::1-2222")
        || !scfg_test_eq(ssh_config_known(c),"/home/local/.ssh/known_hosts") {return 12;}
    if ssh_config_ask(c) || ssh_config_batch(c) || ssh_config_timeout(c)!=65000
        || ssh_config_interval(c)!=120000 || ssh_config_count(c)!=1000 {return 13;}
    if !scfg_test_eq(ssh_config_identity(c,0),"/home/local/cli key 2222")
        || !scfg_test_eq(ssh_config_identity(c,1),"/home/local/Dev-A/Bob@dev-a.example #2222")
        || !scfg_test_eq(ssh_config_identity(c,2),"/home/local/last key")
        || ssh_config_identity(c,-1) || ssh_config_identity(c,3) || ssh_config_identity(c,0x7fffffffffffffff) {return 14;}
    ssh_config_free(c);
    c=ssh_config_new("/","u");
    if !c || !ssh_config_option(c,"IdentityFile=~/a") || !ssh_config_option(c,"IdentityFile=/a")
        || !ssh_config_option(c,"ControlPath none") || !ssh_config_option(c,"ControlPath later")
        || !ssh_config_option(c,"ProxyJump none") || !ssh_config_option(c,"ProxyJump later")
        || !ssh_config_option(c,"StrictHostKeyChecking=ASK") || !ssh_config_option(c,"BatchMode=YeS")
        || !ssh_config_resolve(c,"[2001:DB8::A]","none") || !scfg_test_eq(ssh_config_host(c),"2001:db8::a")
        || !scfg_test_eq(ssh_config_identity(c,0),"/a") || ssh_config_identity(c,1)
        || !scfg_test_eq(ssh_config_known(c),"/.ssh/known_hosts") || ssh_config_jump(c)
        || ssh_config_control(c) || ssh_config_ask(c) || !ssh_config_batch(c) {return 15;}
    ssh_config_free(c);
    c=scfg_test_new();
    if !c || !ssh_config_set(c,"HostName","[2001:DB8::1]") || !ssh_config_set(c,"Port","2222")
        || !ssh_config_set(c,"IdentityFile","~/keys/%n-%h") || !ssh_config_resolve(c,"V6","none")
        || !scfg_test_eq(ssh_config_host(c),"2001:db8::1")
        || !scfg_test_eq(ssh_config_identity(c,0),"/home/local/keys/V6-2001:db8::1")
        || shost_name(ssh_config_host(c),ssh_config_port(c),scfg_buf(c))!=18
        || !crypto_equal(scfg_buf(c),"[2001:db8::1]:2222",18) {return 16;}
    ssh_config_free(c);
    return 0;
}
fn scfg_test_reject() {
    let c=scfg_test_new();if !c || !scfg_alias(c,"h") {return 20;}
    if scfg_test_block(c,"Host ignored\nProxyCommand echo unsafe")
        || scfg_test_block(c,"LocalCommand echo") || scfg_test_block(c,"Match exec whoami")
        || scfg_test_block(c,"Include ~other/path") || scfg_test_block(c,"ForwardAgent yes")
        || scfg_test_block(c,"Host") || scfg_test_block(c,"Host !")
        || scfg_test_block(c,"Host *\nStrictHostKeyChecking accept-new")
        || scfg_test_block(c,"UserKnownHostsFile none") || scfg_test_block(c,"UserKnownHostsFile a b")
        || scfg_test_block(c,"Port 22 23") || scfg_test_block(c,"Port 65536")
        || scfg_test_block(c,"Port +22") || scfg_test_block(c,"Port 0")
        || scfg_test_block(c,"Port 18446744073709551638") {return 21;}
    if scfg_test_block(c,"ConnectTimeout 0") || scfg_test_block(c,"ServerAliveInterval -1")
        || scfg_test_block(c,"ConnectTimeout 2147484") || scfg_test_block(c,"ConnectTimeout 4w")
        || scfg_test_block(c,"ConnectTimeout 1ms") || scfg_test_block(c,"ServerAliveCountMax 0")
        || scfg_test_block(c,"ServerAliveCountMax 1001") || scfg_test_block(c,"BatchMode ask")
        || scfg_test_block(c,"IdentityFile ~someone/x") || scfg_test_block(c,"IdentityFile \"missing")
        || scfg_test_block(c,"IdentityFile $HOME/x") || scfg_test_block(c,"ControlPath %q")
        || scfg_test_block(c,"ControlPath %") || scfg_test_block(c,"HostName bad/user")
        || scfg_test_block(c,"HostName [bad]") {return 22;}
    if scfg_test_block(c,"ProxyJump a,,b") || scfg_test_block(c,"ProxyJump @host")
        || scfg_test_block(c,"ProxyJump user@@host") || scfg_test_block(c,"ProxyJump jump:")
        || scfg_test_block(c,"ProxyJump host:0") || scfg_test_block(c,"ProxyJump host:65536")
        || scfg_test_block(c,"ProxyJump ::1") || scfg_test_block(c,"ProxyJump [bad]")
        || scfg_test_block(c,"ProxyJump [::1]x") || scfg_test_block(c,"ProxyJump -option") {return 23;}
    if scfg_test_block(c,"# bad\r") || scfg_scan(c,"# x\0y",5) || scfg_scan(c,0,1)
        || scfg_scan(c,"",1048577) || scfg_scan(c,"",-1) || scfg_scan(c,0x7ffffffffffffff0,17)
        || scfg_alias(c,0) || scfg_alias(c,"bad@host") || scfg_alias(c,"a/b") || scfg_alias(c,"..") {return 24;}
    ssh_config_free(c);
    return 0;
}
fn scfg_test_limits() {
    let p=cr_alloc(16385);let c=scfg_test_new();if !p || !c {return 30;}
    cr_fill(p,35,16385);
    if !scfg_scan(c,p,16384) || scfg_scan(c,p,16385) {return 31;}
    cr_fill(p,97,4096);store8(p+4096,0);
    if ssh_config_set(c,"IdentityFile",p) || ssh_config_resolve(c,"host","none") {return 32;}
    ssh_config_free(c);
    c=scfg_test_new();store8(p+4095,0);
    if !c || !ssh_config_set(c,"IdentityFile",p) || !ssh_config_resolve(c,"x","none")
        || !scfg_test_eq(ssh_config_identity(c,0),p) {return 33;}
    ssh_config_free(c);
    c=scfg_test_new();cr_copy(p,"%h",2);
    if !c || !ssh_config_set(c,"ControlPath",p) || ssh_config_resolve(c,"long","none") || ssh_config_host(c) {return 34;}
    ssh_config_free(c);
    c=scfg_test_new();let i=0;
    while i<16 {
        if !ssh_config_set(c,"IdentityFile",scfg_decimal(p,i)) {return 35;}
        i=i+1;
    }
    if !ssh_config_set(c,"IdentityFile","5") || ssh_config_set(c,"IdentityFile","17")
        || ssh_config_identity(c,1) {return 36;}
    ssh_config_free(c);
    cr_free(p,16385);
    return 0;
}
// Put each prefix exactly at the end of an allocation. Checked-native
// builds enforce byte bounds even for sub-page objects. An Include under
// an inactive Host validates the complete pattern without filesystem I/O.
fn scfg_test_prefix(line,route) {
    let n=scfg_len(line,256);let i=1;
    while i<=n {
        let p=cr_alloc(i);let c=scfg_test_new();
        if !p || !c || !scfg_alias(c,"h") {return 40;}
        cr_copy(p,line,i);
        let ok=scfg_scan(c,p,i);
        if i==n && (!ok || !ssh_config_resolve(c,"h","none")
            || !scfg_test_eq(ssh_config_identity(c,0),"/home/local/local-local h")
            || (route && !scfg_test_eq(ssh_config_jump(c),route))) {return 41;}
        ssh_config_free(c);cr_free(p,i);
        i=i+1;
    }
    return 0;
}
fn scfg_test_edges() {
    let code=scfg_test_prefix("Host * !other\r\n IdentityFile \"~/%u-%r %n\" # test",0);
    if code {return code;}
    code=scfg_test_prefix("Host other\nInclude d*/[!0-9]?.conf\nMatch host=h user l*,!bad\nIdentityFile \"~/%u-%r %n\"\nProxyJump u@edge,[::1]:2200","u@edge,[::1]:2200");
    if code {return code;}
    code=scfg_test_prefix("IdentityFile \"~/%u-%r %n\"\nProxyCommand ssh -W [%h]:%p user@[::1]","user@[::1]");
    if code {return code;}
    let pattern="a*[!A-C]?";let n=scfg_len(pattern,32);let i=1;
    while i<=n {
        let p=cr_alloc(i);if !p {return 42;}
        cr_copy(p,pattern,i);
        let valid=scfg_pattern(p,i);let hit=scfg_glob(p,i,"ab2z",4,1);
        if i==n && (valid!=2 || !hit) {return 43;}
        if i>=3 && i<=7 && (valid || hit) {return 44;}
        cr_free(p,i);i=i+1;
    }
    return 0;
}

fn scfg_test_options() {
    let c=scfg_test_new();
    if !c || !scfg_alias(c,"Dev-A") || !ssh_config_set(c,"IdentityFile","none")
        || !ssh_config_option(c,"ControlPersist=0") || !ssh_config_option(c,"IdentitiesOnly=YES")
        || !ssh_config_option(c,"CertificateFile=~/a") || !ssh_config_option(c,"IdentityAgent=~/s-%r")
        || !ssh_config_option(c,"KexAlgorithms=curve25519-sha256,mlkem768x25519-sha256")
        || !scfg_test_block(c,"Match originalhost DEV-? localuser l* user local\nHostName %h.Internal\nUser Admin\n")
        || !scfg_test_block(c,"Match host *.internal,!backup.* user=admin\nPort 1\nMatch host=dev-a.internal user Admin !localuser remote\nPort 2222\n")
        || !scfg_test_block(c,"Match host !other\nControlMaster yes\nMatch all\nControlPersist 10\nControlMaster auto\nRequestTTY force\n")
        || !scfg_test_block(c,"ProxyJump u@first:22,second,[::1]:2200\nCertificateFile %d/a\nCertificateFile ~/%j-%h-%r-%p\n")
        || !scfg_test_block(c,"HostKeyAlgorithms rsa-sha2-512,ssh-ed25519-cert-v01@openssh.com\nCompression yes\n")
        || !ssh_config_resolve(c,"Dev-A","none") {return 50;}
    if !scfg_test_eq(ssh_config_host(c),"dev-a.internal") || !scfg_test_eq(ssh_config_user(c),"Admin")
        || ssh_config_port(c)!=2222 || ssh_config_master(c)!=2 || ssh_config_persist(c)!= -1
        || !ssh_config_identities_only(c) || !ssh_config_compression(c) || ssh_config_tty(c)!=3
        || !scfg_test_eq(ssh_config_kex(c),"curve25519-sha256,mlkem768x25519-sha256")
        || !scfg_test_eq(ssh_config_hostkeys(c),"rsa-sha2-512,ssh-ed25519-cert-v01@openssh.com")
        || !scfg_test_eq(ssh_config_jump(c),"u@first:22,second,[::1]:2200")
        || !scfg_test_eq(ssh_config_agent(c),"/home/local/s-Admin") {return 51;}
    if !ssh_config_explicit_certificates(c) || !scfg_test_eq(ssh_config_certificate(c,0),"/home/local/a")
        || !scfg_test_eq(ssh_config_certificate(c,1),"/home/local/::1-dev-a.internal-Admin-2222")
        || ssh_config_certificate(c,2) || ssh_config_certificate(c,-1)
        || ssh_config_certificate(c,0x7fffffffffffffff) {return 52;}
    ssh_config_free(c);
    c=scfg_test_new();
    if !c || !ssh_config_set(c,"ProxyCommand","ssh -W %h:%p u@gateway")
        || !ssh_config_option(c,"ProxyJump=ignored") || !ssh_config_option(c,"ControlPersist=1m5s")
        || !ssh_config_option(c,"ControlMaster=yes") || !ssh_config_set(c,"IdentityFile","none")
        || !ssh_config_set(c,"CertificateFile","none") || !ssh_config_set(c,"IdentityAgent","NONE")
        || !ssh_config_resolve(c,"host","none") || !ssh_config_explicit_certificates(c)
        || ssh_config_certificate(c,0) || !scfg_test_eq(ssh_config_agent(c),"none")
        || !scfg_test_eq(ssh_config_jump(c),"u@gateway") || ssh_config_master(c)!=1
        || ssh_config_persist(c)!=65000 {return 53;}
    ssh_config_free(c);
    c=scfg_test_new();
    if !c || !ssh_config_option(c,"Compression=yes") || !ssh_config_option(c,"CertificateFile=first")
        || !ssh_config_option(c,"ControlMaster=yes") || !ssh_config_option(c,"IdentityAgent=SSH_AUTH_SOCK")
        || ssh_config_option(c,"KexAlgorithms=curve25519-sha256,unknown")
        || ssh_config_resolve(c,"host","none") || ssh_config_certificate(c,0) || ssh_config_master(c)
        || ssh_config_agent(c) || ssh_config_compression(c) || ssh_config_explicit_certificates(c) {return 54;}
    ssh_config_free(c);
    return 0;
}
fn scfg_test_globs() {
    if !scfg_glob("a*[0-9]?",8,"ab2z",4,1) || scfg_glob("a*[0-9]?",8,"abzz",4,1)
        || !scfg_glob("a[!0-9]",7,"aG",2,1) || scfg_glob("a[!0-9]",7,"a5",2,1)
        || scfg_glob("a*",2,"Ab",2,1) || scfg_glob("*",1,".hidden",7,1)
        || !scfg_glob(".*",2,".hidden",7,1) || !scfg_glob("*",1,".name",5,0)
        || scfg_pattern("[z-a]",5) || scfg_pattern("[abc",4)
        || scfg_pattern("dir/file",8)!=1 || scfg_pattern("*/file",6)!=2 {return 60;}
    if scfg_entry("",1)!= -1 || scfg_entry("..",3) || scfg_entry(".",2)
        || scfg_entry("a/b",4)!= -1 || scfg_entry("a",1)!= -1 || scfg_entry("ab",3)!=2
        || scfg_join_size(4095,1,0) || scfg_join_size(4000,90,5)!=4095 {return 61;}
    let c=scfg_test_new();
    if !c {return 62;}
    let p=scfg_buf(c);
    store64(p+48,1048576);
    if !scfg_push(c,p) || scfg_push(c,p) {return 63;}
    store64(p+8,1);
    if !scfg_push(c,p) || !scfg_charge(c+1472,2097152,4194304)
        || scfg_charge(c+1472,1,4194304) {return 64;}
    ssh_config_free(c);
    return 0;
}

fn scfg_test_put(s) {
    if !s {s="";}
    let n=scfg_len(s,4096)+1;
    if !n {return 0;}
    while n {
        let got=syscall(1,1,s,n,0,0,0);
        if got<=0 || got>n {return 0;}
        s=s+got;n=n-got;
    }
    return 1;
}
fn scfg_test_print(c) {
    let p=scfg_buf(c);
    if !scfg_test_put(ssh_config_host(c)) || !scfg_test_put(ssh_config_user(c))
        || !scfg_test_put(scfg_decimal(p,ssh_config_port(c))) || !scfg_test_put(ssh_config_known(c))
        || !scfg_test_put(scfg_decimal(p,ssh_config_ask(c))) || !scfg_test_put(scfg_decimal(p,ssh_config_batch(c)))
        || !scfg_test_put(scfg_decimal(p,ssh_config_timeout(c))) || !scfg_test_put(scfg_decimal(p,ssh_config_interval(c)))
        || !scfg_test_put(scfg_decimal(p,ssh_config_count(c))) || !scfg_test_put(ssh_config_jump(c))
        || !scfg_test_put(ssh_config_control(c)) || !scfg_test_put(ssh_config_agent(c))
        || !scfg_test_put(scfg_decimal(p,ssh_config_master(c))) {return 0;}
    let persist=ssh_config_persist(c);
    let value="-1";if persist>=0 {value=scfg_decimal(p,persist);}
    if !scfg_test_put(value) || !scfg_test_put(scfg_decimal(p,ssh_config_compression(c)))
        || !scfg_test_put(scfg_decimal(p,ssh_config_identities_only(c)))
        || !scfg_test_put(scfg_decimal(p,ssh_config_tty(c))) || !scfg_test_put(ssh_config_kex(c))
        || !scfg_test_put(ssh_config_hostkeys(c)) || !scfg_test_put(scfg_decimal(p,ssh_config_explicit_certificates(c))) {return 0;}
    let i=0;
    while ssh_config_certificate(c,i) {
        if !scfg_test_put(ssh_config_certificate(c,i)) {return 0;}
        i=i+1;
    }
    if !scfg_test_put("") {return 0;}
    i=0;
    while ssh_config_identity(c,i) {
        if !scfg_test_put(ssh_config_identity(c,i)) {return 0;}
        i=i+1;
    }
    return 1;
}
fn scfg_test_file(argc,argv) {
    if argc<5 {return 2;}
    let c=ssh_config_new(load64(argv+8),load64(argv+16));
    if !c {return 1;}
    let path=load64(argv+32);if !load8(path) {path=0;}
    let i=5;let ok=1;
    let isolated=argc>5 && scfg_test_eq(load64(argv+40),"--isolated-system");
    if isolated {i=i+1;}
    while i<argc && ok {ok=ssh_config_option(c,load64(argv+8*i));i=i+1;}
    let status=1;
    if ok {
        if isolated {ok=scfg_resolve_in(c,load64(argv+24),path,"system",syscall(107,0,0,0,0,0,0));}
        else {ok=ssh_config_resolve(c,load64(argv+24),path);}
    }
    if ok {
        status=0;
        if !scfg_test_print(c) {status=2;}
    }else if ssh_config_host(c) || ssh_config_port(c) || ssh_config_identity(c,0)
        || ssh_config_certificate(c,0) || ssh_config_agent(c) || ssh_config_jump(c)
        || ssh_config_master(c) || ssh_config_persist(c) || ssh_config_compression(c)
        || ssh_config_hostkeys(c) || ssh_config_kex(c) {status=2;}
    ssh_config_free(c);
    return status;
}
fn main(argc,argv) {
    if argc>1 {return scfg_test_file(argc,argv);}
    let code=scfg_test_defaults();
    if !code {code=scfg_test_rules();}
    if !code {code=scfg_test_reject();}
    if !code {code=scfg_test_limits();}
    if !code {code=scfg_test_edges();}
    if !code {code=scfg_test_options();}
    if !code {code=scfg_test_globs();}
    return code;
}
