// Project-relative mesh sources. The document stores no device handles or
// pointers. A static bind pose uses clip -1. Clip 0 addresses an Alembic
// sample stream or the first glTF animation. Clock values live on the link
// so duplicates may have different offsets, speeds and material assignments.
import "scene.flex";
import "../unicode/utf8.flex";

fn stu_safe_link(path) {
    if !path {return 0;}
    let n=0;while n<256 && load8(path+n) {n=n+1;}
    if !n || n>=256 {return 0;}
    let i=0;let start=0;
    while i<=n {
        let c=load8(path+i);
        if !c || c==47 {
            if start==i || (load8(path+start)==46 && (i-start==1 ||
                (i-start==2 && load8(path+start+1)==46))) {return 0;}
            start=i+1;i=i+1;
        }else {
            if c<32 || c==127 || c==58 || c==92 {return 0;}
            let ch=unicode_utf8_read(path,n,i);if ch<0 {return 0;}i=i+(ch&7);
        }
    }
    return n;
}
fn stu_enable_links(s) {
    if !STU_LINK_ENABLED || !s {return 0;}
    if stu_has_links(s) {return 1;}
    // Copy from the last record so upgrading a fully keyed document is
    // safe even though the old and new regions overlap.
    let i=stu_nkeys(s);
    while i {
        i=i-1;let p=stu_key(s,i);bytes_copy(p+STU_LINK_BANK,p,STU_KEY_BYTES);
    }
    bytes_fill(stu_link_row(s,1),0,STU_LINK_BANK);store64(stu_doc(s)+40,1);return 1;
}
fn studio_linked(s,id) {
    if !s || !stu_has_links(s) || id<1 || id>studio_count(s) {return 0;}
    let p=stu_link_row(s,id);if !load8(p) {return 0;}return p;
}
fn studio_link(s,id,path,clip) {
    let n=stu_safe_link(path);
    if !s || id<1 || id>studio_count(s) || load64(stu_track(s,id))!=4 ||
        !n || clip< -1 || clip>65535 || !STU_LINK_ENABLED {return 0;}
    let temp=s+6144;bytes_copy(temp,path,n);
    if !stu_enable_links(s) {return 0;}
    let p=stu_link_row(s,id);bytes_fill(p,0,STU_LINK_BYTES);bytes_copy(p,temp,n);
    store64(p+256,clip);store64(p+272,65536);
    let pose=stu_pose(s,id);
    store64(p+280,load64(pose+104)|(load64(pose+112)<<13)|(load64(pose+120)<<26));
    return p;
}
fn studio_unlink(s,id) {
    let p=studio_linked(s,id);if !p {return 0;}
    bytes_fill(p,0,STU_LINK_BYTES);return 1;
}
fn stu_clock_ok(offset,rate) {
    return offset>= -600000 && offset<=600000 && rate>= -4194304 && rate<=4194304;
}
fn studio_link_clock(s,id,offset,rate) {
    let p=studio_linked(s,id);
    if !p || !stu_clock_ok(offset,rate) {return 0;}
    store64(p+264,offset);store64(p+272,rate);return 1;
}
fn studio_link_time(s,id,us) {
    let p=studio_linked(s,id);if !p || load64(p+256)<0 {return 0;}
    us=label_clamp(us,0,stu_duration(s)*1000);
    return label_max(0,label_round(us*load64(p+272)+load64(p+264)*65536000,1000000));
}
fn stu_slot_ok(red,green,blue,metal,rough,emit,transmit,ior) {
    return red>=0 && red<=4096 && green>=0 && green<=4096 && blue>=0 && blue<=4096 &&
        metal>=0 && metal<=4096 && rough>=0 && rough<=4096 && emit>=0 && emit<=1048576 &&
        transmit>=0 && transmit<=4096 && ior>=4096 && ior<=16384;
}
// Supplying an override is optional. No override means keep every imported
// material value, texture and transform. An override preserves texture maps.
fn studio_link_material(s,id,slot,red,green,blue,metal,rough,emit,transmit,ior) {
    let row=studio_linked(s,id);
    if !row || slot<1 || slot>8 || !stu_slot_ok(red,green,blue,metal,rough,emit,transmit,ior) {return 0;}
    let p=row+288+(slot-1)*64;
    store64(p,red);store64(p+8,green);store64(p+16,blue);store64(p+24,metal);
    store64(p+32,rough);store64(p+40,emit);store64(p+48,transmit);store64(p+56,ior);
    if slot==1 && !stu_animated(s,id) {
        store64(row+280,metal|(rough<<13)|(emit<<26));
        bytes_copy(stu_pose(s,id)+104,p+24,24);stu_apply(s,id);
    }
    return 1;
}
fn stu_zero_words(p,n) {
    let j=0;while j<n {if load64(p+j) {return 0;}j=j+8;}return 1;
}
// An explicit environment replaces the two default studio lights. Type 1
// is uniform and type 2 uses the scene's gradient sky.
fn studio_environment(s,type,red,green,blue,glare) {
    if type<1 || type>2 || red<0 || red>65535 || green<0 || green>65535 ||
        blue<0 || blue>65535 || glare<0 || glare>4096 || !stu_enable_links(s) {return 0;}
    let d=stu_doc(s);store64(d+48,red|(green<<16)|(blue<<32));store64(d+56,type|(glare<<8));
    return 1;
}
fn stu_environment_valid(s) {
    let d=stu_doc(s);let color=load64(d+48);let mode=load64(d+56);
    if !mode {return !color;}
    return stu_has_links(s) && !(color>>48) && (mode&255)>=1 && (mode&255)<=2 &&
        mode>0 && (mode>>8)<=4096;
}
// Light records use the same undoable bank as meshes. Point-light radii
// are Q16 metres. For a sun, the XYZ channels indicate the direction to the
// source, and the radius is in Q16 radians.
fn stu_light_ok(type,size) {
    return (type==1 || type==2) && size>=0 && size<=67108864 && (type==1 || size<=65536);
}
fn studio_light(s,id,type,size) {
    if !s || id<1 || id>studio_count(s) || load64(stu_track(s,id))!=3 ||
        !stu_light_ok(type,size) || !stu_enable_links(s) {return 0;}
    let p=stu_link_row(s,id);store64(p+256,type);store64(p+264,size);return p;
}
fn studio_light_info(s,id) {
    if !s || !stu_has_links(s) || id<1 || id>studio_count(s) || load64(stu_track(s,id))!=3 {return 0;}
    let p=stu_link_row(s,id);if !load64(p+256) {return 0;}return p;
}
fn stu_photons_ok(x,y,z,range,radius,count,depth) {
    return x>= -65536000 && x<=65536000 && y>= -65536000 && y<=65536000 && z>= -65536000 &&
        z<=65536000 && range>=32 && range<=67108864 && radius>=16 && radius<=range &&
        count>=256 && count<=1048576 && depth>=1 && depth<=16;
}
fn studio_photons(s,id,x,y,z,range,radius,count,depth) {
    let p=studio_light_info(s,id);if !p {return 0;}
    if !count {bytes_fill(p+272,0,56);return 1;}
    if !stu_photons_ok(x,y,z,range,radius,count,depth) {return 0;}
    store64(p+272,x);store64(p+280,y);store64(p+288,z);store64(p+296,range);
    store64(p+304,radius);store64(p+312,count);store64(p+320,depth);return 1;
}
fn stu_link_valid(s,id) {
    let p=stu_link_row(s,id);
    if studio_light_info(s,id) {
        return stu_zero_words(p,256) && stu_light_ok(load64(p+256),load64(p+264)) &&
            (stu_zero_words(p+272,56) || stu_photons_ok(load64(p+272),load64(p+280),
            load64(p+288),load64(p+296),load64(p+304),load64(p+312),load64(p+320))) &&
            stu_zero_words(p+328,STU_LINK_BYTES-328);
    }
    if !load8(p) {return stu_zero_words(p,STU_LINK_BYTES);}
    if id>studio_count(s) || load64(stu_track(s,id))!=4 {return 0;}
    let n=stu_safe_link(p);
    let base=load64(p+280);
    if !n || load64(p+256)< -1 || load64(p+256)>65535 ||
        !stu_clock_ok(load64(p+264),load64(p+272)) || base<0 || (base&8191)>4096 ||
        ((base>>13)&8191)>4096 || (base>>26)>1048576 {return 0;}
    while n<256 {if load8(p+n) {return 0;}n=n+1;}
    let slot=p+288;
    while slot<p+STU_LINK_BYTES {
        if !stu_zero_words(slot,64) && !stu_slot_ok(load64(slot),load64(slot+8),load64(slot+16),load64(slot+24),
            load64(slot+32),load64(slot+40),load64(slot+48),load64(slot+56)) {return 0;}
        slot=slot+64;
    }
    return 1;
}

fn stu_link_ext(path,ext) {
    let n=label_len(path);let k=label_len(ext);if k>n {return 0;}
    let i=0;
    while i<k {
        let c=load8(path+n-k+i);if c>=65 && c<=90 {c=c+32;}
        if c!=load8(ext+i) {return 0;}i=i+1;
    }
    return 1;
}
// Insert a new mesh at native scale and its original world origin. Material
// color is a multiplier, so white introduces no change to imported textures.
fn studio_attach(s,path,clip) {
    if !s || !STU_MESH_ENABLED || !STU_LINK_ENABLED || !stu_safe_link(path) ||
        !((stu_link_ext(path,".abc") && clip<=0) || stu_link_ext(path,".gltf") ||
        stu_link_ext(path,".glb") || (stu_link_ext(path,".obj") && clip== -1)) ||
        clip< -1 || clip>65535 {return 0;}
    let id=stu_add(s,4);if !id {return 0;}
    let pose=stu_pose(s,id);bytes_fill(pose+8,0,24);stu_rgb(pose,0xffffff);stu_apply(s,id);
    let at=path;let i=0;
    while load8(path+i) {if load8(path+i)==47 {at=path+i+1;}i=i+1;}
    let name=stu_name(s,id);let label=s+6528;bytes_fill(label,0,32);
    i=0;let visible=0;
    while i<31 && load8(at+i) && load8(at+i)!=46 {
        let c=load8(at+i);if c>126 {c=95;}if c!=32 {visible=1;}
        store8(label+i,c);i=i+1;
    }
    if visible {bytes_copy(name,label,32);}
    if !studio_link(s,id,path,clip) {stu_remove(s);return 0;}
    return id;
}
