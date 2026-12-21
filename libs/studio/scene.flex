// Pointer-free scene data and evaluated poses are separate. Seeking never edits
// a document, including when a track holds its first or last key past its range.
import "../../lib/bytes.flex";
import "../math/fixed3.flex";
import "../gui/labels.flex";

// Optional host-supplied mesh. This keeps standalone primitive-only hosts compatible.
global STU_MESH_ENABLED=0;
global STU_LINK_ENABLED=0;
global STU_OPTICS_ENABLED=0;
// Optional progressive host. The callback reads the requested mode, sample
// target and motion state, then returns one updated preview per event poll.
global STU_TRACE_ENABLED=0;
global STU_TRACE_DEFAULT=0;
global STU_TRACE_SAMPLES=8;
global STU_OBJECTS=32;
global STU_KEYS=512;
global STU_TRACK_BYTES=160;
global STU_KEY_BYTES=144;
global STU_KEY_START=5344;   // 64 + (32 objects + camera) * 160
global STU_LINK_BYTES=800;  // path, clip, clock, eight material slots
global STU_LINK_BANK=25600; // 32 * 800, present only in linked documents
global STU_DOCUMENT=104672; // 5344 + 25600 + 512 * 144
global STU_HISTORY=65;      // current version and 64 changes
global STU_SLOT=104704;     // 32 bytes of metadata + a document
global STU_Q=65536;
global STU_COLOR=4096;

// State metadata (bytes): time 0, selected track 8, playing 16, looping 24,
// history cursor/first/last 32..48, transaction 56, status 64, saved version
// 72, version counter 80. Transient viewport state: path 88, target 96,
// displayed 104, fast interaction 112, snapshot (1 requested, 2 active) 120.
// Camera at 128..183, snapshot result 184 and refresh flag 192. Poses at
// 256 are 16-word records. The remaining allocation holds document and history.
fn stu_bytes(){return 8192+STU_DOCUMENT+STU_HISTORY*STU_SLOT;}
fn stu_doc(s){return s+8192;}
fn studio_time(s){return load64(s);}
fn studio_count(s){return load64(stu_doc(s));}
fn stu_nkeys(s){return load64(stu_doc(s)+8);}
fn studio_showcase(s){return load64(stu_doc(s)+16);}
fn stu_duration(s){return load64(stu_doc(s)+24);}
fn stu_selected(s){return load64(s+8);}
fn stu_playing(s){return load64(s+16);}
fn stu_note(s,message){store64(s+64,message);return 0;}
fn stu_track(s,id){return stu_doc(s)+64+id*STU_TRACK_BYTES;}
fn stu_name(s,id){return stu_track(s,id)+128;}
fn stu_pose(s,id){return s+256+id*128;}
fn studio_object(s,index){
    if index<0 || index>=studio_count(s){return 0;}
    return stu_pose(s,index+1);
}
fn stu_has_links(s){return load64(stu_doc(s)+40)==1;}
fn stu_link_row(s,id){return stu_doc(s)+STU_KEY_START+(id-1)*STU_LINK_BYTES;}
fn stu_key(s,index){return stu_doc(s)+STU_KEY_START+stu_has_links(s)*STU_LINK_BANK+index*STU_KEY_BYTES;}
fn stu_doc_size(s){return stu_key(s,stu_nkeys(s))-stu_doc(s);}

// Camera track words: 0, target XYZ (Q16), yaw and elevation (millidegrees),
// distance (Q16), focal length (thousandths of a millimeter), roll in
// millidegrees, axial focus (Q16), f-number (Q16) and shutter angle in
// millidegrees. A zero focus follows
// the target. A zero f-number closes the pupil to a pinhole.
fn studio_roll(s){return label_round(load64(stu_pose(s,0)+64)*314159265,18000000);}
fn studio_focus(s){return load64(stu_pose(s,0)+72);}
fn studio_fstop(s){return load64(stu_pose(s,0)+80);}
fn studio_shutter(s){return load64(stu_pose(s,0)+88);}
fn studio_camera(s){
    let p=stu_pose(s,0);let out=s+128;
    let yaw=load64(p+32);let pitch=load64(p+40);let d=load64(p+48);
    let horiz=d*fixed3_cos(pitch)/1000000;
    store64(out,load64(p+8)+horiz*fixed3_sin(yaw)/1000000);
    store64(out+8,load64(p+16)+d*fixed3_sin(pitch)/1000000);
    store64(out+16,load64(p+24)+horiz*fixed3_cos(yaw)/1000000);
    bytes_copy(out+24,p+8,24);store64(out+48,load64(p+56));return out;
}
fn stu_default_camera(p,showcase){
    bytes_fill(p,0,128);store64(p+32,18000);store64(p+40,14000);
    store64(p+48,8*STU_Q);store64(p+56,50000);
    if showcase{
        // Frame the station from the opening eye with a level horizon.
        store64(p+16,-15728);store64(p+32,7580);store64(p+40,5752);
        store64(p+48,823957);store64(p+56,25700);
    }
    return 1;
}

// Validation is shared by the inspector, transforms and scene loader.
fn stu_low(id,field){
    if field<=3{return -1000*STU_Q;}
    if !id{
        if field==4{return -3600000;}if field==5{return -89000;}
        if STU_OPTICS_ENABLED && field==8{return -3600000;}
        if field==6{return STU_Q/4;}if field==7{return 12000;}return 0;
    }
    if field<=6{return -62831853;}
    if field<=9{return 655;}return 0;
}
fn stu_high(id,field){
    if field<=3{return 1000*STU_Q;}
    if !id{
        if field==4{return 3600000;}if field==5{return 89000;}
        if STU_OPTICS_ENABLED{
            if field==8{return 3600000;}if field==9{return 4096*STU_Q;}
            if field==10{return 256*STU_Q;}if field==11{return 360000;}
        }
        if field==6{return 1024*STU_Q;}if field==7{return 240000;}return 0;
    }
    if field<=6{return 62831853;}
    if field<=9{return 128*STU_Q;}
    if field==15{return 256*STU_COLOR;}return STU_COLOR;
}
fn stu_bounded(id,field,value){
    if !id && STU_OPTICS_ENABLED && field==10 && value>0 && value<16384{return 0;}
    return label_clamp(value,stu_low(id,field),stu_high(id,field));
}
fn stu_valid_pose(id,p){
    if !id && load64(p){return 0;}
    if id && (load64(p)<1 || load64(p)>3+STU_MESH_ENABLED){return 0;}
    let j=1;while j<16{
        let n=load64(p+j*8);if n!=stu_bounded(id,j,n){return 0;}
        j=j+1;
    }return 1;
}
fn stu_kind_name(kind){
    if kind==1{return "Sphere";}if kind==2{return "Box";}
    if kind==3{return "Point light";}if kind==4{return "Mesh";}return "Camera";
}
fn stu_rgb(p,rgb){
    let j=0;while j<3{
        store64(p+80+j*8,label_round(((rgb>>(16-j*8))&255)*STU_COLOR,255));
        j=j+1;
    }return 1;
}
fn stu_as_rgb(p){
    let j=0;let rgb=0;while j<3{
        rgb=(rgb<<8)|label_round(load64(p+80+j*8)*255,STU_COLOR);j=j+1;
    }return rgb;
}

// Full-pose keys sort by track, then by time. An object deletion compacts both
// the track array and these IDs so the next renderer ID buffer is unambiguous.
fn stu_lower(s,id,t){
    let lo=0;let hi=stu_nkeys(s);
    while lo<hi{
        let mid=(lo+hi)/2;let k=stu_key(s,mid);
        if load64(k)<id || (load64(k)==id && load64(k+8)<t){lo=mid+1;}
        else{hi=mid;}
    }return lo;
}
fn stu_at(s,id,t){
    let i=stu_lower(s,id,t);
    if i>=stu_nkeys(s){return 0;}
    let k=stu_key(s,i);if load64(k)!=id || load64(k+8)!=t{return 0;}return k;
}
fn stu_animated(s,id){
    let i=stu_lower(s,id,0);return i<stu_nkeys(s) && load64(stu_key(s,i))==id;
}
// Interpolate relative aperture (1/N). Passing through an f-number near
// zero on the way to a pinhole would otherwise open an enormous pupil.
fn stu_aperture(a,b,dt,span){
    if a==b{return a;}
    if a{a=label_round(4294967296,a);}if b{b=label_round(4294967296,b);}
    let iris=a+label_round((b-a)*dt,span);
    if !iris{return 0;}return label_clamp(label_round(4294967296,iris),16384,256*STU_Q);
}
fn stu_evaluate(s,id){
    let t=studio_time(s);let p=stu_pose(s,id);
    let right=stu_lower(s,id,t);let a=0;let b=0;
    if right>0 && load64(stu_key(s,right-1))==id{a=stu_key(s,right-1);}
    if right<stu_nkeys(s) && load64(stu_key(s,right))==id{b=stu_key(s,right);}
    if !a && !b{return bytes_copy(p,stu_track(s,id),128);}
    if !a || (b && load64(b+8)==t){return bytes_copy(p,b+16,128);}
    if !b{return bytes_copy(p,a+16,128);}
    let dt=t-load64(a+8);let span=load64(b+8)-load64(a+8);
    let j=0;while j<128{
        let v=load64(a+16+j);let w=load64(b+16+j);
        if !id && j==72 && (v || w){
            if !v{v=load64(a+64);}if !w{w=load64(b+64);}
        }
        let value=v+label_round((w-v)*dt,span);
        if !id && j==80{value=stu_aperture(v,w,dt,span);}
        store64(p+j,value);j=j+8;
    }return p;
}
fn studio_seek(s,t){
    store64(s,label_clamp(t,0,stu_duration(s)));let i=0;
    while i<=studio_count(s){stu_evaluate(s,i);i=i+1;}return 1;
}
fn stu_frame(t){return (t*24+500)/1000;}
fn stu_frame_time(frame){return (frame*1000+12)/24;}
fn stu_step(s,delta){
    store64(s+16,0);return studio_seek(s,stu_frame_time(stu_frame(studio_time(s))+delta));
}
fn stu_play(s){
    if !stu_playing(s) && studio_time(s)==stu_duration(s){studio_seek(s,0);}
    store64(s+16,!stu_playing(s));return 1;
}
fn stu_tick(s,elapsed){
    if !stu_playing(s) || elapsed<=0{return 0;}
    let t=studio_time(s)+elapsed;let end=stu_duration(s);
    if t>=end{
        if load64(s+24){t=t%end;}else{t=end;store64(s+16,0);}
    }return studio_seek(s,t);
}
fn stu_jump(s,direction){
    let id=stu_selected(s);let t=studio_time(s);let i=stu_lower(s,id,t);
    if direction<0{i=i-1;}else if stu_at(s,id,t){i=i+1;}
    if i<0 || i>=stu_nkeys(s) || load64(stu_key(s,i))!=id{return 0;}
    store64(s+16,0);return studio_seek(s,load64(stu_key(s,i)+8));
}
fn stu_key_put(s,id){
    let t=studio_time(s);let k=stu_at(s,id,t);
    if !k{
        let n=stu_nkeys(s);
        if n>=STU_KEYS{return stu_note(s,"Key limit reached");}
        let at=stu_lower(s,id,t);
        // bytes_copy is a forward copy. Shift to the right last record first.
        let i=n;while i>at{
            bytes_copy(stu_key(s,i),stu_key(s,i-1),STU_KEY_BYTES);i=i-1;
        }
        store64(stu_doc(s)+8,n+1);k=stu_key(s,at);
        store64(k,id);store64(k+8,t);
    }
    bytes_copy(k+16,stu_pose(s,id),128);return 1;
}
fn stu_key_remove(s,id){
    let t=studio_time(s);let k=stu_at(s,id,t);
    if !k{return stu_note(s,"No key at the playhead");}
    let n=stu_nkeys(s);let i=stu_lower(s,id,t);
    bytes_copy(k,k+STU_KEY_BYTES,(n-i-1)*STU_KEY_BYTES);
    store64(stu_doc(s)+8,n-1);
    if !stu_animated(s,id){bytes_copy(stu_track(s,id),stu_pose(s,id),128);}
    stu_evaluate(s,id);return 1;
}
fn stu_retime(s,t){
    let id=stu_selected(s);let from=studio_time(s);
    if t<0 || t>stu_duration(s) || !stu_at(s,id,from) || stu_at(s,id,t){return 0;}
    let temp=s+4608;bytes_copy(temp,stu_pose(s,id),128);
    stu_key_remove(s,id);studio_seek(s,t);bytes_copy(stu_pose(s,id),temp,128);
    return stu_key_put(s,id);
}

// Edits on an animated track automatically key the evaluated pose. An
// unanimated track stays static until the user places its first key.
fn stu_apply(s,id){
    let shape=stu_pose(s,id);
    if id && (load64(shape)==1 || load64(shape)==4){
        store64(shape+64,load64(shape+56));store64(shape+72,load64(shape+56));
    }
    if stu_animated(s,id){
        if !stu_key_put(s,id){stu_evaluate(s,id);return 0;}
    }else{bytes_copy(stu_track(s,id),stu_pose(s,id),128);}
    return 1;
}
fn stu_value(s,id,field,n){
    let p=stu_pose(s,id)+field*8;let next=stu_bounded(id,field,n);
    if load64(p)==next{return 0;}
    store64(p,next);return stu_apply(s,id);
}
fn stu_add(s,kind){
    if kind<1 || kind>3+STU_MESH_ENABLED{return 0;}
    if studio_count(s)>=STU_OBJECTS{return stu_note(s,"Object limit reached");}
    let id=studio_count(s)+1;let p=stu_track(s,id);bytes_fill(p,0,STU_TRACK_BYTES);
    let serial=load64(stu_doc(s)+32)+1;if serial>999999999{serial=id;}
    store64(stu_doc(s)+32,serial);
    let n=label_copy_text(p+128,stu_kind_name(kind),32);
    store8(p+128+n,32);label_dec(p+129+n,serial,2);
    store64(p,kind);bytes_copy(p+8,stu_pose(s,0)+8,24);
    let dx=0;if id>1{dx=((id-2)%4+1)*STU_Q*3/4;if id%2{dx=-dx;}}
    store64(p+8,stu_bounded(id,1,load64(p+8)+dx));
    store64(p+56,STU_Q);store64(p+64,STU_Q);store64(p+72,STU_Q);
    stu_rgb(p,0x68adff);store64(p+104,512);store64(p+112,1536);
    if kind==2{stu_rgb(p,0xff9163);}
    if kind==4{stu_rgb(p,0xe3d5c7);store64(p+104,760);store64(p+112,1470);}
    if kind==3{
        stu_rgb(p,0xffdfae);store64(p+120,8*STU_COLOR);
        store64(p+16,stu_bounded(id,2,load64(p+16)+2*STU_Q));
    }
    bytes_copy(stu_pose(s,id),p,128);store64(stu_doc(s),id);store64(s+8,id);
    stu_note(s,"Object added");return id;
}
fn stu_remove(s){
    let id=stu_selected(s);if !id{return stu_note(s,"The camera is part of every scene");}
    let count=studio_count(s);
    bytes_copy(stu_track(s,id),stu_track(s,id+1),(count-id)*STU_TRACK_BYTES);
    bytes_fill(stu_track(s,count),0,STU_TRACK_BYTES);
    if stu_has_links(s){
        bytes_copy(stu_link_row(s,id),stu_link_row(s,id+1),(count-id)*STU_LINK_BYTES);
        bytes_fill(stu_link_row(s,count),0,STU_LINK_BYTES);
    }
    let i=0;let out=0;
    while i<stu_nkeys(s){
        let key=stu_key(s,i);let owner=load64(key);
        if owner!=id{
            if owner>id{store64(key,owner-1);}
            if out!=i{bytes_copy(stu_key(s,out),key,STU_KEY_BYTES);}
            out=out+1;
        }i=i+1;
    }
    store64(stu_doc(s)+8,out);store64(stu_doc(s),count-1);
    store64(s+8,label_min(id,count-1));studio_seek(s,studio_time(s));
    stu_note(s,"Object removed");return 1;
}

// Undo stores only the live document bytes. One transaction can span a whole
// drag. A click or a rejected edit does not displace a redo branch.
fn stu_slot(s,i){return stu_doc(s)+STU_DOCUMENT+(i%STU_HISTORY)*STU_SLOT;}
fn stu_current(s){return stu_slot(s,load64(s+32));}
fn stu_modified(s){return load64(stu_current(s)+16)!=load64(s+72);}
fn stu_can_undo(s){return load64(s+32)>load64(s+40);}
fn stu_can_redo(s){return load64(s+32)<load64(s+48);}
fn stu_snapshot(s){
    let p=stu_current(s);store64(s+80,load64(s+80)+1);
    bytes_copy(p,s,16);store64(p+16,load64(s+80));store64(p+24,stu_doc_size(s));
    bytes_copy(p+32,stu_doc(s),stu_doc_size(s));return 1;
}
fn stu_clean(s){
    store64(s+72,load64(stu_current(s)+16));return 1;
}
fn stu_reset_history(s){
    bytes_fill(s+32,0,32);stu_snapshot(s);return stu_clean(s);
}
fn stu_restore(s){
    let p=stu_current(s);bytes_copy(s,p,16);store64(s+16,0);store64(s+56,0);
    bytes_copy(stu_doc(s),p+32,load64(p+24));return studio_seek(s,studio_time(s));
}
fn stu_begin(s){
    if load64(s+56){return 0;}
    store64(s+16,0);store64(s+56,1);bytes_copy(stu_current(s),s,16);return 1;
}
fn stu_commit(s){
    if !load64(s+56){return 0;}store64(s+56,0);
    let p=stu_current(s);let n=stu_doc_size(s);
    if n==load64(p+24) && bytes_common_prefix(stu_doc(s),p+32,n)==n{return 0;}
    let at=load64(s+32)+1;store64(s+32,at);store64(s+48,at);
    if at-load64(s+40)>=STU_HISTORY{store64(s+40,at-STU_HISTORY+1);}
    return stu_snapshot(s);
}
fn stu_cancel(s){if load64(s+56){stu_restore(s);stu_note(s,"Edit cancelled");}return 0;}
fn stu_undo(s){
    if !stu_can_undo(s){return stu_note(s,"No earlier edit");}
    store64(s+32,load64(s+32)-1);stu_restore(s);stu_note(s,"Undone");return 1;
}
fn stu_redo(s){
    if !stu_can_redo(s){return stu_note(s,"No later edit");}
    store64(s+32,load64(s+32)+1);stu_restore(s);stu_note(s,"Redone");return 1;
}
fn studio_new(){
    let s=alloc(stu_bytes());if s<=0{return 0;}
    store64(s+24,1);store64(stu_doc(s)+16,1);store64(stu_doc(s)+24,8000);
    stu_default_camera(stu_track(s,0),1);label_copy_text(stu_name(s,0),"Camera",32);
    studio_seek(s,0);stu_reset_history(s);stu_note(s,"New scene");return s;
}
fn studio_free(s){if s>0{syscall(11,s,stu_bytes(),0,0,0,0);}return 0;}
