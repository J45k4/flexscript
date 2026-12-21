import "links.flex";

// FLXSTU1, little endian. One 32-byte header, the pointer-free document up
// through the last live key, and no trailing data. The checksum catches
// accidental changes even when the changed word still falls in its range.
global STU_MAGIC=0x0031555453584c46;
// FLXSTU2 adds the fixed link bank between tracks and keys. Continue to
// write V1 for projects that have never enabled linked assets.
global STU_LINK_MAGIC=0x0032555453584c46;

fn stu_checksum(p,n){
    let h=0xcbf29ce484222325;let i=0;
    while i<n{h=(h^load8(p+i))*1099511628211;i=i+1;}return h;
}
fn stu_name_valid(p){
    let j=0;let visible=0;
    while j<32 && load8(p+j){
        let c=load8(p+j);if c<32 || c>126{return 0;}
        if c!=32{visible=1;}j=j+1;
    }
    if !visible || j==32{return 0;}
    while j<32{if load8(p+j){return 0;}j=j+1;}return 1;
}
fn stu_valid_doc(s){
    let count=studio_count(s);let keys=stu_nkeys(s);let d=stu_doc(s);
    if count<0 || count>STU_OBJECTS || keys<0 || keys>STU_KEYS{return 0;}
    if stu_duration(s)<1000 || stu_duration(s)>600000 || (!stu_has_links(s) && stu_duration(s)%1000){return 0;}
    if studio_time(s)<0 || studio_time(s)>stu_duration(s){return 0;}
    if stu_selected(s)<0 || stu_selected(s)>count{return 0;}
    if studio_showcase(s)<0 || studio_showcase(s)>1{return 0;}
    if load64(d+32)<count || load64(d+32)>999999999{return 0;}
    if load64(d+40)!=stu_has_links(s) || !stu_environment_valid(s){return 0;}
    let id=0;while id<=count{
        if !stu_valid_pose(id,stu_track(s,id)) || !stu_name_valid(stu_name(s,id)){return 0;}
        id=id+1;
    }
    let unused=stu_track(s,id);
    while unused<d+STU_KEY_START{if load64(unused){return 0;}unused=unused+8;}
    if stu_has_links(s){
        if !STU_LINK_ENABLED{return 0;}
        id=1;while id<=STU_OBJECTS{if !stu_link_valid(s,id){return 0;}id=id+1;}
    }
    let i=0;let last=-1;let time=-1;
    while i<keys{
        let k=stu_key(s,i);let owner=load64(k);let t=load64(k+8);
        if owner<0 || owner>count || owner<last || (owner==last && t<=time){return 0;}
        if t<0 || t>stu_duration(s){return 0;}
        if load64(k+16)!=load64(stu_track(s,owner)) || !stu_valid_pose(owner,k+16){return 0;}
        last=owner;time=t;i=i+1;
    }return 1;
}
fn stu_io(fd,op,p,n){
    while n>0{
        let done=syscall(op,fd,p,n,0,0,0);
        if done!=-4{if done<=0{return 0;}p=p+done;n=n-done;}
    }return 1;
}
fn stu_write_file(path,p,n){
    if !path || !load8(path) || label_len(path)>4050{return 0;}
    let tmp=alloc(4096);if tmp<=0{return 0;}
    let end=tmp+label_copy_text(tmp,path,4096);
    end=end+label_copy_text(end,".tmp.",8);end=end+label_dec(end,syscall(39,0,0,0,0,0,0),1);
    store8(end,46);let fd=-17;let i=0;
    while fd==-17 && i<16{
        label_dec(end+1,i,1);fd=syscall(2,tmp,0x800c1,384,0,0,0);i=i+1;
    }
    let ok=0;
    if fd>=0{
        ok=stu_io(fd,1,p,n) && !syscall(74,fd,0,0,0,0,0);
        if syscall(3,fd,0,0,0,0,0){ok=0;}
        if ok{ok=syscall(82,tmp,path,0,0,0,0)==0;}
        if !ok{syscall(87,tmp,0,0,0,0,0);}
    }
    syscall(11,tmp,4096,0,0,0,0);return ok;
}
fn studio_save(s,path){
    if !s || !path{return 0;}
    if load64(s+56){return stu_note(s,"Finish the current edit first");}
    if !stu_valid_doc(s){return stu_note(s,"Invalid scene packing");}
    let n=32+stu_doc_size(s);let tmp=alloc(n);
    if tmp<=0{return stu_note(s,"Insufficient memory");}
    let version=STU_MAGIC;if stu_has_links(s){version=STU_LINK_MAGIC;}
    store64(tmp,version);bytes_copy(tmp+16,s,16);
    bytes_copy(tmp+32,stu_doc(s),n-32);
    store64(tmp+8,stu_checksum(tmp+16,n-16));
    let ok=stu_write_file(path,tmp,n);syscall(11,tmp,n,0,0,0,0);
    if !ok{return stu_note(s,"Could not save scene");}
    stu_clean(s);stu_note(s,"Scene saved");return 1;
}
fn stu_read_doc(fd,stage){
    let head=stu_doc(stage)-32;
    if !stu_io(fd,0,head,32+STU_KEY_START){return 0;}
    if load64(head)==STU_LINK_MAGIC{
        if !STU_LINK_ENABLED || !stu_has_links(stage) ||
            !stu_io(fd,0,stu_link_row(stage,1),STU_LINK_BANK){return 0;}
    }else if load64(head)!=STU_MAGIC || load64(stu_doc(stage)+40){return 0;}
    let keys=stu_nkeys(stage);if keys<0 || keys>STU_KEYS{return 0;}
    if !stu_io(fd,0,stu_key(stage,0),keys*STU_KEY_BYTES){return 0;}
    let extra=-4;while extra==-4{extra=syscall(0,fd,stage+64,1,0,0,0);}
    if extra || load64(head+8)!=stu_checksum(head+16,16+stu_doc_size(stage)){return 0;}
    bytes_copy(stage,head+16,16);return stu_valid_doc(stage);
}
fn studio_load(s,path){
    if !s || !path{return 0;}
    if load64(s+56){return stu_note(s,"Finish the current edit first");}
    let fd=syscall(2,path,0x80800,0,0,0,0);
    if fd<0{return stu_note(s,"Cannot open scene");}
    let n=8192+STU_DOCUMENT;let stage=alloc(n);
    let ok=stage>0 && stu_read_doc(fd,stage);syscall(3,fd,0,0,0,0,0);
    if ok{
        bytes_copy(s,stage,16);bytes_copy(stu_doc(s),stu_doc(stage),stu_doc_size(stage));
        store64(s+16,0);studio_seek(s,studio_time(s));stu_reset_history(s);
    }
    if stage>0{syscall(11,stage,n,0,0,0,0);}
    if !ok{return stu_note(s,"Invalid scene file");}
    stu_note(s,"Scene loaded");return 1;
}
