// The broker owns both local paths and every file descriptor. It never
// parses SFTP responses or receives a path, offset or mode from the worker.
import "sandbox.flex";
import "sftp-tree.flex";

// Reuse the SFTP transfer object's stat and pathname slots and the first
// 512 bytes of its staging workspace. No SSH or SFTP context lives here.
// 8 pinned parent, 16 source/staging fd, 24 basename, 32 named stage,
// 40 size, 48 direction, 56 final download stream state. A download stays
// private until the worker exits.
fn sb_local_size() {return sf_transfer_size()+512;}
fn sb_local_init(t,action) {
    store64(t,t+sf_transfer_size());store64(t+8,-1);store64(t+16,-1);
    store64(t+48,action);return t;
}
// A filesystem without anonymous staging needs a trusted, user-owned
// directory for the no-replace rename fallback.
fn sb_named_stage(t,dir,base) {
    let st=t+128;let uid=syscall(107,0,0,0,0,0,0);
    if uid<0 || syscall(5,dir,st,0,0,0,0) || cr_load32le(st+28)!=uid
        || (load64(st+24)&0xf012)!=0x4000 {return -1;}
    let file=sf_stage(load64(t),dir,base);
    if file>=0 {store64(t+32,1);}
    return file;
}
fn sb_local_open(t,path) {
    let put=load64(t+48)==sb_put();
    let base=sf_root(path,sf_local_path(t),0);if !base {return 0;}
    let dir=sf_parent(sf_local_path(t),base);if dir<0 {return 0;}
    store64(t+8,dir);store64(t+24,base);
    let kind=sf_local_kind(t,dir,base);
    let file= -1;
    if put {
        let size=load64(t+128+48);
        if kind!=0x8000 || load64(t+128+16)!=1 || !sb_size_ok(size) {return 0;}
        file=sf_open_input(t,dir,base,0);store64(t+40,size);
    }else {
        if kind!=0 {return 0;}
        file=sf_tmpfile(dir);
        if file<0 {file=sb_named_stage(t,dir,base);}
    }
    store64(t+16,file);return file>=0;
}
fn sb_local_close(t) {
    let file=load64(t+16);store64(t+16,-1);
    return file>=0 && sf_fd_close(file);
}
fn sb_local_put(t,fd,p) {
    let size=load64(t+40);let file=load64(t+16);let at=0;
    while at<size {
        let n=sb_block(size-at);
        if n<=0 || !sf_pread(file,p+1,n,at) || !sb_send(fd,p,sb_data(),n+1) {return 0;}
        at=at+n;
    }
    // A changed source, read failure or lost IPC channel withholds the
    // only record that allows publication of the remote staging file.
    return sf_local_eof(file,size,p) && sf_local_stable(t,load64(t+8),load64(t+24),file)
        && sb_local_close(t) && sb_send(fd,p,sb_commit(),1);
}
fn sb_local_get(t,fd,p,size) {
    store64(t+40,size);
    let left=size;
    while left>0 {
        let next=sb_next_record(fd,p,left);
        if next<0 || !sf_write_all(load64(t+16),p+1,left-next) {return 0;}
        left=next;
    }
    let terminal=sb_next_record(fd,p,left);
    store64(t+56,terminal);return terminal== -2;
}
fn sb_local_transfer(t,fd,p,remote,local) {
    let action=load64(t+48);let at=1;
    if !sb_local_open(t,local) {return 0;}
    if action==sb_put() {store64(p+1,load64(t+40));at=9;}
    let n=sf_path_size(remote);if !n {return 0;}
    cr_copy(p+at,remote,n);
    if !sb_post(fd,p,action,n+at) || !sb_accept(fd,p) {return 0;}
    let size=load64(p+1);
    if !sb_size_match(action,load64(t+40),size) {return 0;}
    if action==sb_put() {
        if !sb_local_put(t,fd,p) {return 0;}
    }else if !sb_local_get(t,fd,p,size) {return 0;}
    return sb_expect(fd,p,sb_exit()) && !load8(p+1);
}
fn sb_staged(mode,links,n,size,named) {
    return sb_size_ok(size) && n==size && (mode&0xfe7f)==0x8000
        && (named==0 || named==1) && links==named;
}
// Recheck the terminal stream state at the only point that can publish a
// file. An empty file also needs its own commit, status and normal exit.
fn sb_publishable(terminal,status,reaped,mode,links,n,size,named) {
    return terminal== -2 && status==0 && reaped==1 && sb_staged(mode,links,n,size,named);
}
fn sb_local_finish(t,status,reaped) {
    let dir=load64(t+8);let file=load64(t+16);let base=load64(t+24);
    let ok=status==0 && reaped==1;
    if file>=0 {
        let named=load64(t+32);let st=t+128;
        if load64(t+48)!=sb_get() || syscall(5,file,st,0,0,0,0) {ok=0;}
        else {
            ok=sb_publishable(load64(t+56),status,reaped,load64(st+24),load64(st+16),
                load64(st+48),load64(t+40),named);
            if named {
                let name=load64(t)+432;
                if !sb_local_close(t) {ok=0;}
                if load64(st+16)!=1 || !sf_same_name(t,dir,name) {ok=0;}
                else if !ok || syscall(316,dir,name,dir,base,1,0) {
                    syscall(263,dir,name,0,0,0,0);ok=0;
                }
            }else if ok && syscall(265,file,"",dir,base,4096,0) {ok=0;}
        }
        if load64(t+16)>=0 && !sb_local_close(t) {ok=0;}
    }else if load64(t+48)!=sb_put() {ok=0;}
    if dir>=0 && !sf_fd_close(dir) {ok=0;}
    cr_free(t,sb_local_size());return ok;
}
