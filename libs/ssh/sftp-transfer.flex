// Per-transfer state, independent of the lifetime of the SFTP context.
// 0 client, 8 upload, 16 recursive, 24 resume, 32 pipeline depth,
// 40 remaining bytes, 48 directory names, 56 count, 64 remote ATTRS,
// 120 dot entries seen, 128 initial and 272 current stat, 512 remote
// path, 4608 local path, 8704 remote stage. Each path includes its NUL.
import "sftp-pipeline.flex";

fn sf_transfer_size() {return 12800;}
fn sf_remote(t) {return t+512;}
fn sf_local_path(t) {return t+4608;}
fn sf_remote_tmp(t) {return t+8704;}
fn sf_fd_close(fd) {return syscall(3,fd,0,0,0,0,0)==0;}

// Linux x86-64 stat. Ignore atime, which our own verification may change.
// Use both the opened descriptor and its pinned parent/name for resumes.
fn sf_unchanged(a,b) {
    return load64(a)==load64(b) && load64(a+8)==load64(b+8)
        && load64(a+16)==load64(b+16) && load64(a+24)==load64(b+24)
        && load64(a+48)==load64(b+48) && load64(a+88)==load64(b+88)
        && load64(a+96)==load64(b+96) && load64(a+104)==load64(b+104)
        && load64(a+112)==load64(b+112);
}
fn sf_same_name(t,dir,base) {
    return !syscall(262,dir,base,t+272,256,0,0) && sf_unchanged(t+128,t+272);
}
fn sf_local_stable(t,dir,base,fd) {
    return !syscall(5,fd,t+272,0,0,0,0) && sf_unchanged(t+128,t+272) && sf_same_name(t,dir,base);
}
fn sf_tmpfile(dir) {
    return syscall(257,dir,".",0x490002,384,0,0); // O_TMPFILE | O_RDWR | O_CLOEXEC
}
fn sf_open_input(t,dir,base,append) {
    // O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY, plus
    // O_RDWR | O_APPEND only when actually extending a local prefix.
    let flags=0xa0900;
    if append {flags=flags|0x402;}
    let fd=syscall(257,dir,base,flags,0,0,0);
    if fd<0 {return -1;}
    // Two cooperating clients must not both verify and append the
    // same suffix. An advisory LOCK_EX | LOCK_NB lasts until close.
    if (append && syscall(73,fd,6,0,0,0,0)) || !sf_local_stable(t,dir,base,fd) {
        sf_fd_close(fd);return -1;
    }
    return fd;
}
fn sf_local_eof(fd,size,p) {
    let k=syscall(17,fd,p,1,size,0,0);
    while k== -4 {k=syscall(17,fd,p,1,size,0,0);}
    return !k;
}
fn sf_regular_attrs(f,path) {
    // Check an opened file with FSTAT. A path requests an additional
    // LSTAT without displacing that handle. Require both size and type.
    if path {
        if !sf_path(f,7,path) {return sf_local(f);}
    }else {sf_by_handle(f,8);}
    if !sf_receive_attrs(f) {return 0;}
    let a=sf_attributes(f);
    if sf_node_type(load64(a),load64(a+32),load64(a+8))!=0x8000 {return sf_local(f);}
    return a;
}
fn sf_check_remote(f,path,size) {
    let a=sf_regular_attrs(f,path);
    if !a {return 0;}
    if load64(a+8)!=size {return sf_local(f);}
    return 1;
}

// Resume never renames over the user's file. Download just the suffix
// into an unlinked scratch file, then append through the verified inode.
// With a single writer a failed append leaves a longer contiguous prefix.
fn sf_append_suffix(f,stage,fd,at,end) {
    let data=sf_scratch(f);
    while at<end {
        let n=sf_request_size(at,end);
        if !sf_pread(stage,data,n,at) || !sf_write_all(fd,data,n) {return 0;}
        at=at+n;
    }
    return 1;
}
fn sf_download_body(t,fd,stage,prefix,size) {
    let f=load64(t);let depth=load64(t+32);
    if !sf_acquire(f,3,sf_remote(t),1) {return 0;}
    let ok=sf_check_remote(f,0,size)
        && sf_pipeline(f,fd,0,prefix,depth,2)
        && sf_pipeline(f,stage,prefix,size,depth,0)
        && sf_remote_eof(f,size)
        && sf_check_remote(f,sf_remote(t),size);
    return sf_release(f,ok);
}
fn sf_resume_download(t,dir,base,prefix,size) {
    let f=load64(t);
    // Appending to a hard link could change a file outside this tree.
    if load64(t+128+16)!=1 {return sf_local(f);}
    let fd=sf_open_input(t,dir,base,prefix<size);
    if fd<0 {return sf_local(f);}
    let stage= -1;let ok=1;
    if prefix<size {
        stage=sf_tmpfile(dir);
        if stage<0 {
            stage=sf_named_stage(f,dir,base,2); // O_RDWR to read back the suffix
            if stage<0 || syscall(263,dir,f+432,0,0,0,0) {ok=sf_local(f);}
        }
    }
    if ok {ok=sf_download_body(t,fd,stage,prefix,size);}
    if ok && (!sf_local_stable(t,dir,base,fd) || !sf_append_suffix(f,stage,fd,prefix,size)
        || syscall(5,fd,t+128,0,0,0,0) || load64(t+128+48)!=size
        || load64(t+128+16)!=1 || !sf_same_name(t,dir,base)) {
        ok=sf_local(f);
    }
    if stage>=0 && !sf_fd_close(stage) && ok {ok=sf_local(f);}
    if !sf_fd_close(fd) && ok {ok=sf_local(f);}
    return ok;
}
fn sf_new_download(t,dir,base,size) {
    let f=load64(t);
    // Prefer linking the exact open inode. No second path lookup or
    // visible staging name, even if a different process wins the race.
    let stage=sf_tmpfile(dir);
    if stage>=0 {
        let ok=sf_download_body(t,-1,stage,0,size);
        if ok && syscall(265,stage,"",dir,base,4096,0) {ok=sf_local(f);} // AT_EMPTY_PATH
        if !sf_fd_close(stage) && ok {ok=sf_local(f);}
        return ok;
    }
    // Filesystems without O_TMPFILE use an exclusive random sibling
    // and no-replace rename. Check its identity again after closing.
    stage=sf_stage(f,dir,base);
    if stage<0 {return sf_local(f);}
    let ok=sf_download_body(t,-1,stage,0,size);
    let owned=!syscall(5,stage,t+128,0,0,0,0) && load64(t+128+16)==1;
    if !sf_fd_close(stage) && ok {ok=sf_local(f);}
    if owned && sf_same_name(t,dir,f+432) {
        if ok && !syscall(316,dir,f+432,dir,base,1,0) {return 1;} // RENAME_NOREPLACE
        syscall(263,dir,f+432,0,0,0,0);
    }
    if ok {return sf_local(f);}
    return 0;
}

// A fresh upload gets an exclusive, unpredictable sibling. SFTP v3
// RENAME fails if the destination exists. Never remove the destination.
fn sf_make_remote_tmp(t) {
    let remote=sf_remote(t);let tmp=sf_remote_tmp(t);let split=sf_path_size(remote);
    while split && load8(remote+split-1)!=47 {split=split-1;}
    if split>4095-43 || !sf_stage_name(load64(t),remote+split) {return 0;}
    cr_copy(tmp,remote,split);cr_copy(tmp+split,load64(t)+432,44);
    return 1;
}
// Even after a failed WRITE, capture the partially written file's
// metadata through its handle. Preserve the original transfer error.
fn sf_capture_stage(t,size) {
    let f=load64(t);if ssh_sftp_failed(f) {return 0;}
    let prior=ssh_sftp_status(f);
    let a=sf_regular_attrs(f,0);
    let known=a && load64(a+8)<=size;
    if known {cr_copy(t+64,a,ssh_sftp_attrs_size());}
    else if a {sf_local(f);}
    if prior && !ssh_sftp_failed(f) {store64(f+16,prior);}
    return known;
}
// SFTP v3 has no inode number. Reject any visible substitution before
// either RENAME or REMOVE. A trusted, stable parent is still necessary.
fn sf_same_stage(t) {
    let f=load64(t);let saved=t+64;
    if !sf_check_remote(f,sf_remote_tmp(t),load64(saved+8)) {return 0;}
    let a=sf_attributes(f);let common=load64(saved)&load64(a);
    if load64(saved+32)!=load64(a+32)
        || ((common&2) && (load64(saved+16)!=load64(a+16) || load64(saved+24)!=load64(a+24)))
        || ((common&8) && load64(saved+48)!=load64(a+48)) {return sf_local(f);}
    return 1;
}
fn sf_finish_upload(t,ok) {
    let f=load64(t);let tmp=sf_remote_tmp(t);
    if ok {
        if !sf_same_stage(t) {return 0;}
        if ssh_sftp_rename(f,tmp,sf_remote(t)) {return 1;}
    }
    if !ssh_sftp_failed(f) {
        let error=ssh_sftp_status(f);
        if sf_same_stage(t) {ssh_sftp_remove(f,tmp);}
        if !ssh_sftp_failed(f) {store64(f+16,error);}
    }
    return 0;
}
fn sf_verify_upload(t,dir,base,fd,prefix) {
    let f=load64(t);
    if !sf_check_remote(f,0,prefix)
        || !sf_pipeline(f,fd,0,prefix,load64(t+32),2) || !sf_remote_eof(f,prefix)
        || !sf_check_remote(f,sf_remote(t),prefix) || !sf_check_remote(f,0,prefix) {return 0;}
    if !sf_local_stable(t,dir,base,fd) {return sf_local(f);}
    return 1;
}
fn sf_upload_file(t,dir,base,exists,prefix,size) {
    let f=load64(t);
    let path=sf_remote(t);let flags=1;
    if !exists {
        if !sf_make_remote_tmp(t) {return sf_local(f);}
        path=sf_remote_tmp(t);flags=42; // WRITE | CREAT | EXCL
    }else if prefix<size {flags=7;} // READ | WRITE | APPEND, never truncate
    let fd=sf_open_input(t,dir,base,0);
    if fd<0 {return sf_local(f);}
    if !sf_acquire(f,3,path,flags) {sf_fd_close(fd);return 0;}
    let ok=(!exists || sf_verify_upload(t,dir,base,fd,prefix))
        && sf_pipeline(f,fd,prefix,size,load64(t+32),1);
    let staged=0;
    if exists {ok=ok && sf_check_remote(f,0,size);}
    else {
        staged=sf_capture_stage(t,size);
        if !staged {ok=0;}
        else if ok && load64(t+64+8)!=size {ok=sf_local(f);}
    }
    if ok && (!sf_local_eof(fd,size,sf_scratch(f)) || !sf_local_stable(t,dir,base,fd)) {
        ok=sf_local(f);
    }
    if !sf_fd_close(fd) && ok {ok=sf_local(f);}
    ok=sf_release(f,ok);
    if exists {return ok && sf_check_remote(f,path,size);}
    return staged && sf_finish_upload(t,ok);
}
