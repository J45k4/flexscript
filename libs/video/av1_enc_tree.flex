import "av1_enc_skip.flex";

// At a one-sided frame edge the ten-way partition CDF collapses to a
// transient binary choice. Sum the masses assigned to SPLIT in 8.3.2.
// The transient CDF does not adapt the ten-way model.
fn av1e_edge_mass(p,has_cols) {
    if has_cols {
        return load64(p+32)-load64(p+8)+load64(p+56)-load64(p+40)+load64(p+72)-load64(p+64);
    }
    return load64(p+8)-load64(p)+load64(p+48)-load64(p+16)+load64(p+64)-load64(p+56);
}
fn av1e_tree(e,x,y,n) {
    if x>=load64(e+208) || y>=load64(e+216) {return 1;}
    let c=e+448;let d=e+AV1E_CDF;
    let same=x+n<=load64(e+208) && y+n<=load64(e+216) && av1e_unchanged(e,x,y,n);
    if n==8 {
        av1e_symbol(c,d+AV1T_PARTITION_W8,4,0);
        if same {return av1e_static_block(e,x,y,n);}
        return av1e_block(e,x,y);
    }
    let half=n>>1;
    let cols=x+half<load64(e+208);let rows=y+half<load64(e+216);
    if cols || rows {
        let st=load64(e+24)>>3;let at=load64(e+152)+(y>>3)*st+(x>>3);
        let ctx=0;
        if x>load64(e+192) && (load8(at-1)&248)<n {ctx=2;}
        if y>load64(e+200) && (load8(at-st)&248)<n {ctx=ctx+1;}
        let p=d+AV1T_PARTITION_W16;
        if n==32 {p=d+AV1T_PARTITION_W32;}
        if n==64 {p=d+AV1T_PARTITION_W64;}
        p=p+88*ctx;
        if same {av1e_symbol(c,p,10,0);return av1e_static_block(e,x,y,n);}
        if cols && rows {av1e_symbol(c,p,10,3);}
        else {av1e_binary(c,av1e_edge_mass(p,cols),1);}
    }
    return av1e_tree(e,x,y,half) && av1e_tree(e,x+half,y,half) &&
           av1e_tree(e,x,y+half,half) && av1e_tree(e,x+half,y+half,half);
}
fn av1e_tile(e,p,x0,y0,x1,y1) {
    store64(e+192,x0);store64(e+200,y0);store64(e+208,x1);store64(e+216,y1);
    bytes_copy(e+AV1E_CDF,e+AV1E_DEFAULTS,AV1T_CDF_BYTES);
    av1e_start(e+448,p,load64(e+168));
    let y=y0;
    while y<y1 {
        let x=x0;
        while x<x1 {
            if !av1e_tree(e,x,y,64) {return 0;}
            x=x+64;
        }
        y=y+64;
    }
    return av1e_finish(e+448);
}
fn av1e_group(e,p) {
    let w=load64(e+24);let h=load64(e+32);let y=0;
    bytes_fill(load64(e+152),0,7*((w*h)>>6));
    while y<h {
        let yn=vid_min(h,y+load64(e+184));let x=0;
        while x<w {
            let xn=vid_min(w,x+load64(e+176));
            let more=xn<w || yn<h;
            if more {p=p+4;}
            if p>=load64(e+168) {return 0;}
            let n=av1e_tile(e,p,x,y,xn,yn);if !n {return 0;}
            if more {bytes_store32(p-4,n-1);}
            p=p+n;x=xn;
        }
        y=yn;
    }
    return p;
}
