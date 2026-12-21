// Device meshes for a Studio document. Hold one buffer per distinct active
// source pose. Repeated instances borrow geometry and texture data while
// receiving independent materials, transforms, pick IDs and EXR mattes.
import "path/assets.flex";
import "../studio/links.flex";

// 0 project dir fd, 8 upload count, 16 failed track, 24 reserved,
// 32..287 per-track resource pointers. Each of the 32 resource records
// holds the 256-byte path, clip, optional ABC reader, pose key, GPU, pin.
fn rdna_tracks_create(project) {
    if !project || !load8(project) {return 0;}
    let c=alloc(9760);if c<=0 {return 0;}
    let mark=h_mark();let fd=syscall(2,h_dir(project),0x90000,0,0,0,0);h_reset(mark);
    if fd<0 {return ax_drop(c,9760);}
    store64(c,fd);return c;
}
fn rt_record(c,k) {return c+288+296*k;}
fn rt_release(p) {
    asset_abc_drop(load64(p+264));path_asset_drop(load64(p+280));
    bytes_fill(p,0,296);return 0;
}
fn rdna_tracks_drop(c) {
    if !c {return 0;}
    let k=0;while k<32 {rt_release(rt_record(c,k));k=k+1;}
    ax_close(load64(c));return ax_drop(c,9760);
}
fn rdna_track_asset(c,id) {
    if !c || id<1 || id>32 {return 0;}
    let p=load64(c+24+8*id);if !p {return 0;}return load64(p+280);
}
// Every component below the project is opened with O_NOFOLLOW. Keep the
// parent fd live while glTF/OBJ readers resolve any dependent files.
fn rt_open(c,row,abc,sec) {
    if !stu_safe_link(row) {return 0;}
    let root=load64(c);let fd=root;let name=h_take(256);
    bytes_copy(name,row,256);let at=name;let i=0;
    while load8(name+i) {
        if load8(name+i)==47 {
            store8(name+i,0);
            let dir=syscall(257,fd,at,0xb0000,0,0,0);
            if fd!=root {ax_close(fd);}
            if dir<0 {return 0;}
            fd=dir;at=name+i+1;
        }
        i=i+1;
    }
    let file=syscall(257,fd,at,0xa0900,0,0,0);let result=0;
    if file>=0 {
        if abc {result=asset_abc_reader_fd(file);}
        else {
            let path=h_join(h_cat("/proc/self/fd/",h_int(fd)),at);
            result=asset_model_fd(file,path,-1,load64(row+256),sec,0);
        }
    }
    if fd!=root {ax_close(fd);}return result;
}
fn rt_match(p,row) {
    return load8(p) && load64(p+256)==load64(row+256) && ax_same(p,row);
}
fn rt_key(p,sec) {
    if load64(p+256)<0 {return 0;}
    let reader=load64(p+264);if reader {return asset_abc_index(reader,sec);}return sec;
}
fn rt_acquire(c,row,sec,create) {
    let k=0;let reuse=0;let vacant=0;let old=0;
    while k<32 {
        let p=rt_record(c,k);let used=load64(p+288);
        if rt_match(p,row) {
            if load64(p+272)==rt_key(p,sec) {return p;}
            if !used {reuse=p;}
        }else if !used {
            if !load8(p) {vacant=p;}else {old=p;}
        }
        k=k+1;
    }
    if !create {return 0;}
    let p=reuse;
    if !p {
        p=vacant;if !p {p=old;}if !p {return 0;}
        rt_release(p);bytes_copy(p,row,264);
        if ax_ext(row,".abc") {
            if load64(row+256)>0 {return rt_release(p);}
            let reader=rt_open(c,row,1,0);if !reader {return rt_release(p);}
            store64(p+264,reader);
        }
    }
    let key=rt_key(p,sec);let reader=load64(p+264);let mesh=0;
    if reader {mesh=asset_abc_snapshot(reader,key);}else {mesh=rt_open(c,row,0,key);}
    if !mesh {return rt_release(p);}
    path_asset_drop(load64(p+280));store64(p+280,0);
    let gpu=path_asset(mesh);asset_free(mesh);
    if !gpu {return rt_release(p);}
    store64(p+280,gpu);store64(p+272,key);store64(c+8,load64(c+8)+1);return p;
}
// Pin matches first so changing track order cannot evict a later match.
// Call only after the previous renderer sample has finished using its world.
fn rdna_tracks_seek(c,s,us) {
    if !c || !s {return 0;}
    bytes_fill(c+16,0,272);let k=0;
    while k<32 {store64(rt_record(c,k)+288,0);k=k+1;}
    let mark=h_mark();let pass=0;
    while pass<2 {
        let id=1;
        while id<=studio_count(s) {
            let row=studio_linked(s,id);let dst=c+24+id*8;
            if row && !load64(dst) {
                let p=rt_acquire(c,row,studio_link_time(s,id,us),pass);
                if p {store64(dst,p);store64(p+288,1);}
                else if pass {store64(c+16,id);h_reset(mark);return 0;}
            }
            id=id+1;
        }
        pass=pass+1;
    }
    h_reset(mark);k=0;
    while k<32 {
        let p=rt_record(c,k);if load8(p) && !load64(p+288) {rt_release(p);}
        k=k+1;
    }
    return 1;
}
fn rdna_track_bind(c,s,id,w) {
    let a=rdna_track_asset(c,id);let row=studio_linked(s,id);
    if !a || !row {return 0;}
    let first=path_asset_bind(w,a);if !first {return 0;}
    let p=stu_pose(s,id);let i=0;
    while i<load64(a) {
        let m=load64(w+568)+(first+i)*96;
        if i<8 {
            let slot=row+288+i*64;
            if load64(slot+56) {
                store64(m,sc_rgb(load64(slot),load64(slot+8),load64(slot+16)));
                sc_words(m+8,slot+24,40);
            }
        }
        let rgb=load64(m);
        store64(m,sc_rgb((rgb&65535)*load64(p+80)>>12,((rgb>>16)&65535)*load64(p+88)>>12,
            (rgb>>32)*load64(p+96)>>12));
        let base=load64(row+280);
        if load64(p+104)!=(base&8191) {store64(m+8,load64(p+104));}
        if load64(p+112)!=((base>>13)&8191) {store64(m+16,load64(p+112));}
        if load64(p+120)!=(base>>26) {store64(m+24,load64(p+120));}
        i=i+1;
    }
    return first;
}
