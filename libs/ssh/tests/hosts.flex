// Public RFC 8032 examples, encoded as OpenSSH keys. No network, home
// directory or system trust store. The optional CLI serves tests/ssh/hosts.py.
import "../hosts.flex";

fn shost_test_key() {
    return "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1Ea";
}
fn shost_test_other() {
    return "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID1AF8PoQ4lakrcKp00bfrycmCzPLsSWjMDNVfEq9GYM";
}
fn shost_test_hash() {
    return "|1|AAECAwQFBgcICQoLDA0ODxAREhM=|d0hCUhtedqDmZe+GOclev4GRnCg=";
}
fn shost_test_len(s) {
    let n=0;
    while load8(s+n) {n=n+1;}
    return n;
}
fn shost_test_line(p,field,key) {
    let n=shost_test_len(field);
    cr_copy(p,field,n);
    store8(p+n,9);
    cr_copy(p+n+1,key,80);
    return n+81;
}
fn shost_test_one(p,field,host,port,pub) {
    let n=shost_test_line(p,field,shost_test_key());
    return ssh_known_hosts_check(p,n,host,port,pub);
}
fn shost_test_two(p,first,key,second,other,pub) {
    let n=shost_test_line(p,first,key);
    store8(p+n,10);
    let m=shost_test_line(p+n+1,second,other);
    return ssh_known_hosts_check(p,n+1+m,"example.test",22,pub);
}

// Independent, deliberately exhaustive reference for small inputs. At
// each star try both a zero-length match and consuming another byte.
fn shost_test_ref(p,n,name,m) {
    if !n {return !m;}
    let c=load8(p);
    if c==42 {
        return shost_test_ref(p+1,n-1,name,m) || (m && shost_test_ref(p,n,name+1,m-1));
    }
    if c==66 {c=98;}
    return m && (c==63 || c==load8(name)) && shost_test_ref(p+1,n-1,name+1,m-1);
}
fn shost_test_globs(p) {
    // Every nonempty 1..5 byte pattern over aB*? and name over ab.
    let n=1;
    while n<=5 {
        let bits=0;
        while bits<(1<<(2*n)) {
            let i=0;
            while i<n {
                store8(p+i,load8("aB*?"+((bits>>(2*i))&3)));
                i=i+1;
            }
            let name=p+8;
            let code=2;
            while code<64 {
                let m=0;
                while (code>>(m+1)) {
                    store8(name+m,97+((code>>m)&1));
                    m=m+1;
                }
                if shost_glob(p,n,name,m)!=shost_test_ref(p,n,name,m) {return 6;}
                code=code+1;
            }
            bits=bits+1;
        }
        n=n+1;
    }
    return 0;
}

fn shost_test_public(p,pub) {
    let w=p+256;let out=p+12800;
    cr_fill(out-1,165,34);
    cr_copy(p,shost_test_key(),80);
    if !shost_scan(p,80,0,0,out,w) || !crypto_equal(out,pub,32) {return 7;}
    store8(p+80,10);
    cr_copy(p+81,shost_test_other(),80);
    if shost_scan(p,161,0,0,out,w) || !crypto_equal(out,pub,32) {return 8;}
    if shost_scan(p+81,79,0,0,out,w) || !crypto_equal(out,pub,32)
        || load8(out-1)!=165 || load8(out+32)!=165 {return 9;}
    return 0;
}

fn shost_test_names(p,pub) {
    let h="example.test";
    if !shost_test_one(p," \t# comment\r\n\t\r\n EXAMPLE.Test","ExAmple.tEst",22,pub) {return 10;}
    if shost_test_one(p,h,"xexample.test",22,pub) || shost_test_one(p,h,h,2222,pub) {return 11;}
    if !shost_test_one(p,"[example.test]:2222",h,2222,pub)
        || shost_test_one(p,"[example.test]:2222",h,22,pub) {return 12;}
    if !shost_test_one(p,"192.0.2.1,[2001:DB8::7]:65535","2001:db8::7",65535,pub)
        || !shost_test_one(p,"[localhost]:1","localhost",1,pub) {return 13;}
    if !shost_test_one(p,"!other,*.test,example.test",h,22,pub)
        || !shost_test_one(p,"ex*a**p?e.t*s*",h,22,pub) {return 14;}
    if shost_test_one(p,"*.test,!EX?M*,example.test",h,22,pub)
        || shost_test_one(p,"!example.test,*",h,22,pub) || shost_test_one(p,"!other",h,22,pub) {return 15;}
    if shost_test_one(p,"*example.test?",h,22,pub) || shost_test_one(p,"x*,*e.tes",h,22,pub)
        || !shost_test_one(p,"*a*a?b","aaaab",22,pub) {return 16;}
    if shost_test_one(p,"*,",h,22,pub) || shost_test_one(p,"*,!",h,22,pub)
        || shost_test_one(p,",*",h,22,pub) || shost_test_one(p,"*,!!other",h,22,pub) {return 17;}
    if shost_test_one(p,"*",h,0,pub) || shost_test_one(p,"*",h,65536,pub)
        || shost_test_one(p,"*",h,-1,pub) || shost_test_one(p,"*","",22,pub) {return 18;}
    if shost_test_one(p,"*","bad\nname",22,pub) || shost_test_one(p,"*","a,b",22,pub)
        || shost_test_one(p,"*","[example.test]:22",22,pub) || shost_test_one(p,"*","*",22,pub) {return 19;}
    return 0;
}

fn shost_test_policy(p,pub) {
    let a=shost_test_key();let b=shost_test_other();let h="example.test";
    if !shost_test_two(p,h,a,h,b,pub) || !shost_test_two(p,h,b,h,a,pub) {return 20;}
    if shost_test_two(p,h,a,"@revoked *",a,pub) || shost_test_two(p,"@revoked *.test",a,h,a,pub) {return 21;}
    if !shost_test_two(p,h,a,"@revoked *",b,pub) || !shost_test_two(p,"@revoked other",a,h,a,pub)
        || !shost_test_two(p,h,a,"@revoked *,!example.test",a,pub) {return 22;}
    if shost_test_one(p,"@cert-authority *",h,22,pub) || shost_test_one(p,"@revoked *",h,22,pub)
        || !shost_test_two(p,"@cert-authority *",a,h,a,pub) {return 23;}
    if shost_test_two(p,h,a,"@unknown *",a,pub) || shost_test_two(p,h,a,"@revoked @cert-authority *",a,pub)
        || shost_test_two(p,h,a,"@revoked |2|unknown",a,pub) {return 24;}
    if !shost_test_one(p,shost_test_hash(),"EXAMPLE.test",22,pub)
        || shost_test_one(p,shost_test_hash(),h,2222,pub)
        || shost_test_one(p,shost_test_hash(),"other.test",22,pub) {return 25;}
    if !shost_test_one(p,"|1|AAECAwQFBgcICQoLDA0ODxAREhM=|/g38uz6gRmO/plWgFJRPmq0BgG8=",h,2222,pub)
        || !shost_test_one(p,"|1|AAECAwQFBgcICQoLDA0ODxAREhM=|o3uZUxeQqo1UP/nM/BjfMJXiaXk=",
                          "2001:db8::1",65535,pub) {return 26;}
    if shost_test_two(p,h,a,"@revoked |1|AAECAwQFBgcICQoLDA0ODxAREhM=|d0hCUhtedqDmZe+GOclev4GRnCg=",a,pub)
        || shost_test_two(p,h,a,"@revoked |1|AAECAwQFBgcICQoLDA0ODxAREhN=|d0hCUhtedqDmZe+GOclev4GRnCg=",a,pub) {return 27;}
    let n=shost_test_line(p,h,b);
    if ssh_known_hosts_check(p,n,h,22,pub) {return 28;}
    // Both changes preserve the decoded bytes with a permissive decoder.
    // The unused low bits of the final Base64 digit must be zero.
    if shost_test_one(p,"|1|AAECAwQFBgcICQoLDA0ODxAREhN=|d0hCUhtedqDmZe+GOclev4GRnCg=",h,22,pub)
        || shost_test_one(p,"|1|AAECAwQFBgcICQoLDA0ODxAREhM=|d0hCUhtedqDmZe+GOclev4GRnCh=",h,22,pub) {return 29;}
    return 0;
}

// Exercise the enrollment distinctions in the normal offline suite too.
// The same buffers are used by the guard-page and exact-object tests.
fn shost_test_status(p,n,pub) {
    return shost_scan_status(p,n,"example.test",12,pub,p+1024);
}
fn shost_test_states(p,pub) {
    let a=shost_test_key();let b=shost_test_other();
    if shost_test_status(p,0,pub)!=0 {return 44;}
    let n=shost_test_line(p,"*.test,!example.test",b);
    if shost_test_status(p,n,pub)!=0 {return 45;}
    n=shost_test_line(p,shost_test_hash(),b);
    if shost_test_status(p,n,pub)!= -1 {return 46;}
    store8(p+n,10);n=n+1;
    n=n+shost_test_line(p+n,"*.test",a);
    if shost_test_status(p,n,pub)!=1 {return 47;}
    store8(p+n,10);n=n+1;
    n=n+shost_test_line(p+n,"@revoked *",a);
    if shost_test_status(p,n,pub)!= -2 {return 48;}
    store8(p+n,10);n=n+1;
    n=n+shost_test_line(p+n,"@unknown other",b);
    if shost_test_status(p,n,pub)!= -3 {return 49;}
    n=shost_test_line(p,"@cert-authority *",a);
    if shost_test_status(p,n,pub)!= -1 {return 50;}
    n=shost_test_line(p,"@revoked |1|AAECAwQFBgcICQoLDA0ODxAREhM=|d0hCUhtedqDmZe+GOclev4GRnCg=",a);
    if shost_test_status(p,n,pub)!= -2 {return 51;}
    return 0;
}

fn shost_test_bad(p,pub) {
    let h="example.test";
    let n=shost_test_line(p,h,shost_test_key());
    cr_copy(p+n," comment\r\n# test",16);
    if !ssh_known_hosts_check(p,n+16,h,22,pub) {return 30;}
    store8(p+n+14,0);
    if ssh_known_hosts_check(p,n+16,h,22,pub) {return 31;}
    cr_copy(p+n,"\n@revoked *",11);
    if ssh_known_hosts_check(p,n+11,h,22,pub) {return 32;}
    store8(p+n,13);
    if ssh_known_hosts_check(p,n+1,h,22,pub) {return 33;}
    store8(p+n,32);cr_fill(p+n+1,97,16384-n);
    if !ssh_known_hosts_check(p,16384,h,22,pub) || ssh_known_hosts_check(p,16385,h,22,pub) {return 34;}
    if ssh_known_hosts_check(0,n,h,22,pub) || ssh_known_hosts_check(p,-1,h,22,pub)
        || ssh_known_hosts_check(p,1048577,h,22,pub) || ssh_known_hosts_check(p,n,0,22,pub)
        || ssh_known_hosts_check(p,n,h,22,0) || ssh_known_hosts_check(0x7ffffffffffffff0,n,h,22,pub)
        || ssh_known_hosts(0,h,22,pub) || ssh_public_key(0,pub) || ssh_public_key("unused",0) {return 35;}
    let i=13;
    while i<n {
        let c=load8(p+i);
        store8(p+i,35);
        if ssh_known_hosts_check(p,n,h,22,pub) {return 36;}
        store8(p+i,c);
        i=i+1;
    }
    let zero=p+1024;
    cr_fill(zero,0,32);
    n=shost_test_line(p,h,"ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA");
    if ssh_known_hosts_check(p,n,h,22,zero) {return 37;}
    return 0;
}

// Place every truncated prefix, including a complete final record with
// no newline, directly against a guard page or the checked object's end.
// Do likewise for the host name and public key.
fn shost_test_guards(p,end,host_end,pub) {
    let host=host_end-13;
    cr_copy(host,"example.test",13);
    let n=shost_test_line(p,shost_test_hash(),shost_test_key());
    let i=0;
    while i<=n {
        cr_copy(end-i,p,i);
        if ssh_known_hosts_check(end-i,i,host,22,pub)!=(i==n) {return 40;}
        i=i+1;
    }
    cr_fill(host_end-256,97,256);
    if shost_test_one(p,"*",host_end-256,65535,pub) {return 41;}
    store8(host_end-1,0);
    if !shost_test_one(p,"[a*]:65535",host_end-256,65535,pub) {return 42;}
    return 0;
}

fn shost_test_init(pub) {
    return crypto_unhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",64,pub,32)==32;
}
fn shost_test_cases(p,end,host_end,pub) {
    let code=shost_test_globs(p);
    if !code {code=shost_test_public(p,pub);}
    if !code {code=shost_test_names(p,pub);}
    if !code {code=shost_test_policy(p,pub);}
    if !code {code=shost_test_states(p,pub);}
    if !code {code=shost_test_bad(p,pub);}
    if !code {code=shost_test_guards(p,end,host_end,pub);}
    return code;
}
fn shost_test_native() {
    let base=cr_alloc(45056);
    if !base {return 1;}
    let end=base+24576;let pub=end+8192-32;let host_end=end+16384;
    if syscall(10,end,4096,0,0,0,0) || syscall(10,pub+32,4096,0,0,0,0)
        || syscall(10,host_end,4096,0,0,0,0) {return 2;}
    if !shost_test_init(pub) {return 3;}
    if syscall(10,pub+32-4096,4096,1,0,0,0) {return 4;}
    let code=shost_test_cases(base+1,end,host_end,pub);
    if syscall(10,base,45056,3,0,0,0) {return 5;}
    cr_free(base,45056);
    return code;
}
// Checked programs cannot call mprotect. Use three exact-size objects and
// compare the public key afterwards. The raw test still requires guard pages.
fn shost_test_objects() {
    let base=cr_alloc(24576);let host=cr_alloc(256);let pub=cr_alloc(32);
    if !base || !host || !pub {return 1;}
    if !shost_test_init(pub) {return 3;}
    let code=shost_test_cases(base+1,base+24576,host+256,pub);
    if !shost_test_init(base) || !crypto_equal(base,pub,32) {code=4;}
    cr_free(base,24576);cr_free(host,256);cr_free(pub,32);
    return code;
}

// One argument loads a .pub and writes its raw key. Four arguments check
// a fixture against host, port and a hex public key. 1 means rejection,
// 2 means invalid test invocation, output mutation on error or I/O error.
fn shost_test_file(argc,argv,p) {
    let path=load64(argv+8);
    if argc==2 {
        cr_fill(p,165,66);
        let ok=ssh_public_key(path,p+1);
        if load8(p)!=165 || load8(p+33)!=165 {return 2;}
        if !ok {
            if !crypto_equal(p+1,p+34,32) {return 2;}
            return 1;
        }
        if syscall(1,1,p+1,32,0,0,0)!=32 {return 2;}
        return 0;
    }
    if argc!=5 {return 2;}
    let s=load64(argv+24);let port=0;
    while load8(s) {
        let c=load8(s);
        if c<48 || c>57 || port>65535 {return 2;}
        port=port*10+c-48;s=s+1;
    }
    let hex=load64(argv+32);
    if shost_test_len(hex)!=64 || crypto_unhex(hex,64,p,32)!=32 {return 2;}
    return !ssh_known_hosts(path,load64(argv+16),port,p);
}

fn main(argc,argv) {
    if argc==1 {return shost_test_native();}
    if argc==2 && shost_test_len(load64(argv+8))==17 && crypto_equal(load64(argv+8),"--checked-objects",17) {
        return shost_test_objects();
    }
    let p=cr_alloc(66);
    if !p {return 2;}
    let code=shost_test_file(argc,argv,p);
    cr_free(p,66);
    return code;
}
