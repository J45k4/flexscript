// Bounded client configuration. The glob, exclusion rule, line scanner and
// file reader are the same ones used for known_hosts.
import "hosts.flex";
import "dns.flex";

// One zero-filled allocation. All strings are owned and NUL-terminated.
// 0 state (0 editing, 1 resolved, -1 failed), 8 port, 16 ask, 24 batch,
// 32 timeout ms, 40 interval ms, 48 count, 56 identities, 64 alias length,
// 72 explicit IdentityFile list (including an explicit "none").
// Scalar options start at -1 so that even a first value of zero sticks.
// 80 decimal port, 96 decimal uid, 112 IPv6 scratch, 128 local user,
// 384 original alias, 640 folded alias then target, 896 remote user,
// 1152 HostName template, 1408 ProxyJump, 1952 jump host for %j,
// 2208..4095 local system names and %C workspace.
fn scfg_home(c) {return c+4096;}
fn scfg_known(c) {return c+8192;}
fn scfg_control(c) {return c+12288;}
fn scfg_buf(c) {return c+16384;}
fn scfg_id(c,i) {return c+20480+i*4096;}
fn scfg_size() {return 20480+16*4096;}

// The bound includes the terminator. Check one byte at a time even for
// argv strings that end on the final readable byte of an object.
fn scfg_len(p,cap) {
    if !cr_span(p,cap) {return -1;}
    let i=0;
    while i<cap && load8(p+i) {i=i+1;}
    if i==cap {return -1;}
    return i;
}
fn scfg_save(dst,p,n) {
    cr_copy(dst,p,n);store8(dst+n,0);
    return 1;
}
// word is a lowercase literal. The input field need not be terminated.
fn scfg_is(p,n,word) {
    let i=0;
    while i<n {
        if !load8(word+i) || shost_fold(load8(p+i))!=load8(word+i) {return 0;}
        i=i+1;
    }
    return !load8(word+i);
}
fn scfg_clean(p,n) {
    let i=0;
    while i<n {
        if load8(p+i)<32 || load8(p+i)==127 {return 0;}
        i=i+1;
    }
    return n>0;
}
fn scfg_user(p,n) {
    if n<1 || n>255 || (n==1 && load8(p)==46) || (n==2 && load8(p)==46 && load8(p+1)==46) {return 0;}
    let i=0;
    while i<n {
        let b=load8(p+i);
        if b<=32 || b==127 || b==47 || b==58 {return 0;}
        i=i+1;
    }
    return 1;
}
fn scfg_bracketed(p,n,ip) {
    return n>=4 && load8(p)==91 && load8(p+n-1)==93 && snd_ipv6(p+1,n-2,ip);
}
// Aliases can contain underscores. Actual DNS and numeric address parsing
// still belongs to the network layer. Never substitute path separators.
fn scfg_name(p,n,ip) {
    if n<1 || n>254 || load8(p)==45 || load8(p)==46 {return 0;}
    let i=0;
    while i<n {
        let b=load8(p+i);
        if b==58 {return snd_ipv6(p,n,ip);}
        if !shost_host_char(b) || b==37 {return 0;}
        i=i+1;
    }
    return 1;
}

fn scfg_digit(v,b,limit) {
    if !snd_digit(b) {return -1;}
    let next=10*v+b-48;
    if next>limit {return -1;}
    return next;
}
requires n>=0 && n<=4095 && readable_bytes(p,n);
requires limit>=0 && limit<=2147483647;
reads bytes(p,n);
modifies nothing;
ensures result>=-1 && result<=limit;
ensures n!=0 || result==-1;
fn scfg_uint(p,n,limit) {
    if !n {return -1;}
    let v=0;let i=0;
    invariant i>=0 && i<=n && v>=0 && v<=limit;
    decreases n-i;
    while i<n {
        v=scfg_digit(v,load8(p+i),limit);
        if v<0 {return -1;}
        i=i+1;
    }
    return v;
}
fn scfg_part(v,b) {
    b=shost_fold(b);
    if b==115 {return v;}         // s
    if b==109 {return v*60;}      // m
    if b==104 {return v*3600;}    // h
    if b==100 {return v*86400;}   // d
    if b==119 {return v*604800;}  // w
    return -1;
}
fn scfg_seconds(total,part) {
    if part<0 || part>2147483-total {return -1;}
    return total+part;
}
fn scfg_millis(seconds,allow_zero) {
    if !seconds && !allow_zero {return -1;}
    return seconds*1000;
}
// Unsuffixed values are seconds. Reject any interval whose milliseconds
// would not fit a positive Linux poll timeout.
fn scfg_time(p,n,allow_zero) {
    let seconds=0;let i=0;
    while i<n {
        let start=i;
        while i<n && snd_digit(load8(p+i)) {i=i+1;}
        let v=scfg_uint(p+start,i-start,2147483);
        if v<0 {return -1;}
        let unit=115;
        if i<n {unit=load8(p+i);i=i+1;}
        seconds=scfg_seconds(seconds,scfg_part(v,unit));
        if seconds<0 {return -1;}
    }
    if !n {return -1;}
    return scfg_millis(seconds,allow_zero);
}
fn scfg_flag(p,n,trust) {
    // Keep the policy decision over a fixed number of bytes. It is
    // checked for every input length and byte string in proofs/config.flex.
    if n==3 {
        let a=shost_fold(load8(p));let b=shost_fold(load8(p+1));let d=shost_fold(load8(p+2));
        if a==121 && b==101 && d==115 {return !trust;}     // yes
        if trust && a==97 && b==115 && d==107 {return 1;}  // ask
    }
    if !trust && n==2 && shost_fold(load8(p))==110 && shost_fold(load8(p+1))==111 {return 0;}
    return -1;
}

// One [user@]host[:port]. Brackets disambiguate IPv6 from the port.
// Preserve the complete specification and separately copy the bare host
// for ControlPath expansion. Never construct a command line from it.
fn scfg_jump(c,p,n,install) {
    if n>517 {return 0;}
    if scfg_is(p,n,"none") {
        if install {scfg_save(c+1408,p,n);}
        return 1;
    }
    let i=0;
    while i<n && load8(p+i)!=64 {
        if load8(p+i)==44 {return 0;}
        i=i+1;
    }
    if i<n {
        if !scfg_user(p,i) {return 0;}
        i=i+1;
    }else {i=0;}
    if i==n {return 0;}
    let host=p+i;let len=0;
    if load8(host)==91 {
        i=i+1;host=host+1;
        while i<n && load8(p+i)!=93 {i=i+1;}
        len=p+i-host;
        if i==n || !snd_ipv6(host,len,c+112) {return 0;}
        i=i+1;
    }else {
        while i<n && load8(p+i)!=58 {i=i+1;}
        len=p+i-host;
        if !scfg_name(host,len,c+112) {return 0;}
    }
    if i<n && (load8(p+i)!=58 || scfg_uint(p+i+1,n-i-1,65535)<1) {return 0;}
    if install {
        scfg_save(c+1408,p,n);
        scfg_save(c+1952,host,len);
    }
    return 1;
}
fn scfg_scalar(slot,value,active) {
    if value<0 {return 0;}
    if active && load64(slot)<0 {store64(slot,value);}
    return 1;
}
fn scfg_positive(slot,p,n,limit,active) {
    let v=scfg_uint(p,n,limit);
    return v>0 && scfg_scalar(slot,v,active);
}
fn scfg_first(slot,p,n,active) {
    if active && !load8(slot) {scfg_save(slot,p,n);}
    return 1;
}
fn scfg_add_id(c,p,n) {
    let count=load64(c+56);let i=0;
    while i<count {
        // Include the terminator. Bound the work by the new token's size,
        // even for thousands of short repeats following long paths.
        if crypto_equal(scfg_id(c,i),p,n+1) {return 1;}
        i=i+1;
    }
    if count>=16 {return 0;}
    scfg_save(scfg_id(c,count),p,n);
    store64(c+56,count+1);
    return 1;
}

// Only paths support '~' and tokens referring to the resolved connection.
// Validate the token alphabet before saving any template, even a duplicate.
requires n>=1 && n<=4095 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==0 || result==1;
fn scfg_template(p,n,host) {
    if !host && load8(p)==126 && n>1 && load8(p+1)!=47 {return 0;}
    let i=0;
    invariant i>=0 && i<=n;
    decreases n-i;
    while i<n {
        let b=load8(p+i);i=i+1;
        if b==37 {
            if i>=n {return 0;}
            b=load8(p+i);i=i+1;
            if b!=104 && b!=110 && (host || (b!=37 && b!=100 && b!=105 && b!=106 &&
                b!=108 && b!=112 && b!=114 && b!=117 && b!=67 && b!=76)) {return 0;}
        }else if (host && !shost_host_char(b)) || b==36 || b==96 {return 0;}
    }
    return 1;
}

// One allowlist for the file, -o and individual command-line switches.
// Check the syntax and allowlist even in an inactive block. Only selected
// templates are expanded and checked against the final destination.
fn scfg_apply(c,key,k,p,n,active) {
    if k<1 || k>64 || n<1 || n>4095 || !scfg_clean(p,n) {return 0;}
    if scfg_is(key,k,"hostname") {
        if scfg_bracketed(p,n,c+112) {p=p+1;n=n-2;}
        return n<=254 && scfg_template(p,n,1) && scfg_first(c+1152,p,n,active);
    }
    if scfg_is(key,k,"user") {return scfg_user(p,n) && scfg_first(c+896,p,n,active);}
    if scfg_is(key,k,"port") {return scfg_positive(c+8,p,n,65535,active);}
    if scfg_is(key,k,"stricthostkeychecking") {return scfg_scalar(c+16,scfg_flag(p,n,1),active);}
    if scfg_is(key,k,"batchmode") {return scfg_scalar(c+24,scfg_flag(p,n,0),active);}
    if scfg_is(key,k,"connecttimeout") {return scfg_scalar(c+32,scfg_time(p,n,0),active);}
    if scfg_is(key,k,"serveraliveinterval") {return scfg_scalar(c+40,scfg_time(p,n,1),active);}
    if scfg_is(key,k,"serveralivecountmax") {return scfg_positive(c+48,p,n,1000,active);}
    if scfg_is(key,k,"proxyjump") {return scfg_jump(c,p,n,active && !load8(c+1408));}
    if !scfg_template(p,n,0) {return 0;}
    if scfg_is(key,k,"identityfile") {return !active || scfg_add_id(c,p,n);}
    if scfg_is(key,k,"userknownhostsfile") {
        return !scfg_is(p,n,"none") && scfg_first(scfg_known(c),p,n,active);
    }
    if scfg_is(key,k,"controlpath") {return scfg_first(scfg_control(c),p,n,active);}
    return 0;
}

// A quote or escape marker contributes no byte. The last slot is
// reserved for the terminator even when the input ends mid-token.
requires i>=0 && i<=4095 && b>=0 && b<=255 && writable_bytes(out,4096);
reads bytes(out+i,1);
modifies bytes(out+i,1);
ensures result>=-1 && result<=4095;
ensures (result==-1)==(b!=0 && i==4095);
ensures !b || result<0 || (result==i+1 && load8(out+i)==b);
ensures b || result==i;
fn scfg_emit(out,i,b) {
    if !b {return i;}
    if i>=4095 {return -1;}
    store8(out+i,b);return i+1;
}

// Decode a single token without touching input. '#' at a field boundary
// starts a comment. A literal '#' inside a filename is ordinary data.
requires n>=0 && n<=16384 && readable_bytes(p,n) && writable_bytes(out,4096);
reads bytes(p,n),bytes(out,4096);
modifies bytes(out,4096);
ensures result>=0 && result<=n;
fn scfg_decode(p,n,out) {
    let quote=0;let escape=0;let i=0;let at=0;
    invariant i>=0 && i<=4095;
    invariant at>=0 && at<=n;
    decreases n-at;
    while at<n && (escape || quote || !shost_space(load8(p+at))) {
        let b=load8(p+at);at=at+1;
        if escape {
            if b!=92 && b!=34 && b!=39 && b!=35 && b!=32 {return 0;}
            escape=0;
        }else if b==92 {
            escape=1;b=0;
        }else if quote==b || (!quote && (b==34 || b==39)) {
            if quote {quote=0;}else {quote=b;}
            b=0;
        }
        i=scfg_emit(out,i,b);
        if i<0 {return 0;}
    }
    if !i || quote || escape {return 0;}
    store8(out+i,0);
    return at;
}
fn scfg_word(p,end,out) {
    let n=scfg_decode(p,end-p,out);
    if !n {return 0;}
    return shost_skip(p+n,end);
}
fn scfg_patterns(c,p,end) {
    let state=0;let out=scfg_buf(c);
    while p<end && load8(p)!=35 {
        p=scfg_word(p,end,out);
        if !p {return -1;}
        let neg=load8(out)==33;
        let pat=out+neg;let i=0;
        while load8(pat+i) {
            let b=load8(pat+i);
            if i>=1023 || (!shost_host_char(b) && b!=42 && b!=63) {return -1;}
            i=i+1;
        }
        if !i {return -1;}
        state=shost_merge(state,shost_glob(pat,i,c+640,load64(c+64)),neg);
    }
    return state==1;
}
// Return the next block's active bit, or -1 on a syntax or policy error.
fn scfg_line(c,p,n,active,cli) {
    let end=p+n;
    p=shost_skip(p,end);
    if p==end || load8(p)==35 {
        if cli {return -1;}
        return active;
    }
    let key=p;
    while p<end && !shost_space(load8(p)) && load8(p)!=61 {p=p+1;}
    let k=p-key;
    p=shost_skip(p,end);
    if p<end && load8(p)==61 {p=shost_skip(p+1,end);}
    if !k || k>64 || p==end || load8(p)==35 {return -1;}
    if !cli && scfg_is(key,k,"host") {return scfg_patterns(c,p,end);}
    let out=scfg_buf(c);
    p=scfg_word(p,end,out);
    if !p || (p<end && load8(p)!=35) || !scfg_apply(c,key,k,out,scfg_len(out,4096),active) {return -1;}
    return active;
}
fn scfg_scan(c,data,n) {
    if n<0 || n>1048576 || !cr_span(data,n) {return 0;}
    let p=data;let end=data+n;let active=1;
    while p<end {
        let len=shost_line_size(p,end-p);
        if len<0 {return 0;}
        active=scfg_line(c,p,len,active,0);
        if active<0 {return 0;}
        p=p+len;
        if p<end && load8(p)==13 {p=p+1;}
        if p<end {p=p+1;}
    }
    return 1;
}
