// Normal FDM supports. Rasterize the placed mesh once, from below, at one
// extrusion width per sample. Keep vertical intervals, not a 3D voxel grid.
// Z is in nm until we select whole layers. X/Y paths are in micrometres.

// Intersect an XY scan row with a triangle edge. Visit shared edges in the
// same direction. Half-open intervals assign samples on a seam exactly once.
fn sl_support_edge(a,b,y,out) {
    if load64(a+8)>load64(b+8) {let tmp=a;a=b;b=tmp;}
    if y<load64(a+8) || y>=load64(b+8) {return 0;}
    let t=y-load64(a+8);let dy=load64(b+8)-load64(a+8);
    store64(out,load64(a)+(load64(b)-load64(a))*t/dy);
    store64(out+8,load64(a+16)+(load64(b+16)-load64(a+16))*t/dy);
    return 16;
}

// A padded grid simplifies neighbourhood checks. Store signed crossings
// sorted by height. The low bits mean entering material and needing support.
fn sl_support_rays(job,grid,nx,ny,pitch,x0,y0) {
    let v=load64(job+24);let src=load64(job+32);let pts=m_take(48);
    let i=0;let hits=0;let work=0;
    while i<load64(src+24) {
        let t=load64(src+16)+i*32;
        let a=v+load64(t);let b=v+load64(t+8);let c=v+load64(t+16);
        let nz=(load64(b)-load64(a))*(load64(c+8)-load64(a+8))-(load64(b+8)-load64(a+8))*(load64(c)-load64(a));
        if nz {
            // Only downward crossings can start material, even if a
            // sub-micron sliver changed orientation in the rounded overlay.
            let code=nz<0;if code && load64(load64(job+96)+i*16) {code=3;}
            let ymin=sl_min(load64(a+8),sl_min(load64(b+8),load64(c+8)));
            let ymax=sl_max(load64(a+8),sl_max(load64(b+8),load64(c+8)));
            let row=(ymin-y0+pitch-1)/pitch;
            while row<ny && y0+row*pitch<ymax {
                let y=y0+row*pitch;
                let n=sl_support_edge(a,b,y,pts);
                n=n+sl_support_edge(b,c,y,pts+n);
                n=n+sl_support_edge(c,a,y,pts+n);
                if n!=32 {return cg_fail("Cannot intersect support scan row");}
                let l=pts;let r=pts+16;if load64(l)>load64(r) {l=pts+16;r=pts;}
                let col=(load64(l)-x0+pitch-1)/pitch;
                while col<nx && x0+col*pitch<load64(r) {
                    let x=x0+col*pitch;
                    let z=load64(l+8)+(load64(r+8)-load64(l+8))*(x-load64(l))/(load64(r)-load64(l));
                    let slot=grid+((row+1)*(nx+2)+col+1)*8;
                    while load64(slot) && load64(load64(slot))/4<z {
                        slot=load64(slot)+8;work=work+1;
                    }
                    hits=hits+1;
                    if hits>2400000 || work>12000000 {return cg_fail("Support mesh too complex. Select a smaller part");}
                    let hit=m_take(24);store64(hit,z*4+code);store64(hit+8,load64(slot));store64(slot,hit);
                    col=col+1;
                }
                row=row+1;work=work+1;
            }
        }
        i=i+1;
    }
    return 1;
}

// Convert crossings to the union of solid intervals before finding air.
// Adjacent parts in contact must not sprout supports at a shared face.
// Reuse each entering node as (bottom and flags, next, top).
fn sl_support_solids(slot) {
    let hit=load64(slot);let tail=slot;let depth=0;let start=0;
    while hit {
        let z=load64(hit)/4;let old=depth;let face=hit;let risk=0;
        while hit && load64(hit)/4==z {
            let code=load64(hit)&3;
            if code&1 {depth=depth+1;if code&2 {risk=1;}}
            else {depth=depth-1;}
            hit=load64(hit+8);
        }
        if !old && depth>0 {
            start=face;store64(start,z*4+1+risk*2);
        }else if old>0 && !depth {
            store64(start+16,z);store64(tail,start);tail=start+8;
        }
        if depth<0 {return cg_fail("Inconsistent solid winding in support preview");}
    }
    if depth {return cg_fail("Open surface in support preview");}
    store64(tail,0);return 1;
}

// Leave a whole empty layer against the part. Neighbouring columns act as
// lateral clearance. Allow a shallow slope to shorten the support slightly,
// but never cross an unrelated wall or start a tower in midair.
fn sl_support_span(grid,slot,stride,base,roof,step,pitch) {
    let first=1;if base {first=(base+step-1)/step+2;}
    let last=roof/step-1;
    let dy=-1;
    while dy<=1 && first<=last {
        let dx=-1;
        while dx<=1 && first<=last {
            let body=load64(grid+slot+dy*stride+dx*8);
            while body && load64(body)/4<last*step {
                let low=load64(body)/4;let high=load64(body+16);
                if high>(first-1)*step {
                    if low>=roof-pitch {last=sl_min(last,low/step);}
                    else if base && high<=base+pitch {first=sl_max(first,(high+step-1)/step+1);}
                    else {return 0;}
                }
                body=load64(body+8);
            }
            dx=dx+1;
        }
        dy=dy+1;
    }
    if first>last {return 0;}
    return cg_v(first,last,0);
}

fn sl_support_cells(job,plan,nx,ny,pitch,x0,y0) {
    let bytes=(nx+2)*(ny+2)*8;
    let grid=cad_clear_bytes(m_take(bytes),bytes);
    if !sl_support_rays(job,grid,nx,ny,pitch,x0,y0) {return 0;}
    let slot=0;
    while slot<bytes {
        if load64(grid+slot) && !sl_support_solids(grid+slot) {return 0;}
        slot=slot+8;
    }
    let settings=load64(job+40);let step=j_integer(settings,"layer")*1000;
    let bed=j_integer(settings,"bedOnly");
    let cells=cad_clear_bytes(m_take(bytes),bytes);slot=0;
    while slot<bytes {
        let solid=load64(grid+slot);let base=0;
        while solid {
            if load64(solid)&2 {
                let span=sl_support_span(grid,slot,(nx+2)*8,base,load64(solid)/4,step,pitch);
                if span {
                    if bed && base {store64(plan+40,load64(plan+40)+1);}
                    else {
                        store64(span+16,load64(cells+slot));store64(cells+slot,span);
                        if !load64(plan+16) || load64(span)<load64(plan+16) {store64(plan+16,load64(span));}
                        store64(plan+24,sl_max(load64(plan+24),load64(span+8)));
                        if !load64(plan+64) || load64(span+8)<load64(plan+64) {store64(plan+64,load64(span+8));}
                        if base {store64(plan+32,load64(plan+32)+1);}
                        else {store64(plan+56,load64(plan+56)+1);}
                    }
                }
            }
            base=load64(solid+16);solid=load64(solid+8);
        }
        slot=slot+8;
    }
    return cells;
}

fn sl_support_neighbor(slot,layer) {
    let s=load64(slot);
    while s {
        if load64(s)<=layer && layer<=load64(s+8) {return 1;}
        s=load64(s+16);
    }
    return 0;
}

// Compact each scan direction into runs with a common height range.
// A run stores start/end centre, row ordinate, first/last layer, rib, next.
// Sparse ribs at 5 line widths are supplemented along exposed boundaries
// so a narrow support cannot disappear between two grid lines.
fn sl_support_runs(plan,head,cells,rows,cols,stride,advance,across,along,w) {
    // Multiple shelves can share the same XY column. Keep one open run
    // per starting layer so alternating shelves still form long strokes.
    let bytes=(load64(plan+24)+1)*8;
    let open=cad_clear_bytes(m_take(bytes),bytes);
    let tail=head;let row=0;
    while row<rows {
        let ordinate=across+row*w;let col=0;
        while col<cols {
            let slot=cells+row*stride+col*advance;
            let span=load64(slot);
            while span {
                let lo=load64(span);let hi=load64(span+8);let mid=(lo+hi)/2;
                let rib=row%5==2 || !sl_support_neighbor(slot-stride,mid) || !sl_support_neighbor(slot+stride,mid);
                let last=load64(open+lo*8);let x=along+col*w;
                if last && load64(last+8)+w==x && load64(last+16)==ordinate && load64(last+32)==hi && load64(last+40)==rib {
                    store64(last+8,x);
                }else {
                    if load64(plan+48)>=65536 {return cg_fail("Too many support runs. Select a smaller part");}
                    last=m_take(56);store64(last,x);store64(last+8,x);store64(last+16,ordinate);
                    store64(open+lo*8,last);
                    store64(last+24,lo);store64(last+32,hi);store64(last+40,rib);store64(last+48,0);
                    store64(tail,last);tail=last+48;store64(plan+48,load64(plan+48)+1);
                }
                span=load64(span+16);
            }
            col=col+1;
        }
        row=row+1;
    }
    return 1;
}

// Plan: X runs, Y runs, first and last layer, on-part and excluded cells,
// total run count, bed cells and first roof. Retain only the runs for random access
// during playback. The temporary raster is released before drawing.
fn sl_support_plan(job) {
    let settings=load64(job+40);
    if !j_integer(settings,"supports") || sl_blocked(job) {return 1;}
    let plan=cad_clear_bytes(m_take(72),72);store64(job+112,plan);
    if !load64(job+72) {return 1;}
    let w=j_integer(settings,"width");let pitch=w*1000;
    let nx=load64(job)/pitch;let ny=load64(job+8)/pitch;
    if !nx || !ny {return 1;}
    let x0=(load64(job)-(nx-1)*pitch)/2;let y0=(load64(job+8)-(ny-1)*pitch)/2;
    let saved=m_state();m_fresh();
    let cells=sl_support_cells(job,plan,nx,ny,pitch,x0,y0);
    let scratch=m_state();m_restore(saved);
    let ok=cells!=0;
    if ok && load64(plan+16) {
        let stride=(nx+2)*8;let first=cells+stride+8;
        ok=sl_support_runs(plan,plan,first,ny,nx,stride,8,y0/1000,x0/1000,w)
            && sl_support_runs(plan,plan+8,first,nx,ny,8,stride,x0/1000,y0/1000,w);
    }
    m_free_state(scratch);return ok;
}

fn sl_support_trace(layer,dir,lo,hi,row,role,w,lower,upper) {
    // Even an isolated sample needs a short stroke with two round caps.
    if lo==hi {lo=sl_max(lower,lo-w/4);hi=sl_min(upper,hi+w/4);}
    if dir {return sl_path(layer,row,lo,row,hi,role);}
    return sl_path(layer,lo,row,hi,row,role);
}

fn sl_support_paths(job,layer,index) {
    let plan=load64(job+112);
    if !plan || index<load64(plan+16) || index>load64(plan+24) {return 1;}
    let dir=(index-1)%2;let settings=load64(job+40);let w=j_integer(settings,"width");
    // The part is centred. Include the radius of each cap in the bed
    // limit, including on parts whose full extent matches the plate.
    let bed=j_integer(settings,"bedX");if dir {bed=j_integer(settings,"bedY");}
    let size=load64(job+dir*8);
    let lower=(size-bed*1000)/2000+w/2;let upper=(size+bed*1000)/2000-w/2;
    let run=load64(plan+dir*8);let role=0;let lo=0;let hi=0;let row=0;
    while run {
        let bottom=load64(run+24);let top=load64(run+32);
        if bottom<=index && index<=top {
            let skin=index>=top-1 || (bottom>1 && index==bottom);
            if skin || index==bottom || load64(run+40) {
                let kind=4+skin;
                if role && (kind!=role || row!=load64(run+16) || hi+w!=load64(run)) {
                    if !sl_support_trace(layer,dir,lo,hi,row,role,w,lower,upper) {return 0;}
                    role=0;
                }
                if !role {lo=load64(run);row=load64(run+16);role=kind;}
                hi=load64(run+8);
            }
        }
        run=load64(run+48);
    }
    if role {return sl_support_trace(layer,dir,lo,hi,row,role,w,lower,upper);}
    return 1;
}

fn sl_support_report(job) {
    let report=j_object();let plan=load64(job+112);let settings=load64(job+40);
    let mode="off";
    if j_integer(settings,"supports") {
        mode="everywhere";if j_integer(settings,"bedOnly") {mode="bed-only";}
    }
    cg_j_text(report,"mode",mode);
    j_add(report,"generated",j_new(5,plan && load64(plan+16)>0));
    if plan {
        cg_j_int(report,"gapLayers",1);cg_j_int(report,"interfaceLayers",2);
        j_add(report,"onModel",j_new(5,load64(plan+32)>0));
        j_add(report,"skippedOnModel",j_new(5,load64(plan+40)>0));
        let w=j_integer(settings,"width");
        j_add(report,"footprintMm2",cg_json_number(load64(plan+56)*w*w));
        if load64(plan+16) {
            cg_j_int(report,"firstLayer",load64(plan+16));cg_j_int(report,"lastLayer",load64(plan+24));
            cg_j_int(report,"firstRoofLayer",load64(plan+64));
        }
    }
    return report;
}
