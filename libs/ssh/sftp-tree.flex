// Recursive transfers use exact roots. The server may supply only single
// validated child components, never a local path, mode or file type.
import "sftp-transfer.flex";

// Return the final component in a private, mutable copy. Accept an
// absolute path or a relative path (including ./). Never walk through ..
fn sf_root(path,copy,source) {
    let n=sf_path_size(path);if !n {return 0;}
    let i=load8(path)==47;let count=0;
    while i<n {
        let start=i;
        while i<n && load8(path+i)!=47 {i=i+1;}
        let len=i-start;
        if !(len==1 && load8(path+start)==46 && (i<n || source))
            && !sf_component(path+start,len) {return 0;}
        count=count+1;if count>128 {return 0;}
        if i==n {cr_copy(copy,path,n+1);return copy+start;}
        i=i+1;
    }
    return 0;
}
fn sf_parent(path,base) {
    let root=".";let start=path;
    if load8(path)==47 {root="/";start=start+1;}
    // O_PATH | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC. Open *each*
    // component this way, then keep the parent pinned until publication.
    let fd=syscall(257,-100,root,0x2b0000,0,0,0);
    while fd>=0 && start<base {
        let end=start;
        while end<base && load8(end)!=47 {end=end+1;}
        store8(end,0);
        let next=syscall(257,fd,start,0x2b0000,0,0,0);
        store8(end,47);sf_fd_close(fd);
        fd=next;start=end+1;
    }
    return fd;
}
fn sf_remote_parents(t,base) {
    let f=load64(t);let path=sf_remote(t);let a=t+64;
    let i=path+(load8(path)==47);
    while i<base {
        if load8(i)==47 {
            store8(i,0);
            let ok=ssh_sftp_lstat(f,path,a);
            store8(i,47);
            if !ok {return 0;}
            if (load64(a+32)&0xf000)!=0x4000 {return sf_local(f);}
        }
        i=i+1;
    }
    return 1;
}

// Do not use the untrusted READDIR attributes or d_type to decide
// whether to open a file. Missing, regular and directory are distinct.
fn sf_local_kind(t,dir,base) {
    let st=t+128;
    let r=syscall(262,dir,base,st,256,0,0); // AT_SYMLINK_NOFOLLOW
    if r== -2 {return 0;}
    if !r {return sf_node_type(5,load64(st+24),load64(st+48));}
    return -1;
}
fn sf_remote_kind(t) {
    let f=load64(t);let a=t+64;
    if !ssh_sftp_lstat(f,sf_remote(t),a) {
        if ssh_sftp_status(f)==2 {return 0;}
        return -1;
    }
    let kind=sf_node_type(load64(a),load64(a+32),load64(a+8));
    if kind<0 {sf_local(f);}
    return kind;
}
// A directory may have changed during enumeration. Recheck before
// using it as a parent, including directories we just asked to create.
fn sf_confirm_dir(t) {
    let kind=sf_remote_kind(t);
    if kind==0x4000 {return 1;}
    if kind==0x8000 {return sf_local(load64(t));}
    return 0;
}

// The name array preserves traversal order. A separate sorted index
// bounds comparisons of long common prefixes to 13 per new entry.
fn sf_tree_bytes() {return 4096*(256+8);}
fn sf_name_position(index,lo,hi,p,n) {
    while lo<hi {
        let mid=(lo+hi)/2;let q=load64(index+mid*8);
        let i=0;
        while i<n && load8(p+i)==load8(q+i) {i=i+1;}
        let order=load8(p+i)-load8(q+i);
        if !order {return -1;}
        if order<0 {hi=mid;}
        else {lo=mid+1;}
    }
    return lo;
}
// Store at most 4096 names *across the entire transfer*. A directory is
// fully validated and closed before we use the packet buffer for a child.
// Count each dot entry at most once to bound streams of skipped entries.
fn sf_store_name(t,first,p,n) {
    if sf_dot(p,n) {
        if load64(t+120)&n {return 0;}
        store64(t+120,load64(t+120)|n);return 1;
    }
    let count=load64(t+56);
    if first<0 || first>count || count>=4096 || !sf_component(p,n) {return 0;}
    let names=load64(t+48);let index=names+4096*256;
    let at=sf_name_position(index,first,count,p,n);
    if at<0 {return 0;}
    let i=count;
    while i>at {
        store64(index+i*8,load64(index+i*8-8));
        i=i-1;
    }
    let name=names+256*count;
    cr_copy(name,p,n+1);store64(index+at*8,name);store64(t+56,count+1);
    return 1;
}
fn sf_list_remote(t,first) {
    let f=load64(t);let name=f+512;
    if !ssh_sftp_opendir(f,sf_remote(t)) {return 0;}
    let n=ssh_sftp_readdir(f,name,4096,0);
    while n>0 {
        if !sf_store_name(t,first,name,n) {return sf_release(f,sf_local(f));}
        n=ssh_sftp_readdir(f,name,4096,0);
    }
    return sf_release(f,n==0);
}
fn sf_list_local(t,fd,first) {
    let buf=sf_frame(load64(t));
    while 1 {
        let n=syscall(217,fd,buf,32768,0,0,0); // getdents64
        if !n {return 1;}
        if n>32768 || (n<0 && n!= -4) {return 0;}
        let p=buf;
        while n>0 {
            let record=sf_dirent_size(p,n);
            if !record {return 0;}
            let len=0;
            while len<record-19 && load8(p+19+len) {len=len+1;}
            if len==record-19 || !sf_store_name(t,first,p+19,len) {return 0;}
            p=p+record;n=n-record;
        }
    }
    return 0;
}

fn sf_enter(t,dir,base,exists,first) {
    let f=load64(t);store64(t+120,0);
    if load64(t+8) {
        let fd=syscall(257,dir,base,0xb0000,0,0,0);
        if fd<0 {sf_local(f);return -1;}
        if !sf_local_stable(t,dir,base,fd) || !sf_list_local(t,fd,first) {
            sf_fd_close(fd);sf_local(f);return -1;
        }
        if (!exists && !ssh_sftp_mkdir(f,sf_remote(t),448)) || !sf_confirm_dir(t) {
            sf_fd_close(fd);return -1;
        }
        return fd;
    }
    if !sf_list_remote(t,first) || !sf_confirm_dir(t) {return -1;}
    if !exists && syscall(258,dir,base,448,0,0,0) {sf_local(f);return -1;} // mkdirat 0700
    let fd=syscall(257,dir,base,0x2b0000,0,0,0);
    if fd<0 {sf_local(f);return -1;}
    if exists && !sf_local_stable(t,dir,base,fd) {sf_fd_close(fd);sf_local(f);return -1;}
    return fd;
}

fn sf_visit(t,dir,base,local_n,level) {
    let f=load64(t);let upload=load64(t+8);let resume=load64(t+24);
    let local=sf_local_kind(t,dir,base);
    if local<0 || (upload && !local) || (!upload && local && !resume) {return sf_local(f);}
    let remote=sf_remote_kind(t);
    if remote<0 || (!upload && !remote) {return 0;}
    let source=remote;let dest=local;
    if upload {source=local;dest=remote;}
    if !sf_allow_node(source,dest,load64(t+16),resume,level) {return sf_local(f);}
    store64(f+16,0);
    if source==0x8000 {
        let size=0;let existing= -1;
        if upload {
            size=load64(t+128+48);
            if dest {existing=load64(t+64+8);}
        }else {
            size=load64(t+64+8);
            if dest {existing=load64(t+128+48);}
        }
        let left=sf_charge(load64(t+40),size);
        let prefix=sf_prefix(resume,existing,size);
        if left<0 || prefix<0 {return sf_local(f);}
        store64(t+40,left);
        if upload {return sf_upload_file(t,dir,base,dest,prefix,size);}
        if dest {return sf_resume_download(t,dir,base,prefix,size);}
        return sf_new_download(t,dir,base,size);
    }
    let i=load64(t+56);
    let fd=sf_enter(t,dir,base,dest,i);
    if fd<0 {return 0;}
    let last=load64(t+56);let path=sf_remote(t);let remote_n=sf_path_size(path);
    let ok=1;
    while ok && i<last {
        let name=load64(t+48)+256*i;let n=sw_len(name);
        let next=sf_child_size(local_n,n);
        if !next || !sf_child_size(remote_n,n) {ok=sf_local(f);}
        else {
            store8(path+remote_n,47);cr_copy(path+remote_n+1,name,n+1);
            ok=sf_visit(t,fd,name,next,level+1);
            store8(path+remote_n,0);
        }
        i=i+1;
    }
    if !sf_fd_close(fd) && ok {return sf_local(f);}
    return ok;
}

fn sf_transfer(f,local,remote,upload,recursive,resume,depth) {
    if !sf_start(f,0) || !sf_options(recursive,resume,depth) {return 0;}
    let t=cr_alloc(sf_transfer_size());if !t {return 0;}
    store64(t,f);store64(t+8,upload);store64(t+16,recursive);store64(t+24,resume);
    store64(t+32,depth);store64(t+40,1073741824);store64(t+48,0);store64(t+56,0);
    let base=sf_root(local,sf_local_path(t),upload);
    let leaf=sf_root(remote,sf_remote(t),!upload);
    let ok=0;
    if recursive {store64(t+48,cr_alloc(sf_tree_bytes()));}
    if base && leaf && (!recursive || load64(t+48)) {
        let dir=sf_parent(sf_local_path(t),base);
        if dir>=0 {
            ok=sf_remote_parents(t,leaf) && sf_visit(t,dir,base,sf_path_size(local),0);
            if !sf_fd_close(dir) && ok {ok=sf_local(f);}
        }
    }
    cr_free(load64(t+48),sf_tree_bytes());cr_free(t,sf_transfer_size());
    return ok;
}
fn ssh_sftp_download(f,remote,local,recursive,resume,depth) {
    return sf_transfer(f,local,remote,0,recursive,resume,depth);
}
fn ssh_sftp_upload(f,local,remote,recursive,resume,depth) {
    return sf_transfer(f,local,remote,1,recursive,resume,depth);
}
