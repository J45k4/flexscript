// Case-sensitive filename and username matching. Match host and Host use
// the case-folding known_hosts matcher. There is no shell or locale lookup.
import "config-expand.flex";

// A signed count advances over a complete bracket expression. Positive
// means a match, negative means a miss. Zero rejects malformed patterns.
requires n>=0 && n<=4095 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>= -n && result<=n;
ensures !result || result>=3 || result<= -3;
fn scfg_class(p,n,b) {
    if n<3 {return 0;}
    let neg=load8(p+1)==33 || load8(p+1)==94;
    let i=1+neg;let found=0;
    invariant i>=1+neg && i<=n;
    decreases n-i;
    while i<n && load8(p+i)!=93 {
        let low=load8(p+i);
        if low==47 || low==91 {return 0;}
        i=i+1;
        let high=low;
        if i+1<n && load8(p+i)==45 && load8(p+i+1)!=93 {
            high=load8(p+i+1);i=i+2;
            if high<low || high==47 || high==91 {return 0;}
        }
        if b>=low && b<=high {found=1;}
    }
    if i>=n || i==1+neg {return 0;}
    if found==neg {return -1-i;}
    return i+1;
}
// Inspect only the remaining pattern. -1 consumes a star, 0 is a miss,
// a positive count advances over a literal, '?' or complete byte class.
fn scfg_glob_step(p,n,ch,file) {
    if !n {return 0;}
    let b=load8(p);
    if b==42 {return -1;}
    if file && b==91 {
        let length=scfg_class(p,n,ch);
        if length>0 {return length;}
        return 0;
    }
    return b==63 || b==ch;
}
// A retry consumes another byte for the latest star. Otherwise the
// pattern advances, including when a class consumes multiple bytes.
fn scfg_glob(p,n,name,m,file) {
    if file && load8(name)==46 && load8(p)!=46 {return 0;}
    let i=0;let j=0;
    let star=0;let retry=0;
    while j<m {
        let step=scfg_glob_step(p+i,n-i,load8(name+j),file);
        if step== -1 {i=i+1;star=i;retry=j;}
        else if step>0 {i=i+step;j=j+1;}
        else if star {retry=retry+1;j=retry;i=star;}
        else {return 0;}
    }
    while i<n && load8(p+i)==42 {i=i+1;}
    return i==n;
}
// A wildcard is confined to one component. Check every expression even
// when an earlier component is missing or the Include is inactive.
fn scfg_meta(b) {return b==42 || b==63 || b==91;}
fn scfg_pattern(p,n) {
    if n<1 || load8(p+n-1)==47 {return 0;}
    let start=0;let wild=0;let i=0;let depth=0;
    while i<n {
        let b=load8(p+i);
        if b==47 {start=i+1;wild=0;}
        if b==36 || b==96 || b<32 || b==127 {return 0;}
        if scfg_meta(b) && !wild {
            if depth>=8 {return 0;}
            wild=1;depth=depth+1;
        }
        if b==91 {
            let length=scfg_class(p+i,n-i,0);
            if !length {return 0;}
            if length<0 {length= -length;}
            i=i+length;
        }else {i=i+1;}
        if i-start>1023 {return 0;}
    }
    return 1+(depth!=0);
}
// Linux getdents64. Require a terminator inside the record, never in the
// next record or outside the bytes actually returned by the kernel.
fn scfg_record(p,n) {
    if n<20 {return 0;}
    let size=load8(p+16)|(load8(p+17)<<8);
    if size<20 || size>n {return 0;}
    return size;
}
requires n>=1 && n<=8173 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>= -1 && result<=255 && result<n;
ensures result<=0 || load8(p+result)==0;
fn scfg_entry(p,n) {
    let count=0;
    invariant count>=0 && count<=n;
    decreases n-count;
    while count<n && load8(p+count) && load8(p+count)!=47 {count=count+1;}
    if !count || count>=n || count>255 || load8(p+count) {return -1;}
    if load8(p)==46 && (count==1 || (count==2 && load8(p+1)==46)) {return 0;}
    return count;
}
fn scfg_charge(slot,amount,limit) {
    let used=load64(slot);
    let next=used+amount;
    if used<0 || amount<0 || next<used || next>limit {return 0;}
    store64(slot,next);
    return 1;
}

// Sort full expanded pathnames in byte order, independently for each
// pattern. Nested calls append beyond the still-pending parent list.
fn scfg_before(a,b) {
    let i=0;
    while load8(a+i) && load8(a+i)==load8(b+i) {i=i+1;}
    return load8(a+i)<load8(b+i);
}
fn scfg_collect(c,first,path,n,required) {
    let count=load64(c+1528);
    if count>=256 || !scfg_charge(c+1520,1,256) || !scfg_clean(path,n) {return 0;}
    let item=cr_alloc(n+17);if !item {return 0;}
    store64(item,n);store64(item+8,required);scfg_save(item+16,path,n);
    let list=c+160768;let at=count;
    while at>first && scfg_before(path,load64(list+8*at-8)+16) {
        store64(list+8*at,load64(list+8*at-8));at=at-1;
    }
    store64(list+8*at,item);store64(c+1528,count+1);
    return 1;
}
fn scfg_join_size(prefix,name,suffix) {
    if prefix<0 || prefix>=4096 || name<1 || name>255 || suffix<0 || suffix>=4096 {return 0;}
    let size=prefix+name+suffix;
    if size>4095 {return 0;}
    return size;
}
// Once a filename has matched, copy it literally. In particular a '*'
// in a directory name must never turn into a second wildcard.
fn scfg_child(c,first,path,n,start,end,depth,name,len,out) {
    let size=scfg_join_size(start,len,n-end);
    if !size {return 0;}
    cr_copy(out,path,start);cr_copy(out+start,name,len);
    scfg_save(out+start+len,path+end,n-end);
    if end==n {return scfg_collect(c,first,out,size,1);}
    return scfg_walk(c,first,out,size,start+len+1,depth+1);
}
fn scfg_entries(c,first,path,n,start,end,depth,fd,buf) {
    while 1 {
        let size=syscall(217,fd,buf,8192,0,0,0);
        if !size {return 1;}
        if size>8192 || (size<0 && size!= -4) {return 0;}
        let p=buf;
        while size>0 {
            let rec=scfg_record(p,size);
            if !rec || !scfg_charge(c+1496,1,16384) {return 0;}
            let name=p+19;let len=scfg_entry(name,rec-19);
            if len<0 {return 0;}
            if len && scfg_glob(path+start,end-start,name,len,1) {
                let use=1;
                if end<n {
                    // Ignore non-directories in an intermediate component.
                    // Never follow a symlink advertised as a directory.
                    if syscall(262,fd,name,c+2432,256,0,0) {return 0;}
                    let kind=cr_load32le(c+2456)&0xf000;
                    if kind==0xa000 {return 0;}
                    use=kind==0x4000;
                }
                if use && !scfg_child(c,first,path,n,start,end,depth,name,len,buf+8192) {return 0;}
            }
            p=p+rec;size=size-rec;
        }
    }
    return 0;
}
fn scfg_walk(c,first,path,n,from,depth) {
    let i=from;
    while i<n && !scfg_meta(load8(path+i)) {i=i+1;}
    if i==n {return scfg_collect(c,first,path,n,0);}
    if depth>=8 {return 0;}
    let start=i;
    while start && load8(path+start-1)!=47 {start=start-1;}
    let end=i;
    while end<n && load8(path+end)!=47 {end=end+1;}
    let parent=scfg_config_parent(c,path,path+start);
    if parent<0 {return parent== -2;}
    let fd=syscall(257,parent,".",0xb0000,0,0,0);
    if syscall(3,parent,0,0,0,0,0) {
        if fd>=0 {syscall(3,fd,0,0,0,0,0);}
        return 0;
    }
    if fd<0 {return 0;}
    let buf=cr_alloc(12288);
    let ok=buf && scfg_entries(c,first,path,n,start,end,depth,fd,buf);
    cr_free(buf,12288);
    return !syscall(3,fd,0,0,0,0,0) && ok;
}
