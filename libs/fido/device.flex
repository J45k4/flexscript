// Linux x86-64 USB FIDO HID discovery. Validate the report descriptor on
// the same open file description used for all subsequent device I/O.
import "hid.flex";

// Short HID items encode 0, 1, 2 or 4 little-endian bytes. Reject long
// items and any truncation before touching the payload.
fn fh_width(prefix) {
    if prefix==0xfe {return -1;}
    let size=prefix&3;
    if size==3 {return 4;}
    return size;
}
fn fh_value(p,size) {
    if size==4 {return cr_load32le(p);}
    if size==2 {return load8(p)+256*load8(p+1);}
    if size==1 {return load8(p);}
    return 0;
}
fn fh_usage(page,size,v) {
    if size==4 {
        if (v>>16)!=0xf1d0 {return 0;}
        return v&65535;
    }
    if page!=0xf1d0 {return 0;}
    return v;
}
// One unnumbered 64-octet Data report each way, with the FIDO input
// and output usages. Extra fields could shift or resize either report.
fn fh_field(seen,tag,usage,flags,size,count) {
    if size!=8 || count!=64 || (flags!=0 && flags!=2) {return -1;}
    if tag==0x80 && usage==0x20 && !(seen&1) {return seen|1;}
    if tag==0x90 && usage==0x21 && !(seen&2) {return seen|2;}
    return -1;
}
requires n>=0 && n<=4096 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==0 || result==1;
ensures !result || (n>0 && load8(p+n-1)==0xc0);
fn fh_descriptor(p,n) {
    if n<=0 || n>4096 || !cr_span(p,n) {return 0;}
    let at=0;let page=0;let usage=0;let size=0;let count=0;
    let app=0;let seen=0;
    invariant at>=0 && at<=n;
    invariant app==0 || app==1;
    invariant seen>=0 && seen<=3 && (app || !seen);
    decreases n-at;
    while at<n {
        let prefix=load8(p+at);let tag=prefix&252;
        at=at+1;
        if prefix==0xc0 {return at==n && app && seen==3 && !usage;}
        let width=fh_width(prefix);
        if width<=0 || at+width>n {return 0;}
        let v=fh_value(p+at,width);
        if tag==0x04 {
            if v!=0xf1d0 {return 0;}
            page=v;
        }else if tag==0x08 {
            if usage {return 0;}
            usage=fh_usage(page,width,v);
            if !usage {return 0;}
        }else if tag==0xa0 {
            if app || v!=1 || usage!=1 {return 0;}
            app=1;usage=0;
        }else if tag==0x14 {
            if v!=0 {return 0;} // Logical Minimum
        }else if tag==0x24 {
            if v!=255 {return 0;} // Logical Maximum
        }else if tag==0x74 {size=v;}
        else if tag==0x94 {count=v;}
        else if app && (tag==0x80 || tag==0x90) {
            seen=fh_field(seen,tag,usage,v,size,count);
            if seen<0 {return 0;}
            usage=0;
        }else {
            // Includes Report ID, global push/pop, ranges and features.
            return 0;
        }
        at=at+width;
    }
    return 0;
}

// linux/hidraw.h: hidraw_devinfo is 8 bytes, hidraw_report_descriptor
// is a 32-bit size followed by up to HID_MAX_DESCRIPTOR_SIZE bytes.
fn fh_probe(fd,w) {
    if syscall(16,fd,0x80084803,w,0,0,0)!=0 || cr_load32le(w)!=3 {return 0;} // BUS_USB
    if syscall(16,fd,0x80044801,w,0,0,0)!=0 {return 0;} // HIDIOCGRDESCSIZE
    let n=cr_load32le(w);
    if n<1 || n>4096 || syscall(16,fd,0x90044802,w,0,0,0)!=0
        || cr_load32le(w)!=n {return 0;} // HIDIOCGRDESC
    return fh_descriptor(w+4,n);
}
fn fh_open(path) {
    if !cr_span(path,1) {return -1;}
    let fd=syscall(2,path,0x80902,0,0,0,0); // RDWR | NOCTTY | NONBLOCK | CLOEXEC
    if fd<0 {return -1;}
    let w=cr_alloc(4100);
    let ok=w && fh_probe(fd,w);
    cr_free(w,4100);
    if !ok {syscall(3,fd,0,0,0,0,0);return -1;}
    return fd;
}
fn fido_open(path,timeout_ms) {
    if !fh_timeout(timeout_ms) {return 0;}
    return fido_hid_fd(fh_open(path),timeout_ms);
}

// HIDRAW_FIRST_MINOR = 0, HIDRAW_MAX_DEVICES = 64 (linux/hidraw.h).
fn fh_path(out,index) {
    if index<0 || index>=64 {return 0;}
    cr_copy(out,"/dev/hidraw",11);
    let pos=11;
    if index>=10 {store8(out+pos,48+index/10);pos=pos+1;}
    store8(out+pos,48+index%10);store8(out+pos+1,0);
    return out;
}
fn fido_find(start) {
    if start<0 || start>=64 {return -1;}
    let path=cr_alloc(14);
    if !path {return -1;}
    let index=start;
    while index<64 {
        let fd=fh_open(fh_path(path,index));
        if fd>=0 {
            syscall(3,fd,0,0,0,0,0);
            cr_free(path,14);
            return index;
        }
        index=index+1;
    }
    cr_free(path,14);
    return -1;
}
fn fido_open_index(index,timeout_ms) {
    let path=cr_alloc(14);
    if !path {return 0;}
    let d=fido_open(fh_path(path,index),timeout_ms);
    cr_free(path,14);
    return d;
}
