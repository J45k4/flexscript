// Optional editor rendering callbacks. The command-line player needs only the document reader.
import "project.flex";

fn orb_still_save(c,state,rgba,width,height) {
    let stem=h_cat3(load64(c+240),"-",h_int(studio_time(state)));
    let ok=rdna_exr(load64(c+8),h_cat(stem,".exr"),COMP_REC709,COMP_EXR_RLE) &&
           path_png(h_cat(stem,".png"),rgba,width,height);
    if ok {
        h_print(2,h_cat3("Wrote ",stem,".png and .exr\n"));
        stu_note(state,"Saved PNG and EXR");store64(state+184,1);
    }else {stu_note(state,"Cannot save render");store64(state+184,-1);}
    store64(state+120,0);store64(state+192,1);orb_still_free(c);return 1;
}
// Only downsample the interactive display. File output uses every pixel
// with no tools, selection outlines or light markers. Map picks back to the
// editor's 1-based track IDs, excluding the procedural background.
fn orb_still_preview(src,picks,rgba,ids,w,h,scale) {
    let y=0;
    while y<h {
        let x=0;let i=((y*scale+scale/2)*w*scale)+scale/2;
        while x<w {
            let id=load64(picks+i*8)-1048576;
            if id<=0 || id>STU_OBJECTS {id=0;}
            bytes_store32(rgba,bytes_load32(src+i*4));store64(ids,id);
            rgba=rgba+4;ids=ids+8;i=i+scale;x=x+1;
        }
        y=y+1;
    }
    return 1;
}
fn orb_view_step(c,state,rgba,ids,w,h) {
    let d=load64(c+8);let t=studio_time(state)*1000;let world=load64(c);
    let key=stu_checksum(stu_pose(state,0),(studio_count(state)+1)*128);
    if stu_has_links(state) {
        key=key^stu_checksum(stu_link_row(state,1),studio_count(state)*STU_LINK_BYTES)^stu_checksum(stu_doc(state)+40,24);
    }
    let stamp=t+studio_showcase(state);let size=w*65536+h;
    let changed=load64(c+208)!=key || load64(c+216)!=stamp || load64(c+224)!=size || load64(c+232)!=rgba;
    let still=load64(state+120);
    if still==2 && (changed || load64(state+112)) {
        still=0;store64(state+120,0);stu_note(state,"Render cancelled");
    }
    let mode=RDNA_PREVIEW;
    if still || (load64(state+88) && !load64(state+112)) {mode=RDNA_FILM;}
    let scale=1;
    if still {scale=load64(c+248);}
    let width=w*scale;let height=h*scale;let n=width*height;
    // The preview and a clean still use different object IDs. Invalidate
    // even at equal resolution when entering or leaving a still exposure.
    if changed || mode!=rdna_mode(d) || still==1 || (!still && load64(c+2192)) {
        rdna_cancel(d);orb_still_free(c);store64(state+104,0);
        if !rdna_select(d,mode) {return 0;}
        if still {
            let buffer=alloc(n*12);if buffer<=0 {return 0;}
            store64(c+2176,buffer);store64(c+2184,n*12);store64(state+120,2);
        }
        store64(c+2192,still!=0);
        sc_v(c+208,key,stamp,size);store64(c+232,rgba);
    }else {
        if mode==RDNA_PREVIEW || load64(state+104)>=load64(state+96) {return 1;}
    }
    let j=load64(state+104);let shutter=0;
    if still {shutter=cine_shutter_us(24,1,studio_shutter(state));}
    if !j || shutter {
        let us=cine_sample_us(t,shutter,j,load64(state+96));
        orb_motion_asset(c,us);
        let old=us;if still {old=us-cine_frame_us(1,24,1);}
        if !orb_document(c,state,us,old,!still) {return 0;}
        if still {studio_seek(state,t/1000);}
        if load64(c+160) {path_hdr_bind(world,load64(c+160));}
    }else {world=0;}
    if mode==RDNA_PREVIEW {return rdna_draw(d,world,w,h,rgba,ids);}
    let image=rgba;let picks=ids;
    if still {image=load64(c+2176);picks=image+n*4;}
    let count=0;
    if !j {count=rdna_refine(d,world,width,height,image,picks);}
    else {count=rdna_refine_next(d,world,width,height,image,picks);}
    if !count {return 0;}
    store64(state+104,count);
    if still {
        orb_still_preview(image,picks,rgba,ids,w,h,scale);
        if count==load64(state+96) {return orb_still_save(c,state,image,width,height);}
    }
    return 1;
}
fn orbit_preview(context,state,rgba,ids,w,h) {
    let mark=h_mark();let ok=orb_view_step(context,state,rgba,ids,w,h);h_reset(mark);
    if !ok {
        rdna_cancel(load64(context+8));orb_still_free(context);store64(context+232,0);
        if load64(state+120) {store64(state+120,0);store64(state+184,-1);}
    }
    return ok;
}
