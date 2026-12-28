// OpenSSH PROTOCOL.certkeys v01. Metadata checks common to transport
// verification and trust. The trust path also supplies a hostname and
// a trusted current time. No host critical options are implemented.
import "wire.flex";

fn shk_fold(c) {
    if c>=65 && c<=90 {return c+32;}
    return c;
}
fn shk_host_length(host) {
    if !cr_span(host,256) {return 0;}
    let i=0;
    while i<256 {
        let c=shk_fold(load8(host+i));
        if !c {return i;}
        if !(c>=97 && c<=122) && !(c>=48 && c<=57)
            && c!=45 && c!=46 && c!=95 && c!=58 && c!=37 {return 0;}
        i=i+1;
    }
    return 0;
}
requires n>=0 && n<=32768 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==0 || result==1;
ensures n || result;
ensures !result || !n || (load8(p)!=0 && load8(p+n-1)!=0);
fn shk_text(p,n) {
    let i=0;
    invariant i>=0 && i<=n;
    invariant !i || (load8(p)!=0 && load8(p+i-1)!=0);
    decreases n-i;
    while i<n {if !load8(p+i) {return 0;}i=i+1;}
    return 1;
}
fn shk_host_equal(p,n,host,hn) {
    if n!=hn {return 0;}
    let i=0;
    while i<n {
        if shk_fold(load8(p+i))!=shk_fold(load8(host+i)) {return 0;}
        i=i+1;
    }
    return 1;
}

fn shk_principal(c) {
    let name=sw_field(c);
    if !name || !sw_length(c) {return 0;}
    return name;
}
// Host certificates require an explicit principal. Compare the bare
// hostname literally, folding ASCII case only. A matching prefix of the
// list never excuses an invalid suffix. User identities may omit the list.
fn shk_principal_policy(type,count,left,host,found) {
    if left || count<0 || count>256 {return 0;}
    if type==1 {return !host;}
    return type==2 && count>0 && (!host || found==1);
}
fn shk_principals(c,p,n,type,host,hn) {
    sw_begin(c,p,n);
    let count=0;let found=0;
    while sw_left(c)>0 {
        let name=shk_principal(c);
        if !name || count>=256 || !shk_text(name,sw_length(c)) {return 0;}
        if host && shk_host_equal(name,sw_length(c),host,hn) {found=1;}
        count=count+1;
    }
    return shk_principal_policy(type,count,sw_left(c),host,found);
}

fn shk_ordered(a,an,b,bn) {
    let i=0;
    while i<an && i<bn {
        if load8(a+i)!=load8(b+i) {return load8(a+i)<load8(b+i);}
        i=i+1;
    }
    return an<bn;
}
// Extensions are name/data string pairs sorted strictly by name.
// Unknown noncritical extension data is opaque. For user identities
// only, check the framing of critical options without authorizing them.
fn shk_options(c,p,n) {
    sw_begin(c,p,n);
    let prev=0;let pn=0;
    while sw_left(c)>0 {
        let name=sw_field(c);let size=sw_length(c);
        if !name || size<1 || size>64 || !sw_field(c) {return 0;}
        if prev && !shk_ordered(prev,pn,name,size) {return 0;}
        let i=0;
        while i<size {
            let ch=load8(name+i);
            if ch<33 || ch>126 || ch==44 {return 0;}
            i=i+1;
        }
        prev=name;pn=size;
    }
    return sw_left(c)==0;
}

// The two wire timestamps are unsigned. Flipping the sign bit maps
// their order to signed comparisons, including "forever" (all ones).
fn shk_interval(after,before) {
    return (after^0x8000000000000000)<(before^0x8000000000000000);
}
fn shk_current(after,before,now) {
    return now>=0 && after>=0 && after<=now && (before<0 || now<before);
}
// Allowed key kinds are flags: plain 1, user certificate 2, host 4.
// Only authority lookup passes a host. Never treat a user certificate as
// a host certificate, even if its identity names a host.
fn shk_cert_policy(allowed,type,critical_n,after,before,host,now) {
    if !shk_interval(after,before) {return 0;}
    if type==1 {return (allowed&2) && !host;}
    return type==2 && (allowed&4) && !critical_n && (!host || shk_current(after,before,now));
}
fn shk_metadata(c,aux,allowed,host,hn,now) {
    if !sw_take(c,8) {return 0;} // serial
    let type=sw_get32(c);
    let key_id=sw_field(c);
    if !key_id || !shk_text(key_id,sw_length(c)) {return 0;}
    let names=sw_field(c);let names_n=sw_length(c);
    let after=sw_get64(c);let before=sw_get64(c);
    let critical=sw_field(c);let cn=sw_length(c);
    let extensions=sw_field(c);let en=sw_length(c);
    if !sw_field(c) || sw_length(c) {return 0;} // reserved
    return shk_cert_policy(allowed,type,cn,after,before,host,now)
        && shk_principals(aux,names,names_n,type,host,hn)
        && shk_options(aux,critical,cn) && shk_options(aux,extensions,en);
}
