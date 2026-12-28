// Native offline tests and the encrypted stream endpoints for
// tests/ssh/mfa.py. All seeds, passwords and responses are test fixtures.
import "../mfa.flex";

fn smt_is(z,name) {return sw_eq(z,sw_len(z),name);}
fn smt_zero(p,n) {
    let i=0;
    while i<n {if load8(p+i) {return 0;}i=i+1;}
    return 1;
}
fn smt_setup(w) {
    cr_fill(w,42,32); // server
    // RFC 8032 section 7.1, test 1, for userauth only.
    return crypto_unhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",64,w+64,32)==32
        && crypto_ed25519_public(w,w+32) && crypto_ed25519_public(w+64,w+96);
}
fn smt_client(fd,w,timeout) {
    let s=ssh_client_fd(fd,"fixture",22,5000);if !s {return 0;}
    // Neither untrusted path may dereference even a username or password.
    if ssh_auth_password(s,1,1,10) || ssh_auth_password_tty(s,1)
        || ssh_auth_key_mfa(s,1,1,1,10) || ssh_auth_key_mfa_fd(s,1,1,1,10,0,1)
        || ssh_auth_interactive(s,1) || ssh_auth_interactive_fd(s,1,0,1)
        || ssh_auth_password_mfa(s,1,1,10) || ssh_auth_password_mfa_tty(s,1)
        || ssh_auth_password_mfa_fd(s,1,1,10,0,1)
        || !ssh_verify_key(s,w+32) || ssh_authenticated(s) || ssh_authenticated_user(s) {return ssh_close(s);}
    // Invalid local input leaves a trusted session usable.
    if ssh_auth_interactive_fd(s,"fixture",-1,-1) || ssh_auth_interactive_fd(s,"fixture",fd,1)
        || ssh_auth_interactive_fd(s,"fixture",0,fd) || ssh_auth_password(s,"fixture",0,1)
        || ssh_auth_password(s,"fixture",1,4097) || ssh_auth_password(s,"fixture",1,-1)
        || ssh_auth_password(s,"",1,1) || load64(s+32)!=2 {return ssh_close(s);}
    store64(s+16,timeout);
    return s;
}

// Boundaries of the copy retained for the connection owner. Changing
// caller storage after a request cannot change the exposed identity.
fn smt_binding(w) {
    let s=cr_alloc(st_size());if !s {return 48;}
    let user=w+512;
    store64(s+32,3);if ssh_authenticated_user(s) {return 49;}
    store8(s+597248,165);
    let n=0;
    while n<=256 {
        cr_fill(user,97,n);store8(user+n,0);
        store64(s+32,2);
        let c=su_userauth(s,user,"password");
        if ssh_authenticated_user(s) || load8(s+597248)!=165 {return 50;}
        if n==0 || n==256 {
            if sw_ok(c) {return 51;}
        }else {
            if !sw_ok(c) || cr_load32be(st_out(s)+1)!=n {return 52;}
            store8(user,98);store64(s+32,3);
            let copy=ssh_authenticated_user(s);
            if !copy || sw_len(copy)!=n || load8(copy)!=97 || !crypto_equal(copy,st_out(s)+5,n) {return 53;}
            store64(s+8,1);
            if ssh_authenticated_user(s) {return 54;}
            store64(s+8,0);
        }
        n=n+1;
    }
    return cr_free(s,st_size());
}

// Put each truncated prefix against a guard page. The final prompt's
// echo flag cannot be omitted, padded or allowed to take a value of 2.
fn smt_codec(w) {
    let c=w+128;let fields=w+161;let p=w+512;
    sw_begin(c,p,256);
    sw_text(c,"name");sw_text(c,"instructions");sw_text(c,"en");sw_word(c,2);
    sw_text(c,"Password: ");sw_byte(c,0);sw_text(c,"OTP: ");sw_byte(c,1);
    let size=sw_size(c);let end=w+8192;
    if syscall(10,end,4096,0,0,0,0) {return 2;}
    let i=0;let ok=1;
    while i<=size+1 {
        cr_copy(end-i,p,i);
        let count=sm_info(sw_begin(c,end-i,i),0,fields);
        if (i==size && count!=2) || (i!=size && count!= -1) {ok=0;}
        i=i+1;
    }
    if syscall(10,end,4096,3,0,0,0) {return 3;}
    if !ok {return 4;}
    store8(p+size-1,2);
    if sm_info(sw_begin(c,p,size),0,fields)!= -1 {return 5;}
    store8(p+size-1,1);
    if sm_info(sw_begin(c,p,size),16,fields)!= -1 || sm_info(sw_begin(c,p,size),15,fields)!=2 {return 6;}
    cr_store32be(p,0xffffffff);
    if sm_info(sw_begin(c,p,size),0,fields)!= -1 {return 7;}
    // Maximum accepted dimensions, then exceed one limit at a time.
    i=0;
    while i<6 {
        let text=w+16384;
        sw_begin(c,p,15000);
        sw_string(c,text,256+(i==1));sw_string(c,text,4096+(i==2));sw_string(c,text,64+(i==3));
        sw_word(c,8+(i==4));
        let j=0;
        while j<8+(i==4) {
            sw_string(c,text,1024+(i==5));sw_byte(c,j&1);j=j+1;
        }
        let n=sw_size(c);store8(fields-1,165);store8(fields+224,165);
        let count=sm_info(sw_begin(c,p,n),0,fields);
        if n<0 || (i==0 && count!=8) || (i && count!= -1)
            || load8(fields-1)!=165 || load8(fields+224)!=165 {return 8;}
        i=i+1;
    }
    i=0;
    while i<256 {
        let b=smp_printable(i);
        if b<32 || b>126 || (i>=32 && i<=126 && b!=i) {return 9;}
        i=i+1;
    }
    return 0;
}

// A scripted peer speaks real encrypted SSH over a private socketpair.
fn smt_request(s,method) {
    let n=st_receive(s);if !n || load8(st_in(s))!=50 {return 0;}
    let c=st_reader(s,n);
    if !sw_match(c,"fixture") || !sw_match(c,"ssh-connection") || !sw_match(c,method) {return 0;}
    return c;
}
fn smt_exchange(s,cancel) {
    if !su_expect(s,5) || !su_service(s,6) {return 10;}
    let c=smt_request(s,"password");
    if !c || sw_get8(c) || !sw_match(c,"fixture password") || sw_left(c)!=0 {return 11;}
    c=st_writer(s,53);sw_text(c,"suppressed banner");sw_text(c,"");
    if !st_message(s,c) {return 12;}
    c=st_writer(s,51);sw_text(c,"password,keyboard-interactive,publickey");sw_byte(c,1);
    if !st_message(s,c) {return 13;}
    c=smt_request(s,"keyboard-interactive");
    if !c || !sw_match(c,"") || !sw_match(c,"") || sw_left(c)!=0 {return 14;}
    c=st_writer(s,60);sw_text(c,"push");sw_text(c,"approve\non device");sw_text(c,"");sw_word(c,0);
    if !st_message(s,c) || st_receive(s)!=5 || load8(st_in(s))!=61 || cr_load32be(st_in(s)+1) {return 15;}
    c=st_writer(s,60);sw_text(c,"");sw_text(c,"");sw_text(c,"en");sw_word(c,2);
    sw_text(c,"Code: ");sw_byte(c,0);sw_text(c,"Second: ");sw_byte(c,1);
    if !st_message(s,c) {return 16;}
    let n=st_receive(s);
    if cancel {
        if n {return 17;}
        return 0;
    }
    if !n || load8(st_in(s))!=61 {return 18;}
    c=st_reader(s,n);
    if sw_get32(c)!=2 || !sw_match(c,"123456") || !sw_match(c,"") || sw_left(c)!=0
        || !st_message(s,st_writer(s,52)) {return 19;}
    return 0;
}
fn smt_login(fd,w,cancel) {
    let s=smt_client(fd,w,5000);if !s {return 20;}
    if syscall(293,w+128,0x80800,0,0,0,0) || syscall(293,w+136,0x80800,0,0,0,0) {return 21;}
    let input=cr_load32le(w+128);let writer=cr_load32le(w+132);
    let reader=cr_load32le(w+136);let output=cr_load32le(w+140);
    let lines="123456\r\n\nx";
    if cancel {lines="123456\nunterminated";}
    let len=sw_len(lines);
    if syscall(1,writer,lines,len,0,0,0)!=len || sn_close(writer) {return 22;}
    let result=ssh_auth_password_mfa_fd(s,"fixture","fixture password",16,input,output);
    let ok=result==1-cancel && ssh_authenticated(s)==result && !load64(s+56)
        && smt_zero(st_out(s),65536) && smt_zero(st_wire(s),65536+40);
    if cancel {ok=ok && ssh_fd(s)<0 && !ssh_authenticated_user(s);}
    else {ok=ok && smt_is(ssh_authenticated_user(s),"fixture")
        && syscall(0,input,w+160,1,0,0,0)==1 && load8(w+160)==120;}
    let transcript="name push\ninstruction approve?on device\nprompts 0\nprompts 2\nprompt 0 Code: \nprompt 1 Second: \n";
    let n=syscall(0,reader,w+160,512,0,0,0);
    if n!=sw_len(transcript) || !crypto_equal(w+160,transcript,n) {return 23;}
    sn_close(reader);sn_close(input);sn_close(output);ssh_close(s);
    if !ok {return 24;}
    return 0;
}
fn smt_pair(w,cancel) {
    if syscall(53,1,0x80001,0,w+128,0,0) {return 25;}
    let a=cr_load32le(w+128);let b=cr_load32le(w+132);
    let pid=syscall(57,0,0,0,0,0,0);if pid<0 {return 26;}
    if !pid {
        sn_close(a);
        let s=ssh_server_fd(b,w,5000);
        let rc=27;
        if s {rc=smt_exchange(s,cancel);ssh_close(s);}
        syscall(60,rc,0,0,0,0,0);return 28;
    }
    sn_close(b);
    let result=smt_login(a,w,cancel);
    if syscall(61,pid,w+128,0,0,0,0)!=pid || (cr_load32le(w+128)&127) {return 29;}
    if result {return result;}
    return cr_load32le(w+128)>>8;
}

// Python controls only the userauth payloads. The native peer supplies
// the exchange, authenticated framing and optional signature verification.
fn smt_io(writing,p,n) {
    while n>0 {
        let got=syscall(writing,writing,p,n,0,0,0);
        if got>0 && got<=n {p=p+got;n=n-got;}
        else if got!= -4 {return 0;}
    }
    return 1;
}
fn smt_peer(fd,w) {
    let s=ssh_server_fd(fd,w,5000);if !s {return 30;}
    let n=0;let p=w+128;
    while smt_io(0,p,4) {
        let size=cr_load32be(p);
        if size==0xffffffff {return ssh_close(s);}
        if !size {
            n=st_receive(s);
            cr_store32be(p,n);
            if !smt_io(1,p,4) || !smt_io(1,st_in(s),n) {return 31;}
        }else if size==0xfffffffe {
            if !n || load8(st_in(s))!=50 || su_check(s,n,"fixture",w+96)!=2 {return 32;}
            if !smt_io(1,"Y",1) {return 33;}
        }else if size>65536 || !smt_io(0,st_out(s),size) || !st_send(s,st_out(s),size) {return 34;}
    }
    return 35;
}
fn smt_number(z) {
    let n=0;
    while load8(z) {
        let c=load8(z);if c<48 || c>57 || n>10000000 {return -1;}
        n=n*10+c-48;z=z+1;
    }
    return n;
}
fn smt_secret(w,timeout) {
    cr_fill(w,165,10);
    let mask=w+32;
    if syscall(14,0,0,mask,8,0,0) {return 36;}
    let n=ssh_read_secret("Test PIN: ",w+1,8,timeout);
    if syscall(14,0,0,mask+8,8,0,0) || load64(mask)!=load64(mask+8) {return 37;}
    if load8(w)!=165 || load8(w+9)!=165 || n< -1 || n>8 {return 38;}
    if n<0 {
        if !smt_zero(w+1,8) {return 39;}
        return 1;
    }
    if !crypto_equal(w+1,"fixture!",n) || !smt_zero(w+1+n,8-n) {return 40;}
    crypto_wipe(w+1,8);
    return 10+n;
}
// Model a client which has already probed this identity. The signed
// submission must follow PK_OK on the existing userauth service.
fn smt_query(s,user,w) {
    store64(s+56,st_deadline(s));
    if !su_start(s) {return su_result(s,0);}
    let c=su_userauth(s,user,"publickey");
    if !sw_byte(c,0) || !sw_text(c,"ssh-ed25519") || !sw_ed_put(c,w+96,32)
        || !st_message(s,c) {return su_result(s,0);}
    let n=su_login_next(s);
    if !n || load8(st_in(s))!=60 || ssh_authenticated_user(s) {return su_result(s,0);}
    c=st_reader(s,n);
    if !sw_match(c,"ssh-ed25519") || !crypto_equal(sw_ed_get(c,32),w+96,32)
        || sw_left(c)!=0 || !su_key_submit(s,user,w+64,0,w+96,w+128) {return su_result(s,0);}
    let reply=su_login_reply(s);
    if reply==2 {
        if ssh_authenticated_user(s) || ssh_authenticated(s) {return su_result(s,0);}
        return su_result(s,su_interactive_tty(s,user));
    }
    return su_result(s,reply);
}
fn smt_driver(mode,fd,timeout,key,w) {
    let s=smt_client(fd,w,timeout);if !s {return 41;}
    let before_in=syscall(72,0,3,0,0,0,0);let before_out=syscall(72,1,3,0,0,0,0);
    let user="fixture";let pass="fixture password";
    let result=0;
    if smt_is(mode,"password") {result=ssh_auth_password(s,user,pass,16);}
    else if smt_is(mode,"password-tty") {result=ssh_auth_password_tty(s,user);}
    else if smt_is(mode,"password-mfa-tty") {result=ssh_auth_password_mfa_tty(s,user);}
    else if smt_is(mode,"password-mfa") {result=ssh_auth_password_mfa(s,user,pass,16);}
    else if smt_is(mode,"password-mfa-fd") {result=ssh_auth_password_mfa_fd(s,user,pass,16,0,1);}
    else if smt_is(mode,"interactive") {result=ssh_auth_interactive(s,user);}
    else if smt_is(mode,"interactive-fd") {result=ssh_auth_interactive_fd(s,user,0,1);}
    else if smt_is(mode,"key-mfa") {result=ssh_auth_key_mfa(s,user,key,0,0);}
    else if smt_is(mode,"key-mfa-fd") {result=ssh_auth_key_mfa_fd(s,user,key,0,0,0,1);}
    else if smt_is(mode,"key") {result=ssh_auth_key(s,user,key,0,0);}
    else if smt_is(mode,"key-query") {result=smt_query(s,user,w);}
    else {return 42;}
    if result!=ssh_authenticated(s) || load64(s+56) || (!result && ssh_fd(s)>=0) {return 43;}
    if (result && !smt_is(ssh_authenticated_user(s),user)) || (!result && ssh_authenticated_user(s)) {return 47;}
    if syscall(72,0,3,0,0,0,0)!=before_in || syscall(72,1,3,0,0,0,0)!=before_out {return 55;}
    if (smt_is(mode,"password") || smt_is(mode,"password-tty"))
        && (!smt_zero(st_out(s),65536) || !smt_zero(st_wire(s),65536+40)) {return 56;}
    if !result && ssh_channel_exec(s,"x") {return 44;}
    ssh_close(s);
    return 1-result;
}
fn main(argc,argv) {
    let w=cr_alloc(24576);if !w || !smt_setup(w) {return 45;}
    let rc=46;
    if argc==1 {
        rc=smt_codec(w);
        if !rc {rc=smt_binding(w);}
        if !rc {rc=smt_pair(w,0);}
        if !rc {rc=smt_pair(w,1);}
    }else if argc>=3 {
        let mode=load64(argv+8);let arg=smt_number(load64(argv+16));
        if smt_is(mode,"secret") {rc=smt_secret(w,arg);}
        else if smt_is(mode,"peer") {rc=smt_peer(arg,w);}
        else if argc==5 {rc=smt_driver(mode,arg,smt_number(load64(argv+24)),load64(argv+32),w);}
    }
    if rc!=3 {cr_free(w,24576);}
    return rc;
}
