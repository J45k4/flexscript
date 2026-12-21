// Adapt the portable game_scene triangle stream and perspective game_view
// to the same RDNA world used for film. No OpenGL device or shader sources.
import "../game.flex";
// The portable view hooks only write matrix bytes and return error flags.
import "web.flex";
import "../render/rdna.flex";

fn game_rdna_mm(x) {return ax_round(x*65536,1000);}
fn game_rdna_i16(p) {return ((load8(p)|(load8(p+1)<<8))^32768)-32768;}
fn game_rdna_point(dst,v) {
    let k=0;
    while k<6 {
        store64(dst+k*4,game_rdna_mm(game_rdna_i16(v+k)));k=k+2;
    }
    store64(dst+24,0);store64(dst+32,0);
    return sc_unit(dst+40,game_rdna_i16(v+6),game_rdna_i16(v+8),game_rdna_i16(v+10));
}
// first and count are in vertices, matching game_scene_mark/game_count.
// The default game material is opaque. Pass alpha=1 for authored ARGB
// coverage. Split a marked static prefix and a moving suffix if needed.
fn game_rdna_asset(s,first,count,metal,rough,alpha) {
    if !s || !game_scene_ok(s) || first<0 || first%3 || count<3 || count%3 ||
       first>game_count(s) || count>game_count(s)-first || metal<0 || metal>4096 ||
       rough<0 || rough>4096 || (alpha!=0 && alpha!=1) {return 0;}
    let n=count/3;let vertices=game_vertices(s)+first*16;
    let mark=h_mark();let cap=2;while cap<n*2 && cap<131072 {cap=cap*2;}
    let table=h_zero(h_take(cap*16),cap*16);let ids=h_take(n*8);
    let used=0;let i=0;
    while i<n {
        let v=vertices+48*i;
        let key=bytes_load32(v+12);
        // A game_triangle has a single paint. Do not silently drop hand-
        // authored vertex gradients when importing other packed streams.
        if key!=bytes_load32(v+28) || key!=bytes_load32(v+44) {h_reset(mark);return 0;}
        if !alpha {key=key|0xff000000;}
        let j=((key^(key>>16))*2654435761)&(cap-1);let slot=table+j*16;
        while load64(slot+8) && load64(slot)!=key {j=(j+1)&(cap-1);slot=table+j*16;}
        if !load64(slot+8) {
            if used==65535 {h_reset(mark);return 0;}
            used=used+1;store64(slot,key);store64(slot+8,used);
        }
        store64(ids+8*i,load64(slot+8));i=i+1;
    }
    let a=asset_create(n,used);if !a {h_reset(mark);return 0;}
    i=0;
    while i<cap {
        let slot=table+16*i;
        if load64(slot+8) {
            let rgba=load64(slot);let m=asset_material(a,load64(slot+8));
            sc_v(m,comp_srgb8_linear(rgba&255),comp_srgb8_linear((rgba>>8)&255),comp_srgb8_linear((rgba>>16)&255));
            store64(m+24,metal);store64(m+32,rough);
            if alpha && (rgba>>24)<255 {
                store64(m+48,((rgba>>24)*4096+127)/255);store64(m+80,2);
            }
        }
        i=i+1;
    }
    let corners=h_take(192);i=0;
    while i<n {
        let j=0;let ok=1;
        while j<3 {
            if !game_rdna_point(corners+64*j,vertices+48*i+16*j) {ok=0;}
            j=j+1;
        }
        if !asset_append(a,corners,load64(ids+8*i),ok*2) {h_reset(mark);return asset_free(a);}
        i=i+1;
    }
    h_reset(mark);return a;
}
fn game_rdna_upload(s,first,count,metal,rough,alpha) {
    let asset=game_rdna_asset(s,first,count,metal,rough,alpha);
    if !asset {return 0;}
    let device=path_asset(asset);asset_free(asset);return device;
}
// Match the perspective adapter's optical centre and millimetre/nanometre
// pan. An existing camera becomes the previous sample for motion vectors.
// Near and far clipping belong to the renderer. Orthographic views fail.
fn game_rdna_camera(w,view) {
    if !w || !view || render_view_proj(view)!=RENDER_PROJ_PERSPECTIVE ||
       render_view_height(view)<=0 || render_view_width(view)<=0 {return 0;}
    let f=render_view_focal(view);
    if f<1000 || f>256000000 {return 0;}
    let pos=render_view_eye(view);let pan=render_view_pan(view);
    let k=0;
    while k<24 {
        if sc_abs(load64(pos+k))>1000000000 || sc_abs(load64(pan+k))>1000000000000000 {return 0;}
        k=k+8;
    }
    if load64(w+96)>0 {sc_words(w+128,w,120);}
    k=0;while k<24 {
        let mm=load64(pos+k);let nm=load64(pan+k);
        store64(w+k,game_rdna_mm(mm+nm/1000000)+ax_round((nm%1000000)*65536,1000000000));k=k+8;
    }
    k=0;while k<72 {
        store64(w+24+k,ax_round(load64(render_view_basis(view)+k)*65536,1000000));k=k+8;
    }
    sc_v(w+96,ax_round(f*65536,2000000),game_rdna_mm(render_view_distance(view)),0);return 1;
}
