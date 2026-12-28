// Trusted half of the session. Authenticate the proof before opening a key
// or reading a passphrase. There is no signing operation in the tty loop.
import "sandbox-launch.flex";

fn sb_bind(sid,hash,matched,verified) {
    if matched!=1 || verified!=1 {return 0;}
    cr_copy(sid,hash,32);return 1;
}
fn sb_validate(known,host,port,p,n,sid) {
    if n!=129 || load8(p)!=sb_proof() {return 0;}
    let matched=ssh_known_hosts_check(known+8,load64(known),host,port,p+1);
    let verified=matched && crypto_ed25519_verify(p+1,p+33,32,p+65);
    return sb_bind(sid,p+33,matched,verified);
}
fn sb_passphrase(out,clock) {
    // The passphrase has its own inherited input, never a prompt on the
    // session tty. Reject a tty here instead of reading with echo enabled.
    if sht_ioctl(3,0x5401,out)!= -25 {return -1;}
    let deadline=sn_deadline(sn_clock(clock),15000);let n=0;
    while n<=1024 && sn_poll(3,1,deadline,clock) {
        let got=syscall(0,3,out+n,1,0,0,0);
        if !got || (got==1 && load8(out+n)==10) {return n;}
        if got==1 {n=n+1;}
        else if got!= -4 && got!= -11 {return -1;}
    }
    return -1;
}
fn sb_seed(path,protected,seed) {
    let key=sb_snapshot(path,2);
    if !key {return 0;}
    let pass=0;let n=0;
    if protected {
        pass=cr_alloc(1048);n= -1;
        if pass {n=sb_passphrase(pass,pass+1032);}
        if sn_close(3) || n<=0 {n= -1;}
    }
    let ok=n>=0 && ssh_key_parse(key+8,load64(key),pass,n,seed);
    cr_free(pass,1048);sb_release(key);return ok;
}
// Construct RFC 4252 section 7 independently of the worker. The broker
// signs no opaque data. Its only variable fields are the verified session
// ID, the local username and the public key derived from the local seed.
fn sb_request_size(n) {
    if n<1 || n>255 {return 0;}
    return 41+n+102;
}
fn sb_header(p,sid,n) {
    su_prefix(p+36,sid);store8(p+36,50);
    cr_store32be(p+37,n);return p+41;
}
// All three names have 8..16 bytes. Two overlapping words copy the exact
// span without including a trailing NUL.
fn sb_name(p,name,n) {
    cr_store32be(p,n);store64(p+4,load64(name));store64(p+n-4,load64(name+n-8));
    return p+n+4;
}
fn sb_service() {return "ssh-connection";}
fn sb_method() {return "publickey";}
fn sb_algorithm() {return "ssh-ed25519";}
fn sb_public(p,pub,service,method,algorithm) {
    let end=sb_name(p,service,14);
    end=sb_name(end,method,9);store8(end,1);
    end=sb_name(end+1,algorithm,11);
    cr_store32be(end,51);end=sb_name(end+4,algorithm,11);
    cr_store32be(end,32);cr_copy(end+4,pub,32);
    return end+36;
}
fn sb_request(p,sid,user,pub) {
    let n=sw_len(user);let size=sb_request_size(n);if !size {return 0;}
    let dest=sb_header(p,sid,n);cr_copy(dest,user,n);
    if sb_public(dest+n,pub,sb_service(),sb_method(),sb_algorithm())!=p+size {return 0;}
    return size;
}
fn sb_signature(path,protected,user,sid,p) {
    // Seed and at most 398 bytes of signing input.
    let w=cr_alloc(430);if !w {return 0;}
    let ok=sb_seed(path,protected,w) && crypto_ed25519_public(w,p+1);
    if ok {
        let n=sb_request(w+32,sid,user,p+1);
        ok=n && crypto_ed25519_sign(w,w+32,n,p+33);
    }
    cr_free(w,430);
    if !ok {return 0;}
    let n=sw_len(user);cr_copy(p+97,user,n);return 97+n;
}

// Use the last byte before a slot's payload for the tag. Replace it with
// the validated 64-bit stream ID before the tty layer sees the slot.
fn sb_stage(q,tag,n) {
    if (tag!=sb_stdout() && tag!=sb_stderr()) || n<2 || n>32769 || !sht_fill(q,n-1) {return 0;}
    store64(q+16,tag==sb_stderr());return 1;
}
// -2 means error, -1 means no exit status yet, 0..255 is a remote exit.
fn sb_output(fd,q) {
    let p=q+23;let n=sb_receive(fd,p);
    if n<0 {return -2;}
    if !n {return -1;}
    let tag=load8(p);
    if tag==sb_exit() {return load8(p+1);}
    if !sb_stage(q,tag,n) {return -2;}
    return -1;
}
fn sb_forward(fd,input,eof) {
    if eof {store8(input+23,sb_eof());return sb_transmit(fd,input+23,1);}
    let n=load64(input+8);
    store8(input+23,sb_input());
    let sent=sb_transmit(fd,input+23,n+1);
    if sent>0 && !sht_advance(input,n) {return -1;}
    return sent;
}
// One local input slot and two output slots. A blocked stdout cannot
// reorder stdout packets or prevent the next stderr packet from draining.
fn sb_bridge(fd,p,sig,size) {
    let input=p+320;let first=input+sht_slot();let second=first+sht_slot();
    let eof=0;let stopped=0;let status= -1;let current=size;
    while 1 {
        if !load64(first+8) && load64(second+8) {
            let swap=first;first=second;second=swap;
        }
        if status>=0 && !load64(first+8) {return status;}
        let reading=status<0 && !load64(second+8);
        let writing=status<0 && !stopped && (current!=size || eof==1 || load64(input+8));
        sht_poll(p,sig,1,1);
        sht_poll(p+8,fd,reading+4*writing,reading || writing);
        sht_poll(p+16,0,1,status<0 && !stopped && !eof && !load64(input+8));
        sht_poll(p+24,1+load64(first+16),4,load64(first+8));
        sht_poll(p+32,1+load64(second+16),4,load64(second+8) && load64(first+16)!=load64(second+16));
        let wait= -1;if size && status<0 {wait=500;}
        let ready=syscall(7,p,5,wait,0,0,0);
        if ready<0 && ready!= -4 {return -1;}
        if ready>=0 {
            if sht_ready(p) && !sht_signals(p+64,sig) {return -1;}
            if !sht_flush(first,p+24) || !sht_flush(second,p+32) {return -1;}
            let active=sht_ready(p+8);
            if active&32 {return -1;}
            if reading && (active&25) {
                let dst=first;if load64(first+8) {dst=second;}
                status=sb_output(fd,dst);
                if status< -1 {return -1;}
            }
            // A worker that already queued the last output and status may
            // close before our pending input arrives. Drain those records.
            if active&24 {stopped=1;}
            if status<0 && !stopped {
                if writing && (active&4) {
                    if current!=size {
                        store8(p+48,sb_resize());cr_store32le(p+49,current);
                        let resized=sb_transmit(fd,p+48,5);
                        if resized<0 {stopped=1;}
                        if resized>0 {size=current;}
                    }else {
                        let sent=sb_forward(fd,input,eof);
                        if sent<0 {stopped=1;}
                        if sent>0 && eof {eof=2;}
                    }
                }
                if !stopped && sht_ready(p+16) {
                    eof=sht_read(0,input,sht_ready(p+16));if eof<0 {return -1;}
                }
                if size {current=sht_size(p+40);}
            }
        }
    }
    return -1;
}
fn sb_terminal(fd,size) {
    let bytes=320+3*sht_slot();let p=cr_alloc(bytes);
    if !p {return -1;}
    let sig=sht_guard(p+64,size!=0);let status= -1;
    if sig>=0 {
        let raw=0;
        if size {raw=sht_enter(0,p+224);}
        if raw>=0 {status=sb_bridge(fd,p,sig,size);}
        if raw>0 && sht_ioctl(0,0x5402,p+224)!=0 {status= -1;}
        if !sht_unguard(p+64,sig) {status= -1;}
    }
    cr_free(p,bytes);return status;
}
fn sb_action(fd,p,shell,text) {
    let n=sw_len(text);let size=0;let ok=0;
    if shell {
        size=sht_size(p+1);cr_store32le(p+1,size);cr_copy(p+5,text,n);
        ok=sb_send(fd,p,sb_shell(),5+n);
    }else {
        cr_copy(p+1,text,n);ok=sb_send(fd,p,sb_exec(),1+n);
    }
    if !ok || !sb_expect(fd,p,sb_opened()) {return -1;}
    return sb_terminal(fd,size);
}
fn sb_session(fd,host,port,known,user,path,protected,shell,text,p) {
    if !sb_expect(fd,p,sb_hello()) {return -1;}
    let name=p+32776;let sid=name+256;
    let n=sw_len(host);
    if n>=4 && load8(host)==91 && load8(host+n-1)==93 {host=host+1;n=n-2;}
    cr_copy(name,host,n);store8(name+n,0);
    cr_store32le(p+1,port);cr_copy(p+5,name,n);
    if !sb_send(fd,p,sb_target(),n+5) {return -1;}
    let proof=sb_expect(fd,p,sb_proof());if !proof {return -2;}
    if !sb_validate(known,name,port,p,proof,sid) || !sb_send(fd,p,sb_pin(),33)
        || !sb_expect(fd,p,sb_sign()) {return -3;}
    let auth=sb_signature(path,protected,user,sid,p);
    if !auth || !sb_send(fd,p,sb_auth(),auth) || !sb_expect(fd,p,sb_login()) {return -4;}
    let status=sb_action(fd,p,shell,text);
    if status<0 {return -5;}
    return status;
}
fn sb_arguments(host,port,user,protected,shell,text) {
    return host>=1 && host<=255 && port>=1 && port<=65535 && user>=1 && user<=255
        && (protected==0 || protected==1) && text>=1
        && ((!shell && text<=32768) || (shell==1 && text<=255));
}
fn sb_launch(host,port,trust,user,path,protected,shell,text) {
    if !sb_arguments(sw_len(host),port,sw_len(user),protected,shell,sw_len(text)) {return -6;}
    let bytes=32776+256+32;
    let w=cr_alloc(bytes);if !w {return -1;}
    if !sb_prepare(protected,w) {cr_free(w,bytes);return -1;}
    let image=sb_image();if image<0 {cr_free(w,bytes);return -1;}
    let known=sb_snapshot(trust,1);
    if !known {sn_close(image);cr_free(w,bytes);return -3;}
    let tcp=ssh_tcp_connect(host,port,15000);
    if tcp<0 {sb_release(known);sn_close(image);cr_free(w,bytes);return -2;}
    let pid=sb_spawn(image,tcp,w);
    sn_close(tcp);sn_close(image);
    let result= -1;
    if pid>0 {
        let fd=load64(w);
        result=sb_session(fd,host,port,known,user,path,protected,shell,text,w);
        sn_close(fd);
        if !sb_reap(pid,result>=0,w) && result>=0 {result= -1;}
    }
    sb_release(known);cr_free(w,bytes);return result;
}
