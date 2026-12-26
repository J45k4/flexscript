// Merge unchanged regions into skipped square partitions up to a whole
// superblock. The active reconstruction buffer still contains the prior
// uncompressed source wherever the current traversal has not visited.
// Test all three planes before writing any samples in that region.
import "av1_enc_blocks.flex";

fn av1e_match(e,x,y,n,dx,dy) {
    let plane=0;
    while plane<3 {
        let sub=plane!=0;let stride=load64(e+24)>>sub;let width=n>>sub;
        let pos=av1e_offset(e,plane,x>>sub,y>>sub);
        let a=load64(e+128)+pos;let b=load64(e+136)+pos+(dy>>sub)*stride+(dx>>sub);
        let i=0;
        while i<width {
            if bytes_common_prefix(a,b,width)!=width {return 0;}
            a=a+stride;b=b+stride;i=i+1;
        }
        plane=plane+1;
    }
    return 1;
}
// Signal LAST translation only when a majority of whole 8x8 cells
// match, including chroma. Even displacements copy all planes without
// interpolation. Precompute matches before the old source is overwritten.
// Each unvisited cell can borrow its own entry in the motion map.
fn av1e_global(e) {
    let mv=load64(e+248);
    if !mv || (mv&65537) || load64(e+80)!=load64(e+992) {return 0;}
    let dx=av1e_dx(mv);let dy=av1e_dy(mv);
    let w=load64(e+24);let h=load64(e+32);let p=load64(e+224);
    let count=0;let y=0;
    while y<h {
        let x=0;
        while x<w {
            let ok=x+dx>=0 && y+dy>=0 && x+dx+8<=w && y+dy+8<=h &&
                   av1e_match(e,x,y,8,dx,dy);
            store8(p,ok);count=count+ok;
            p=p+4;x=x+8;
        }
        y=y+8;
    }
    if 128*count>w*h {return mv;}
    return 0;
}
fn av1e_unchanged(e,x,y,n) {
    if load64(e+64) || load64(e+80)!=load64(e+992) {return 0;}
    if !load64(e+984) {return av1e_match(e,x,y,n,0,0);}
    let stride=load64(e+24)>>3;
    let p=load64(e+224)+4*((y>>3)*stride+(x>>3));let i=0;
    while i<n {
        let j=0;
        while j<n {
            if !load8(p+(j>>1)) {return 0;}
            j=j+8;
        }
        p=p+4*stride;i=i+8;
    }
    return 1;
}
// For GLOBALMV, only the matching-reference and NEWMV flags affect the
// context. Visit the same block origins as the AV1 row and column scans.
fn av1e_scan_flags(p,step,n) {
    let i=0;let flags=0;let minsize=8;if n>=64 {minsize=16;}
    while i<n {
        let v=load8(p+(i>>3)*step);flags=flags|v;
        let size=v&248;if size<minsize {size=minsize;}
        i=i+size;
    }
    return flags;
}
fn av1e_skip_context(e,x,y,n) {
    let dx=x-load64(e+192);let dy=y-load64(e+200);let st=load64(e+24)>>3;
    let p=load64(e+152)+(y>>3)*st+(x>>3);
    let above=0;let left=0;
    if dy {
        above=av1e_scan_flags(p-st,1,n);
        if x+n<load64(e+208) {above=above|load8(p-st+(n>>3));}
    }
    if dx {left=av1e_scan_flags(p-1,st,n);}
    let close=((above&2)!=0)+((left&2)!=0);
    if close {return 2*close+1-(((above|left)&4)!=0);}
    if dx && dy && (load8(p-st-1)&2) {return 1;}
    if dy>=16 && (av1e_scan_flags(p-2*st,1,n)&2) {return 1;}
    if dx>=16 && (av1e_scan_flags(p-2,st,n)&2) {return 1;}
    if dy>=24 && (av1e_scan_flags(p-3*st,1,n)&2) {return 1;}
    if dx>=24 && (av1e_scan_flags(p-3,st,n)&2) {return 1;}
    return 0;
}
fn av1e_static_block(e,x,y,n) {
    let mv=load64(e+984);
    store64(e+520,av1e_skip_context(e,x,y,n));store64(e+552,mv);
    av1e_mode(e,x,y,1,1);
    let st=load64(e+24)>>3;let idx=(y>>3)*st+(x>>3);let i=0;
    while i<n {
        bytes_fill(load64(e+152)+idx,n|3,n>>3);
        let p=load64(e+224)+4*idx;
        if mv {
            let j=0;
            while j<n {bytes_store32(p+(j>>1),mv);j=j+8;}
        }else {bytes_fill(p,0,n>>1);}
        i=i+8;idx=idx+st;
    }
    let plane=0;
    while plane<3 {
        let sub=plane!=0;let stride=load64(e+24)>>sub;let width=n>>sub;
        let pos=av1e_offset(e,plane,x>>sub,y>>sub);
        av1e_predict(e,plane,load64(e+136)+pos,pos,stride,width);
        plane=plane+1;
    }
    return !load64(e+496);
}
