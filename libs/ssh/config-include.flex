// Recursive configuration input. Each file has an independent active
// block and shares first-value slots, additive lists and resource limits.
// 1456 open files, 1464 files read, 1472 bytes read, 1480 Include patterns,
// 1488 directory work, 1496 entries scanned, 1504 system config directory
// (0 for a user file), 1512 permitted owner, 1520 glob results, 1528 pending
// results, 1536..1807 active (st_dev,st_ino) pairs for cycle detection.
import "config-glob.flex";

// Linux x86-64 stat bytes. Require a singly linked, owner-readable
// regular file. Forbid special bits and group/other writes.
fn scfg_file_meta(st,uid) {
    let mode=cr_load32le(st+24);let owner=cr_load32le(st+28);
    let n=load64(st+48);
    return uid>=0 && uid<=0xffffffff && (owner==uid || !owner)
        && (mode&0xff12)==0x8100 && load64(st+16)==1 && n>=0 && n<=1048576;
}
// Some unprivileged user namespaces report the filesystem root and
// system files with overflow uid 65534. Permit this only on read-only
// mounts, checked for every directory and the actual file descriptor.
fn scfg_system_mount(fd,uid,buf) {
    return uid!=65534 || (!syscall(138,fd,buf,0,0,0,0) && (load64(buf+80)&1));
}
fn scfg_config_parent(c,path,leaf) {
    // Charge path work even for a missing optional include.
    if !scfg_charge(c+1488,leaf-path+1,1048576) {return -1;}
    return scfg_directory(c,path,leaf,load64(c+1512),c+2432);
}
// Include aliases can name the same file. Compare the public device
// and inode words on the active path, then allow later sibling includes.
requires depth>=0 && depth<=16 && readable_bytes(stack,16*depth);
requires readable_bytes(st,16);
reads bytes(stack,16*depth),bytes(st,16);
modifies nothing;
ensures result==0 || result==1;
ensures depth!=0 || !result;
ensures depth!=1 || result==(load64(stack)==load64(st) && load64(stack+8)==load64(st+8));
fn scfg_repeated(stack,depth,st) {
    if !depth {return 0;}
    if load64(stack)==load64(st) && load64(stack+8)==load64(st+8) {return 1;}
    let i=1;
    invariant i>=1 && i<=depth;
    decreases depth-i;
    while i<depth {
        let rec=stack+16*i;
        if load64(rec)==load64(st) && load64(rec+8)==load64(st+8) {return 1;}
        i=i+1;
    }
    return 0;
}
fn scfg_push(c,st) {
    let depth=load64(c+1456);
    if depth<0 || depth>=17 || scfg_repeated(c+1536,depth,st) {return 0;}
    if !scfg_charge(c+1464,1,256) || !scfg_charge(c+1472,load64(st+48),4194304) {return 0;}
    cr_copy16(c+1536+16*depth,st);
    store64(c+1456,depth+1);
    return 1;
}
fn scfg_read(c,fd,uid,before) {
    let st=scfg_buf(c);
    if syscall(5,fd,st,0,0,0,0) || !scfg_file_meta(st,uid) || !crypto_equal(st,before,32)
        || (load64(c+1504) && !scfg_system_mount(fd,uid,st+144)) || !scfg_push(c,st) {return 0;}
    let n=load64(st+48);let data=cr_alloc(n+1);
    let ok=data && shost_read(fd,data,n) && !syscall(5,fd,st+144,0,0,0,0)
        && scfg_file_meta(st+144,uid) && shost_file_stable(st,n) && scfg_scan(c,data,n);
    cr_free(data,n+1);
    store64(c+1456,load64(c+1456)-1);
    return ok;
}
// A packaged system file may be a single symlink to a regular file.
// Read it as data, then traverse its target with the same system policy.
// User files never take this branch. No kernel symlink traversal is used.
fn scfg_system_link(c,dir,path,leaf) {
    let buf=cr_alloc(8192);if !buf {return 0;}
    let n=syscall(267,dir,leaf,buf,4096,0,0);
    let ok=0;
    if n>0 && n<4096 && scfg_clean(buf,n) {
        let prefix=leaf-path;
        if load8(buf)==47 {prefix=0;}
        if prefix+n<=4095 {
            cr_copy(buf+4096,path,prefix);
            scfg_save(buf+4096+prefix,buf,n);
            ok=scfg_load(c,buf+4096,prefix+n,0,0);
        }
    }
    cr_free(buf,8192);
    return ok;
}
fn scfg_open(c,dir,path,leaf,optional,link) {
    let uid=load64(c+1512);let st=c+2432;
    let r=syscall(262,dir,leaf,st,256,0,0); // AT_SYMLINK_NOFOLLOW
    if r {return optional && r== -2;}
    if link && load64(c+1504) && (cr_load32le(st+24)&0xf000)==0xa000 {
        return cr_load32le(st+28)==uid && scfg_system_link(c,dir,path,leaf);
    }
    if !scfg_file_meta(st,uid) {return 0;}
    // O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY.
    let fd=syscall(257,dir,leaf,0xa0900,0,0,0);
    if fd<0 {return 0;}
    let ok=scfg_read(c,fd,uid,st);
    return !syscall(3,fd,0,0,0,0,0) && ok;
}
fn scfg_load(c,path,n,optional,link) {
    if n<=0 || n>=4096 {return 0;}
    let leaf=scfg_leaf(path,n);if !load8(leaf) {return 0;}
    let dir=scfg_config_parent(c,path,leaf);
    if dir<0 {return optional && dir== -2;}
    let ok=scfg_open(c,dir,path,leaf,optional,link);
    return !syscall(3,dir,0,0,0,0,0) && ok;
}
fn scfg_results(c,first,ok) {
    let count=load64(c+1528);let i=first;
    while i<count {
        let item=load64(c+160768+8*i);let n=load64(item);
        if ok {ok=scfg_load(c,item+16,n,!load64(item+8),1);}
        cr_free(item,n+17);i=i+1;
    }
    store64(c+1528,first);
    return ok;
}
// Relative Include names follow OpenSSH's user/system base directories,
// even under -F and inside a nested file. Inserted bytes are literal.
fn scfg_include_path(c,p,n,out,pattern) {
    let base=load64(c+1504);let at=0;
    if load8(p)==126 {
        if base {return 0;}
        at=scfg_prefix(c,p,n,out);p=p+1;
    }else if load8(p)!=47 {
        if base {at=scfg_append(out,4096,0,base);at=scfg_append(out,4096,at,"/");}
        else {
            at=scfg_prefix(c,"~/.ssh/",7,out);
            at=scfg_append(out,4096,at,"/.ssh/");
        }
    }
    n=scfg_append(out,4096,at,p);
    if n<1 {return 0;}
    if pattern==1 {return scfg_load(c,out,n,1,1);}
    let first=load64(c+1528);
    let ok=scfg_walk(c,first,out,n,at,0);
    return scfg_results(c,first,ok);
}
fn scfg_includes(c,p,end,active) {
    let word=scfg_buf(c);
    while p<end && load8(p)!=35 {
        p=scfg_word(p,end,word);
        if !p || !scfg_charge(c+1480,1,512) {return 0;}
        let n=scfg_len(word,4096);
        let pattern=scfg_pattern(word,n);
        if !pattern || (load8(word)==126 && (load64(c+1504) || n<3 || load8(word+1)!=47)) {return 0;}
        if active {
            let path=cr_alloc(4096);
            let ok=path && scfg_include_path(c,word,n,path,pattern);
            cr_free(path,4096);
            if !ok {return 0;}
        }
    }
    return 1;
}

fn scfg_user_file(c,path) {
    let optional=!path;
    if optional {path="~/.ssh/config";}
    let n=scfg_len(path,4096);
    if n<=0 || !scfg_clean(path,n) {return 0;}
    let out=scfg_buf(c);
    if load8(path)==126 {
        let at=scfg_prefix(c,path,n,out);
        n=scfg_append(out,4096,at,path+1);
    }else {scfg_save(out,path,n);}
    return scfg_load(c,out,n,optional,0);
}
fn scfg_sources(c,path,system,owner) {
    if path && scfg_len(path,5)==4 && crypto_equal(path,"none",4) {return 1;}
    let uid=syscall(107,0,0,0,0,0,0);
    if uid<0 || uid>0xffffffff {return 0;}
    store64(c+1512,uid);
    if !scfg_user_file(c,path) {return 0;}
    if path {return 1;}
    let out=scfg_buf(c);
    if owner== -1 {
        if syscall(262,-100,"/",out,256,0,0) {return 0;}
        owner=cr_load32le(out+28);
        if owner!=0 && owner!=65534 {return 0;}
    }
    store64(c+1504,system);store64(c+1512,owner);
    let n=scfg_append(out,4096,0,system);
    n=scfg_append(out,4096,n,"/ssh_config");
    let ok=scfg_load(c,out,n,1,1);
    store64(c+1504,0);
    return ok;
}
