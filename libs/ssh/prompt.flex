// Linux x86-64 local authentication prompts. Reuse the shell's signalfd,
// nonblocking descriptor and termios helpers. Never read a secret from
// redirected standard input unless the application explicitly selects it.
import "terminal.flex";

// 0/8 input/output, 16 deadline, 24 signal fd, 32 owns /dev/tty, 40 raw,
// 48 poll/time, 64 signal guard, 208 saved and raw termios, 288 input
// byte and terminal checks, 352 bounded output line with local framing.
fn smp_size() {return 352+32+4096+2;}
fn smp_limit() {return 4096;}
fn smp_printable(byte) {
    if byte>=32 && byte<=126 {return byte;}
    return 63;
}
fn smp_valid_fds(input,output) {
    if !sn_fd(input) || !sn_fd(output) {return 0;}
    let a=syscall(72,input,3,0,0,0,0);
    let b=syscall(72,output,3,0,0,0,0);
    return a>=0 && b>=0 && !(a&0x200000) && !(b&0x200000)
        && ((a&3)==0 || (a&3)==2) && ((b&3)==1 || (b&3)==2);
}
fn smp_close(g) {
    let input=load64(g);let ok=1;
    if load64(g+40) {
        // Discard any typed-ahead suffix before returning to the shell.
        // Always attempt restoration, even if flushing failed.
        if sht_ioctl(input,0x540b,0)!=0 {ok=0;} // TCFLSH, TCIFLUSH
        if sht_ioctl(input,0x5402,g+208)!=0 {ok=0;} // TCSETS
    }
    if load64(g+32) && sn_close(input)!=0 {ok=0;}
    if load64(g+24)>=0 && !sht_unguard(g+64,load64(g+24)) {ok=0;}
    if !sn_left(sn_clock(g+48),load64(g+16)) {ok=0;}
    cr_free(g,smp_size());
    return ok;
}
fn smp_enter(g) {
    let fd=load64(g);
    let sig=sht_guard(g+64,0);store64(g+24,sig);
    if sig<0 {return 0;}
    // A background job must not change its controlling terminal's mode.
    let group=sht_ioctl(fd,0x540f,g+288); // TIOCGPGRP
    if group==0 {
        if cr_load32le(g+288)!=syscall(111,0,0,0,0,0,0) {return 0;}
    }else if group!= -25 || load64(g+32) {return 0;}
    let raw=sht_enter(fd,g+208);
    if raw<=0 {return raw==0 && !load64(g+32);}
    store64(g+40,1);
    // Some termios bits can be locked. Verify the effective echo and
    // line discipline flags before displaying a prompt or reading input.
    return sht_ioctl(fd,0x5401,g+288)==0 && !(cr_load32le(g+300)&0x804b)
        && sht_ioctl(fd,0x540b,0)==0;
}
// The internal (-1,-1) pair selects a fresh controlling terminal. Public
// descriptor APIs require real descriptors and never silently fall back.
fn smp_open(input,output,deadline) {
    let g=cr_alloc(smp_size());if !g {return 0;}
    if !sn_left(sn_clock(g+48),deadline) {return cr_free(g,smp_size());}
    if input== -1 && output== -1 {
        input=syscall(2,"/dev/tty",0x80902,0,0,0,0);
        if input<0 {return cr_free(g,smp_size());}
        output=input;store64(g+32,1);
    }
    store64(g,input);store64(g+8,output);store64(g+16,deadline);
    store64(g+24,-1);
    if !smp_valid_fds(input,output) || !smp_enter(g) {smp_close(g);return 0;}
    return g;
}

// Recompute the remaining time on every wakeup, short transfer and
// interrupt. A pending cancellation takes precedence over ready input.
fn smp_io(g,writing,p,n) {
    let fd=load64(g);let event=1;
    if writing {fd=load64(g+8);event=4;}
    let poll=g+48;let end=load64(g+16);
    while n>0 {
        let left=sn_left(sn_clock(poll),end);
        if !left {return 0;}
        sht_poll(poll,fd,event,1);sht_poll(poll+8,load64(g+24),1,1);
        let ready=syscall(7,poll,2,left,0,0,0);
        if ready>0 {
            if sht_ready(poll+8) || !(sht_ready(poll)&event) || !sn_left(sn_clock(poll),end) {return 0;}
            let got=sht_io(fd,writing,p,n);
            if got!= -4 && got!= -11 {
                if got<=0 || got>n {return 0;}
                p=p+got;n=n-got;
            }
        }else if ready!= -4 {return 0;}
    }
    return 1;
}
// Only locally supplied labels and framing may add structure to a line.
// In particular ESC, C1 controls, bidi controls and embedded newlines
// from a server cannot reach the terminal or create another app prompt.
fn smp_display(g,label,p,n,prompt) {
    let k=sw_len(label);let line=g+352;
    if k<0 || k>32 || n<0 || n>4096 {return 0;}
    cr_copy(line,label,k);
    let i=0;
    while i<n {store8(line+k+i,smp_printable(load8(p+i)));i=i+1;}
    k=k+n;
    if !prompt || !load64(g+32) {
        if load64(g+32) {store8(line+k,13);k=k+1;}
        store8(line+k,10);k=k+1;
    }
    return smp_io(g,1,line,k);
}
fn smp_erase(out,n) {
    while n>0 {
        n=n-1;
        let c=load8(out+n);store8(out+n,0);
        if (c&192)!=128 {return n;}
    }
    return 0;
}
// Read one byte at a time so an app retains subsequent answers. Require
// an explicit terminator. EOF and an overlong line never submit a prefix.
fn smp_line(g,out,cap) {
    let n=0;let tty=load64(g+40);
    while smp_io(g,0,g+288,1) {
        let c=load8(g+288);store8(g+288,0);
        if c==10 || (tty && c==13) {return n;}
        if !tty && c==13 {
            if smp_io(g,0,g+288,1) && load8(g+288)==10 {return n;}
            return -1;
        }
        if tty && (c==8 || c==127) {n=smp_erase(out,n);}
        else if tty && c==21 {crypto_wipe(out,n);n=0;}
        else {
            // Includes Ctrl-C, Ctrl-D, Ctrl-Z, Ctrl-\, ESC and NUL.
            if c<32 || c==127 || n>=cap {return -1;}
            store8(out+n,c);n=n+1;
        }
    }
    return -1;
}
fn smp_ask(g,label,p,n,out,cap) {
    if !smp_display(g,label,p,n,1) {return -1;}
    let result=smp_line(g,out,cap);
    if load64(g+32) {
        // A cancelled read must restore the tty even if output stalled.
        // The private /dev/tty is already nonblocking.
        if result<0 {syscall(1,load64(g+8),"\r\n",2,0,0,0);}
        else if !smp_io(g,1,"\r\n",2) {return -1;}
    }
    return result;
}
fn smp_secret(prompt,out,cap,deadline) {
    if cap<1 || cap>smp_limit() || !cr_span(out,cap) || !cr_span(prompt,1025) {return -1;}
    let n=0;while n<=1024 && load8(prompt+n) {n=n+1;}
    if n>1024 || cr_overlap(prompt,n+1,out,cap) {return -1;}
    crypto_wipe(out,cap);
    let g=smp_open(-1,-1,deadline);if !g {return -1;}
    let result=smp_ask(g,"",prompt,n,out,cap);
    if !smp_close(g) || result<0 {crypto_wipe(out,cap);return -1;}
    return result;
}
// Caller owns out[0..cap), without an appended NUL. Wipe it after use.
fn ssh_read_secret(prompt,out,cap,timeout_ms) {
    if timeout_ms<1 || timeout_ms>2147483647 {return -1;}
    return smp_secret(prompt,out,cap,sn_deadline(sn_now(),timeout_ms));
}
