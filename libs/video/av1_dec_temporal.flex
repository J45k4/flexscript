// Motion field estimation, sections 7.9 and 7.10.2.5. Only the bottom
// right 4x4 of each 8x8 is consulted. A field entry holds the packed
// vector and its positive frame distance, or zero for no candidate.
// Project positions once, then scale only the requested reference.
fn av1d_field(d,slot) {
    if slot>9 {return av1d_model(d,slot)+AV1D_CDF_BYTES;}
    return load64(d+336)+slot*load64(d+344);
}
fn av1d_save_field(d,slot) {
    if av1d_intra(d) {return 1;}
    store8(av1d_saved_info(d,slot)+1,av1d_ref_hint(d,7));
    // At exactly half a hint cycle both signed differences are negative.
    // Such a forward reference replaces the previous list's candidate
    // (7.19), but has no positive offset for projection (7.9.2).
    let limit=vid_min(31,(1<<(load8(d+264)-1))-1);
    let out=av1d_field(d,slot);let y=4;
    while y<av1d_rows(d) {
        let x=4;let m=av1d_mi(d,x,y);
        while x<av1d_cols(d) {
            let ref=load8(m+4);let entry=0;let list=0;
            while list<2 && ref {
                let dist=av1d_dist(d,av1d_ref_hint(d,ref),load8(d+519));let mv=bytes_load32(m+12);
                if list {mv=bytes_load32(av1d_second_mv(d,m));}
                if dist<0 && av1d_abs(av1d_mvx(mv))<=4095 && av1d_abs(av1d_mvy(mv))<=4095 {
                    entry=0;if -dist<=limit {entry=((-dist)<<32)|mv;}
                }
                ref=av1d_second(m);list=list+1;
            }
            store64(out,entry);out=out+8;m=m+32;x=x+8;
        }
        y=y+8;
    }
    return 1;
}
fn av1d_project_mv(entry,num) {
    // Div_Mult[den] is exactly floor(16384 / den) for 1..31.
    let scale=num*(16384/(entry>>32));let mv=entry&4294967295;
    let x=av1d_clip(av1d_signed_round(av1d_mvx(mv)*scale,14),-16383,16383);
    let y=av1d_clip(av1d_signed_round(av1d_mvy(mv)*scale,14),-16383,16383);
    return av1d_mv(x,y);
}
fn av1d_project_from(d,ref,sign) {
    let slot=av1d_slot(d,ref);
    if !(load8(av1d_saved_info(d,slot))&1) {return 0;}
    let dist=sign*av1d_dist(d,av1d_ref_hint(d,ref),load8(d+519));
    if av1d_abs(dist)>31 {return 1;}
    let src=av1d_field(d,slot);let out=av1d_field(d,0);
    let width=av1d_cols(d)>>3;let height=av1d_rows(d)>>3;let y=0;
    while y<height {
        let x=0;
        while x<width {
            let entry=load64(src);src=src+8;
            if entry {
                let mv=av1d_project_mv(entry,dist);
                let px=x+sign*(av1d_mvx(mv)/64);let py=y+sign*(av1d_mvy(mv)/64);
                if px>=0 && px<width && py>=0 && py<height &&
                   px>=(x&(-8))-8 && px<(x&(-8))+16 && (py>>3)==(y>>3) {
                    store64(out+8*(py*width+px),entry);
                }
            }
            x=x+1;
        }
        y=y+1;
    }
    return 1;
}
fn av1d_project_field(d) {
    bytes_fill(av1d_field(d,0),0,load64(d+344));
    if load8(av1d_saved_info(d,av1d_slot(d,1))+1)!=av1d_ref_hint(d,4) {
        av1d_project_from(d,1,-1);
    }
    let stamp=1;let i=5;
    while i<=7 && stamp>=0 {
        if av1d_dist(d,av1d_ref_hint(d,i),load8(d+519))>0 {
            stamp=stamp-av1d_project_from(d,i,1);
        }
        i=i+1;
    }
    if stamp>=0 {av1d_project_from(d,2,-1);}
    return 1;
}
fn av1d_temporal_sample(d,s,ref,x,y,first) {
    if !av1d_inside(d,x|4,y|4) {return 0;}
    if first {store64(s+160,1);}
    let entry=load64(av1d_field(d,0)+(y>>3)*av1d_cols(d)+(x&(-8)));
    if !entry {return 0;}
    let delta=av1d_dist(d,load8(d+519),av1d_ref_hint(d,ref));
    let mv=av1d_project_mv(entry,av1d_clip(delta,-31,31));
    mv=av1d_lower_mv(d,av1d_mvx(mv),av1d_mvy(mv));
    let other=load64(s+168);
    if other {
        delta=av1d_dist(d,load8(d+519),av1d_ref_hint(d,other));
        let next=av1d_project_mv(entry,av1d_clip(delta,-31,31));
        mv=mv|(av1d_lower_mv(d,av1d_mvx(next),av1d_mvy(next))<<32);
    }else if first {
        let gm=av1d_global_mv(d,ref);
        store64(s+160,av1d_abs(av1d_mvx(mv)-av1d_mvx(gm))>=16 ||
                       av1d_abs(av1d_mvy(mv)-av1d_mvy(gm))>=16);
    }
    return av1d_add_mv(s,mv,2);
}
fn av1d_temporal_scan(d,s,ref,x,y,w,h) {
    let j=0;
    while j<vid_min(64,h) {
        let i=0;
        while i<vid_min(64,w) {
            av1d_temporal_sample(d,s,ref,x+i,y+j,!(i|j));i=i+(8<<(w>=64));
        }
        j=j+(8<<(h>=64));
    }
    if w>=8 && h>=8 && w<64 && h<64 {
        let bottom=(y&63)+h<64;let right=(x&63)+w<64;
        if bottom && (x&63)>=8 {av1d_temporal_sample(d,s,ref,x-8,y+h,0);}
        if bottom && right {av1d_temporal_sample(d,s,ref,x+w,y+h,0);}
        if right && (y&63)+h-8<64 {av1d_temporal_sample(d,s,ref,x+w,y+h-8,0);}
    }
    return 1;
}
