// File and -o parsing. Include restores the calling file's active bit.
import "config-include.flex";

// Match conditions are conjunctive. Within each comma list, require a
// positive match and let any matching !pattern veto it. Usernames are
// case-sensitive. Hostnames on both sides are folded to lowercase ASCII.
fn scfg_match_list(p,n,name,host) {
    let len=scfg_len(name,256);
    if n<1 || len<1 {return -1;}
    let state=0;let i=0;
    while i<n {
        let neg=load8(p+i)==33;
        i=i+neg;
        let start=i;
        while i<n && load8(p+i)!=44 {
            let b=load8(p+i);
            if b<=32 || b==127 || b==33 || (host && !shost_host_char(b) && b!=42 && b!=63 && b!=47) {return -1;}
            i=i+1;
        }
        let size=i-start;
        if !size || size>1023 || i==n-1 {return -1;}
        let hit=0;
        if host {hit=shost_glob(p+start,size,name,len);}
        else {hit=scfg_glob(p+start,size,name,len,0);}
        state=shost_merge(state,hit,neg);
        i=i+1;
    }
    return state==1;
}
fn scfg_subject(c,key,k) {
    if scfg_is(key,k,"host") {return c+160384;}
    if scfg_is(key,k,"originalhost") {return c+640;}
    if scfg_is(key,k,"localuser") {return c+128;}
    if scfg_is(key,k,"user") {
        if load8(c+896) {return c+896;}
        return c+128;
    }
    return 0;
}
fn scfg_condition(active,hit,neg) {
    if hit<0 {return -1;}
    return active && (hit!=neg);
}
fn scfg_match(c,p,end) {
    if !scfg_target(c,c+160384) {return -1;}
    let active=1;let count=0;let out=scfg_buf(c);
    while p<end && load8(p)!=35 {
        p=scfg_word(p,end,out);
        if !p {return -1;}
        let neg=load8(out)==33;
        let key=out+neg;let k=0;
        while load8(key+k) && load8(key+k)!=61 {k=k+1;}
        if !k {return -1;}
        if scfg_is(key,k,"all") {
            if count || neg || load8(key+k) || (p<end && load8(p)!=35) {return -1;}
            return 1;
        }
        let name=scfg_subject(c,key,k);
        if !name {return -1;} // includes exec, even after a failed criterion
        let pat=out;
        if load8(key+k) {pat=key+k+1;}
        else {
            if p==end || load8(p)==35 {return -1;}
            p=scfg_word(p,end,out);if !p {return -1;}
        }
        let hit=scfg_match_list(pat,scfg_len(pat,4096),name,name==c+640 || name==c+160384);
        active=scfg_condition(active,hit,neg);
        if active<0 {return -1;}
        count=count+1;
    }
    return active;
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
    if !cli && scfg_is(key,k,"match") {return scfg_match(c,p,end);}
    if !cli && scfg_is(key,k,"include") {
        if !scfg_includes(c,p,end,active) {return -1;}
        return active;
    }
    // A distribution can install protocol-specific proxy helpers under
    // unrelated Host patterns. Never interpret or execute their commands.
    if !active && load64(c+1504) {return 0;}
    if scfg_is(key,k,"proxycommand") {
        if !scfg_proxy(c,p,end,active) {return -1;}
        return active;
    }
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
