// SFTP v3 (draft-ietf-secsh-filexfer-02) over an ordered byte stream.
// Never use a peer's length as an allocation size.
import "wire.flex";

fn sf_packet_size(n) {return n>=5 && n<=262144;}
fn sf_next_id(id) {
    if id==0xffffffff {return 1;}
    return id+1;
}
fn sf_path_size(p) {
    if !cr_span(p,4096) {return 0;}
    let n=0;
    while n<4096 && load8(p+n) {n=n+1;}
    if n==4096 {return 0;}
    return n;
}
// INIT/VERSION use the ID slot for the version. An ordinary reply may be
// a STATUS instead of the requested type, but must carry the same ID.
fn sf_reply_header(c,expected,id) {
    let kind=sw_get8(c);
    if !sw_ok(c) || sw_get32(c)!=id || !sw_ok(c) {return 0;}
    if kind==expected || (kind==101 && expected!=2) {return kind;}
    return 0;
}
fn sf_status_code(c) {
    let code=sw_get32(c);
    if sw_left(c)<8 || !sw_field(c) || !sw_field(c) || sw_left(c)!=0 {return -1;}
    return code;
}
fn sf_extensions(c) {
    while sw_left(c)>0 {
        if !sw_field(c) || !sw_length(c) || !sw_field(c) {return 0;}
    }
    return sw_left(c)==0;
}
// HANDLE and DATA each end in exactly one string. Validate the entire
// remaining extent and the request bound before taking a borrowed view.
fn sf_final_string(c,min,max) {
    let at=sw_size(c);let size=load64(c+8);
    if !sw_fits(at,4,size) {return sw_error(c);}
    let p=load64(c)+at;let n=cr_load32be(p);
    if max>32768 || n<min || n>max || n+4!=size-at {return 0;}
    store64(c+16,size);store64(c+24,n);
    return p+4;
}
fn sf_handle_data(c) {return sf_final_string(c,0,256);}
fn sf_read_data(c,want) {return sf_final_string(c,1,want);}

// Internal staging only. Publish the seven words after checking the whole
// response, including all variable-length extensions and trailing bytes.
fn ssh_sftp_attrs_size() {return 56;}
fn sf_fixed_size(flags) {
    let n=0;
    if flags&1 {n=n+8;}
    if flags&2 {n=n+8;}
    if flags&4 {n=n+4;}
    if flags&8 {n=n+8;}
    return n;
}
// p contains exactly sf_fixed_size(flags) bytes in v3 field order.
fn sf_unpack_attrs(p,a,flags) {
    let size=0;let uid=0;let gid=0;let mode=0;let atime=0;let mtime=0;
    if flags&1 {size=cr_load64be(p);p=p+8;}
    if flags&2 {uid=cr_load32be(p);gid=cr_load32be(p+4);p=p+8;}
    if flags&4 {mode=cr_load32be(p);p=p+4;}
    if flags&8 {atime=cr_load32be(p);mtime=cr_load32be(p+4);}
    store64(a,flags);store64(a+8,size);store64(a+16,uid);store64(a+24,gid);
    store64(a+32,mode);store64(a+40,atime);store64(a+48,mtime);
    return 1;
}
fn sf_attrs(c,a) {
    let flags=sw_get32(c);
    if !sw_ok(c) || (flags & ~0x8000000f) {return 0;}
    let p=sw_take(c,sf_fixed_size(flags));
    if !p {return 0;}
    sf_unpack_attrs(p,a,flags);
    if flags&0x80000000 {
        let count=sw_get32(c);
        if !sw_ok(c) || count>sw_left(c)/8 {return 0;}
        while count {
            if !sw_field(c) || !sw_field(c) {return 0;}
            count=count-1;
        }
    }
    return 1;
}
// READDIR filenames are components. REALPATH and READLINK return paths.
// Never parse the server's display-oriented longname as a filename.
fn sf_entry(c,a,component) {
    let p=sw_field(c);
    if !p {return 0;}
    let n=sw_length(c);
    if n<1 || n>4095 {return 0;}
    let i=0;
    while i<n {
        let b=load8(p+i);
        if !b || (component && b==47) {return 0;}
        i=i+1;
    }
    if !sw_field(c) || !sf_attrs(c,a) {return 0;}
    return n;
}
// Each entry needs at least two length fields, a name byte and flags.
// Validate the full batch before exposing even its first name.
fn sf_names(c,a,component) {
    let count=sw_get32(c);
    if !sw_ok(c) || !count || (!component && count!=1) || count>sw_left(c)/13 {return 0;}
    let p=sw_take(c,0);
    let n=sw_left(c);
    let i=0;
    while i<count {
        if !sf_entry(c,a,component) {return 0;}
        i=i+1;
    }
    if sw_left(c)!=0 {return 0;}
    sw_begin(c,p,n);
    return count;
}

// The extra one-byte read at the bound distinguishes EOF from overflow.
fn sf_request_size(at,limit) {
    if at<0 || at>limit {return 0;}
    if at==limit {return 1;}
    if limit-at>32768 {return 32768;}
    return limit-at;
}
fn sf_advance(at,n,limit) {
    if at<0 || n<=0 || n>32768 || at>0x7fffffffffffffff-n || at+n>limit {return -1;}
    return at+n;
}
