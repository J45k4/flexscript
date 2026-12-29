// Opt-in local Git commit signing. No Git subprocess, agent or signing
// service is involved. Keep unsigned Git library callers independent.
import "merge.flex";
import "../fido/git.flex";

// Insert one folded gpgsig field immediately before the blank line. The
// native Git encoder has already rejected newlines in identity fields.
fn gsk_fold(b,armor,n) {
    if n<1 || n>1024 || load8(armor+n-1)!=10 {return 0;}
    let p=g_buf_data(b);let len=g_buf_len(b);let end=1;
    while end<len && (load8(p+end-1)!=10 || load8(p+end)!=10) {end=end+1;}
    if end>=len {return 0;}
    let signed=g_buf_new(len+2*n+8);if !signed {return 0;}
    g_buf_append(signed,p,end);g_buf_puts(signed,"gpgsig ");
    let i=0;
    while i<n {
        let c=load8(armor+i);g_buf_push(signed,c);
        i=i+1;if c==10 && i<n {g_buf_push(signed,32);}
    }
    g_buf_append(signed,p+end,len-end);
    return signed;
}
fn gsk_write(repo,b,dev,key,oid) {
    if b<=0 {return -1;}
    let w=cr_alloc(1088);let signed=0;
    if w && crypto_sha512(g_buf_data(b),g_buf_len(b),w) {
        let n=fgit_armor(dev,key,w,w+64);
        if n>0 {signed=gsk_fold(b,w+64,n);}
    }
    cr_free(w,1088);g_buf_free(b);
    if !signed {return g_set_err("security-key signing failed");}
    return go_write_commit(repo,signed,oid);
}
fn git_commit_create_sk(repo,tree,parents,author,committer,msg,oid,dev,key) {
    if dev<=0 || !fsg_key(key) {return g_set_err("expected an ssh:git security key");}
    return gsk_write(repo,go_commit_buffer(tree,parents,author,committer,msg),dev,key,oid);
}
// Cooperate with Git's loose-ref locking protocol. Never hold a lock
// across a touch or PIN prompt. Publication itself uses the standard
// native Git atomic file replacement and reflog path.
fn gsk_lock(path) {
    let fd=syscall(2,path,0xa00c1,420,0,0,0); // WRONLY | CREAT | EXCL | NOFOLLOW | CLOEXEC
    if fd<0 {return 0;}
    if syscall(3,fd,0,0,0,0,0) {g_unlink(path);return 0;}
    return 1;
}
fn gsk_branch(name) {
    return g_starts_with(name,"refs/heads/") && load8(name+11)!=0
        && !g_strstr(name,"..") && !g_strstr(name,"/.") && !g_strstr(name,"//")
        && !g_ends_with(name,"/") && !g_ends_with(name,".lock");
}
fn gsk_publish(repo,message,oid,out,before,exists,old) {
    let head=g_path_join(git_repo_git_dir(repo),"HEAD.lock");
    if !gsk_lock(head) {return g_set_err("cannot lock HEAD for signed commit");}
    let branch=0;
    if before {
        branch=g_strjoin2(g_path_join(git_repo_git_dir(repo),before),".lock");
        if g_mkdir_p(g_path_dirname(branch),493)<0 || !gsk_lock(branch) {
            g_unlink(head);
            return g_set_err("cannot lock branch for signed commit");
        }
    }
    let now=g_alloc(24);let rc= -1;
    if g_streq(before,git_head_symref(repo)) && exists==git_head_resolve(repo,now)
        && (!exists || g_oid_eq(old,now)) {
        rc=gm_commit_publish(repo,message,oid,out);
    }else {g_set_err("HEAD changed while signing");}
    if branch {g_unlink(branch);}
    g_unlink(head);
    return rc;
}
fn git_commit_staged_sk(repo,message,allow_empty,amend,out,dev,key) {
    if dev<=0 || !fsg_key(key) {return g_set_err("expected an ssh:git security key");}
    let before=git_head_symref(repo);let old=g_alloc(24);
    if before && !gsk_branch(before) {return g_set_err("expected a local branch for signing");}
    let exists=git_head_resolve(repo,old);
    if !before && !exists {return g_set_err("cannot resolve detached HEAD for signing");}
    let b=gm_commit_prepare(repo,message,allow_empty,amend);
    let oid=g_alloc(24);
    if gsk_write(repo,b,dev,key,oid)<0 {return -1;}
    // A user-presence prompt can be long. Refuse publication if another
    // process switched branches or advanced HEAD while it was pending.
    return gsk_publish(repo,message,oid,out,before,exists,old);
}

// Parse a single OpenSSH public line supplied by the verifier. Names in a
// comment never determine trust. The caller provides a 378-byte output.
fn gsk_public_line(p,n,out) {
    if n<1 || n>4096 || !cr_span(p,n) || !cr_span(out,378) {return -1;}
    if load8(p+n-1)==10 {n=n-1;}
    if n && load8(p+n-1)==13 {n=n-1;}
    let i=0;let split= -1;let end= -1;
    while i<n {
        let b=load8(p+i);if b<32 || b==127 {return -1;}
        if b==32 {
            if split<0 {split=i;}
            else if end<0 {end=i;}
        }
        i=i+1;
    }
    if end<0 {end=n;}
    if split<1 || end<=split+1 {return -1;}
    let size=crypto_unbase64(p+split+1,end-split-1,out,378);
    if !ssk_blob_size(size) || split>size-4 || cr_load32be(out)!=split
        || !crypto_equal(p,out+4,split) {return -1;}
    return size;
}
fn gsk_public_file(path,out) {
    let w=cr_alloc(4097);if !w {return -1;}
    let fd=syscall(2,path,0xa0900,0,0,0,0);let result= -1;
    if fd>=0 {
        if !syscall(5,fd,w,0,0,0,0) && (cr_load32le(w+24)&0xf000)==0x8000 {
            let n=load64(w+48);
            if n>0 && n<=4096 && syscall(0,fd,w,n+1,0,0,0)==n {result=gsk_public_line(w,n,out);}
        }
        syscall(3,fd,0,0,0,0,0);
    }
    cr_free(w,4097);return result;
}

// Remove exactly one signature header and its continuation lines, with
// no whitespace or encoding normalization of the remaining object bytes.
fn gsk_extract(p,n,w) {
    let at=0;let start= -1;let end=0;let used=0;
    while at<n {
        let line=at;
        while at<n && load8(p+at)!=10 {
            if !load8(p+at) || load8(p+at)==13 {return 0;}
            at=at+1;
        }
        if at==n {return 0;}
        if at==line {
            if start<=0 || !used {return 0;}
            store64(w,start);store64(w+8,end);return used;
        }
        let field=0;
        if at-line>=6 && crypto_equal(p+line,"gpgsig",6) {
            if start>=0 || at-line<=7 || load8(p+line+6)!=32 {return 0;}
            start=line;field=line+7;
        }else if start>=0 && line==end && load8(p+line)==32 {field=line+1;}
        at=at+1;
        if field {
            if at-field>1024-used {return 0;}
            cr_copy(w+16+used,p+field,at-field);used=used+at-field;end=at;
        }
    }
    return 0;
}
fn git_verify_commit_bytes_sk(p,n,pub,pn,uv) {
    if n<1 || !cr_span(p,n) || !ssk_blob_size(pn) || !cr_span(pub,pn) {return 0;}
    let size=1104+crypto_sha512_size();
    let w=cr_alloc(size);if !w {return 0;}
    let count=gsk_extract(p,n,w);
    let ctx=w+1104;let digest=w+1040;
    let ok=count && crypto_sha512_init(ctx)
        && crypto_sha512_update(ctx,p,load64(w))
        && crypto_sha512_update(ctx,p+load64(w+8),n-load64(w+8))
        && crypto_sha512_final(ctx,digest)
        && fido_git_verify(pub,pn,digest,w+16,count,uv);
    cr_free(w,size);return ok;
}
fn git_verify_commit_sk(repo,oid,pub,pn,uv) {
    let b=g_buf_new(4096);if !b {return 0;}
    let t=g_alloc(8);let actual=g_alloc(24);
    let ok=go_read_local(repo,oid,t,b)==0 && load64(t)==1;
    if ok {
        g_oid_hash_object("commit",g_buf_data(b),g_buf_len(b),actual);
        ok=g_oid_eq(actual,oid) && git_verify_commit_bytes_sk(g_buf_data(b),g_buf_len(b),pub,pn,uv);
    }
    g_buf_free(b);return ok;
}
