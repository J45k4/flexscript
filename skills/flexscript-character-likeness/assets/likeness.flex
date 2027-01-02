// Articulated reference surfaces for the retained Flexscript engine.
// The application owns the .fcast bytes until every skin has been freed.
import "engine";
import "human";

global LIKENESS_REFERENCE=0;
global LIKENESS_STUDIO=1;
global LIKENESS_CLAY=2;
global lk_part_bytes=160;

fn lk_u16(a) {return load8(a)+load8(a+1)*256;}
fn lk_u32(a) {return lk_u16(a)+lk_u16(a+2)*65536;}
fn lk_i16(a) {let x=lk_u16(a);if x>=32768 {return x-65536;}return x;}
fn lk_i32(a) {let x=lk_u32(a);if x>=2147483648 {return x-4294967296;}return x;}
fn lk_first(h) {return h+368+lk_u32(h+4)*lk_u32(h+8)*4;}
fn lk_next(g) {return g+24+24*lk_u32(g+12)+4*lk_u32(g+16);}

// Validate all variable-length records before the first engine allocation.
fn likeness_validate(data,bytes) {
    if !data || bytes<32 || bytes>1073741800 || load64(data)!=0x0000000148434c46 || lk_u32(data+8)!=bytes {return 0;}
    let count=lk_u32(data+12);let w=lk_u32(data+16);let h=lk_u32(data+20);
    if !count || count>12 || !w || !h || w>32768 || h>32768 ||
       lk_u32(data+24)<100 || lk_u32(data+24)>20000 || lk_u32(data+28)>0xffffff {return 0;}
    let a=data+32;let end=data+bytes;let i=0;
    while i<count {
        if a+112>end || lk_u32(a)<368 || a+lk_u32(a)>end || load8(a+111) {return 0;}
        let aw=lk_u32(a+4);let ah=lk_u32(a+8);let n=lk_u32(a+12);
        if !aw || !ah || aw>4096 || ah>4096 || !n || n>128 {return 0;}
        let k=0;
        while k<8 {
            let val=lk_u32(a+16+4*k);
            if val<human_min(k) || val>human_max(k) {return 0;}
            k=k+1;
        }
        if lk_u32(a+48)>w || lk_u32(a+52)>h || lk_u32(a+56)>w || lk_u32(a+60)>h ||
           lk_u32(a+64)>w || lk_u32(a+68)>h || !lk_u32(a+72) || lk_u32(a+72)>h ||
           lk_u16(a+76)>1000 || lk_u16(a+78)>1000 {return 0;}
        let g=lk_first(a);let j=0;
        while j<n {
            if g+24>a+lk_u32(a) {return 0;}
            let parent=lk_u32(g);let child=lk_u32(g+4);let nv=lk_u32(g+12);let nt=lk_u32(g+16);
            if parent>=HUMAN_JOINTS || (child && human_joint_parent(child)!=parent) ||
               lk_u32(g+8)>5 || nv<3 || nv>786432 || nt<3 || nt>786432 || nt%3 ||
               lk_u32(g+20) || lk_next(g)>a+lk_u32(a) {return 0;}
            let p=g+24+24*nv;let stop=p+nt*4;
            while p<stop {
                if lk_u32(p)>=nv {return 0;}
                p=p+4;
            }
            j=j+1;g=lk_next(g);
        }
        if g!=a+lk_u32(a) {return 0;}
        a=g;i=i+1;
    }
    if a!=end {return 0;}
    return count;
}

// Positions stay in micrometres through the inverse bind. Each normal is
// transformed by rotation only. Local frames have a uniform scale.
fn lk_inverse(frame,v) {
    let x=load64(v)-1000*load64(frame);let y=load64(v+8)-1000*load64(frame+8);
    let z=load64(v+16)-1000*load64(frame+16);let s=load64(frame+96);let b=frame+24;
    en_vec(v,en_dot(b,x,y,z)*1000/s,en_dot(b+24,x,y,z)*1000/s,en_dot(b+48,x,y,z)*1000/s);
    x=load64(v+24);y=load64(v+32);z=load64(v+40);
    en_vec(v+24,en_dot(b,x,y,z),en_dot(b+24,x,y,z),en_dot(b+48,x,y,z));
    return v;
}
fn lk_unbind(v,data,frames,parent) {
    en_vec(v,lk_i32(data),lk_i32(data+4),lk_i32(data+8));
    en_vec(v+24,lk_i16(data+12),lk_i16(data+14),lk_i16(data+16));
    let path=0;
    while parent>0 {path=path*32+parent;parent=human_joint_parent(parent);}
    while path {lk_inverse(frames+(path%32)*HUMAN_FRAME_BYTES,v);path=path/32;}
    return v;
}
fn lk_vertex(dst,v) {
    render_float(dst,load64(v),1000000);render_float(dst+4,load64(v+8),1000000);render_float(dst+8,load64(v+16),1000000);
    render_float(dst+12,load64(v+24),32767);render_float(dst+16,load64(v+32),32767);render_float(dst+20,load64(v+40),32767);
    return 1;
}
fn lk_expand(part,out) {
    let g=load64(part);let vertices=load64(part+24);let p=g+24+lk_u32(g+12)*24;
    let end=p+lk_u32(g+16)*4;
    while p<end {
        let v=vertices+lk_u32(p)*32;
        store64(out,load64(v));store64(out+8,load64(v+8));
        store64(out+16,load64(v+16));store64(out+24,load64(v+24));
        out=out+32;p=p+4;
    }
    return 1;
}
fn lk_surface(s,g,mode) {
    let e=load64(s);let role=lk_u32(g+8);let tex=load64(s+24);
    if mode==LIKENESS_CLAY {return engine_pbr(e,0xbfb5ac,0,780,0,0,0);}
    if mode==LIKENESS_REFERENCE {return engine_pbr(e,0xffffff,0,950,0,2250,tex);}
    if !load64(s+64) {
        let h=load64(s+16);
        store64(s+64,engine_texture(e,h+368,lk_u32(h+4),lk_u32(h+8)));
        if !load64(s+64) {return 0;}
    }
    tex=load64(s+64);
    let rough=835;let metal=0;let coat=0;
    if role==1 {rough=615;coat=25;}
    if role==2 {rough=560;}
    if role==3 {rough=590;coat=110;}
    if role==4 {rough=394;metal=610;}
    if role==5 {rough=720;}
    return engine_pbr(e,0xffffff,metal,rough,coat,0,tex);
}
fn lk_bind(s,part,g,frames) {
    let e=load64(s);let p=load64(s+8);let a=lk_u32(g);let b=lk_u32(g+4);
    let n=lk_u32(g+12);let count=lk_u32(g+16);
    store64(part,g);
    let verts=engine_buffer(n*32);store64(part+24,verts);if !verts {return 0;}
    let anchors=0;
    if b {
        anchors=engine_buffer(n*104);store64(part+32,anchors);if !anchors {return 0;}
        en_copy(part+48,frames+b*HUMAN_FRAME_BYTES,HUMAN_FRAME_BYTES);
    }
    let i=0;
    while i<n {
        let vertex=verts+i*32;let src=g+24+i*24;
        let v=lk_unbind(load64(s+40),src,frames,a);
        lk_vertex(vertex,v);render_float(vertex+24,lk_u16(src+18),65535);render_float(vertex+28,lk_u16(src+20),65535);
        if b {
            let pair=anchors+i*104;
            en_copy(pair,v,48);en_copy(pair+48,lk_inverse(part+48,v),48);
            store64(pair+96,lk_u16(src+22));
        }
        i=i+1;
    }
    let out=load64(s+40);lk_expand(part,out);
    let mesh=0;
    if b {mesh=engine_dynamic_mesh(e,out,count);}
    else {
        mesh=engine_mesh(e,out,count);
        engine_buffer_free(verts,n*32);store64(part+24,0);
    }
    let mat=lk_surface(s,g,LIKENESS_REFERENCE);
    if !mesh || !mat {return 0;}
    let node=engine_add(e,human_bone(p,a),mesh,mat);
    store64(part+8,node);store64(part+16,mesh);return node;
}
fn lk_move(part,frame,tmp) {
    let n=lk_u32(load64(part)+12);let i=0;
    let v=load64(part+24);let r=load64(part+32);let scale=load64(frame+96);
    while i<n {
        let w=load64(r+96);
        if w {
            let k=0;
            while k<24 {
                let b=frame+24+k;
                let x=load64(frame+k)*1000+en_axis(b,load64(r+48),load64(r+56),load64(r+64))*scale/1000;
                let nx=en_axis(b,load64(r+72),load64(r+80),load64(r+88));
                store64(tmp+k,load64(r+k)+(x-load64(r+k))*w/65535);
                store64(tmp+k+24,load64(r+k+24)+(nx-load64(r+k+24))*w/65535);
                k=k+8;
            }
            lk_vertex(v,tmp);
        }
        r=r+104;v=v+32;i=i+1;
    }
    return 1;
}
fn likeness_sync(s) {
    if !s || !human_sync(load64(s+8)) {return 0;}
    let i=0;let tmp=load64(s+40);
    while i<load64(s+32) {
        let part=s+72+i*lk_part_bytes;
        if load64(part+32) {
            let g=load64(part);
            if !human_joint_local(load64(s+8),lk_u32(g+4),tmp) {return 0;}
            if !en_equal(part+48,tmp,HUMAN_FRAME_BYTES) {
                lk_move(part,tmp,tmp+HUMAN_FRAME_BYTES);
                lk_expand(part,tmp+HUMAN_FRAME_BYTES);
                if !engine_update_mesh(load64(s),load64(part+16),tmp+HUMAN_FRAME_BYTES,lk_u32(g+16)) {return 0;}
                en_copy(part+48,tmp,HUMAN_FRAME_BYTES);
            }
        }
        i=i+1;
    }
    return 1;
}
fn likeness_person(s) {if !s {return 0;}return load64(s+8);}
fn likeness_step(s,dt) {return s && human_step(likeness_person(s),dt) && likeness_sync(s);}
fn likeness_mode(s,mode) {
    if !s || mode<0 || mode>LIKENESS_CLAY {return 0;}
    if load64(s+56)==mode {return 1;}
    let i=0;
    while i<load64(s+32) {
        let part=s+72+i*lk_part_bytes;
        let mat=lk_surface(s,load64(part),mode);
        if !mat || !engine_set_material(load64(s),load64(part+8),mat) {return 0;}
        i=i+1;
    }
    store64(s+56,mode);return 1;
}
fn likeness_free(s) {
    if !s {return 0;}
    human_free(load64(s+8));
    let i=0;
    while i<load64(s+32) {
        let part=s+72+i*lk_part_bytes;
        if load64(part+24) {engine_buffer_free(load64(part+24),32*lk_u32(load64(part)+12));}
        if load64(part+32) {engine_buffer_free(load64(part+32),104*lk_u32(load64(part)+12));}
        i=i+1;
    }
    if load64(s+40) {engine_buffer_free(load64(s+40),load64(s+48));}
    return engine_buffer_free(s,72+load64(s+32)*lk_part_bytes);
}
// Only the registered, unlit view uses the inverse film response.
fn lk_reference(e,h) {
    let count=lk_u32(h+4)*lk_u32(h+8)*4;
    let buf=engine_buffer(count);if !buf {return 0;}
    let lut=h+112;let src=h+368;let i=0;
    while i<count {
        store8(buf+i,load8(lut+load8(src+i)));
        store8(buf+i+1,load8(lut+load8(src+i+1)));
        store8(buf+i+2,load8(lut+load8(src+i+2)));
        store8(buf+i+3,255);i=i+4;
    }
    let tex=engine_texture(e,buf,lk_u32(h+4),lk_u32(h+8));
    engine_buffer_free(buf,count);return tex;
}
// Attach a validated actor record to a fresh or cloned profile.
fn lk_attach(e,h,design) {
    let n=lk_u32(h+12);let s=engine_buffer(72+n*lk_part_bytes);if !s {return 0;}
    render__view_zero(s,72+n*lk_part_bytes);
    store64(s,e);store64(s+16,h);store64(s+32,n);
    let p=0;if design {p=human_clone(design);}else {p=human_create();}
    store64(s+8,p);if !p {return likeness_free(s);}
    let i=0;
    while i<8 {
        if !human_set(p,i,lk_u32(h+16+i*4)) {return likeness_free(s);}
        i=i+1;
    }
    if !human_arm_swing(p,1000-lk_u16(h+76),1000-lk_u16(h+78)) ||
       !human_place(p,0,0,0,180000) || !human_attach_rig(p,e) {return likeness_free(s);}
    let tex=lk_reference(e,h);if !tex {return likeness_free(s);}
    store64(s+24,tex);
    let g=lk_first(h);let cap=0;i=0;
    while i<n {cap=en_max(cap,lk_u32(g+16)*32);i=i+1;g=lk_next(g);}
    cap=cap+HUMAN_FRAME_BYTES;
    let tmp=engine_buffer(cap);if !tmp {return likeness_free(s);}
    store64(s+40,tmp);store64(s+48,cap);
    let frames=engine_buffer(HUMAN_FRAME_BYTES*HUMAN_JOINTS);
    if !frames {return likeness_free(s);}
    i=0;let ok=1;
    while i<HUMAN_JOINTS && ok {ok=human_joint_local(p,i,frames+i*HUMAN_FRAME_BYTES);i=i+1;}
    g=lk_first(h);i=0;
    while i<n && ok {
        ok=lk_bind(s,s+72+i*lk_part_bytes,g,frames);
        g=lk_next(g);i=i+1;
    }
    engine_buffer_free(frames,HUMAN_FRAME_BYTES*HUMAN_JOINTS);
    if !ok {return likeness_free(s);}
    return s;
}
fn likeness_attach(e,data,bytes,index) {
    if index<0 || index>=likeness_validate(data,bytes) {return 0;}
    let h=data+32;let i=0;
    while i<index {h=h+lk_u32(h);i=i+1;}
    return lk_attach(e,h,0);
}
