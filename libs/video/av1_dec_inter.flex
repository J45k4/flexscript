// Inter prediction. A motion vector is two signed 16-bit
// components in eighth-luma-pixel units (horizontal first in the map).
fn av1d_mv(x,y) {return (x&65535)|((y&65535)<<16);}
fn av1d_mvx(mv) {return ((mv&65535)^32768)-32768;}
fn av1d_mvy(mv) {return (((mv>>16)&65535)^32768)-32768;}
fn av1d_lower_mv(d,x,y) {
    if load8(d+515) {
        let a=((av1d_abs(x)+3)>>3)*8;let b=((av1d_abs(y)+3)>>3)*8;
        if x<0 {a=-a;}if y<0 {b=-b;}x=a;y=b;
    }else if !load8(d+516) {x=2*(x/2);y=2*(y/2);}
    return av1d_mv(x,y);
}
fn av1d_global_mv(d,ref) {
    let p=av1d_global(d,ref);
    // TRANSLATION transmits the row before the column. For a general
    // model, project the current block centre using its X and Y rows.
    if load8(d+528)&(1<<ref) {return av1d_lower_mv(d,load64(p+8)>>13,load64(p)>>13);}
    if !(load8(d+537)&(1<<ref)) {return 0;}
    let b=d+2080;let x=load64(b+40)+load8(b)/2-1;let y=load64(b+48)+load8(b+1)/2-1;
    let dx=(load64(p+16)-65536)*x+load64(p+24)*y+load64(p);
    let dy=load64(p+32)*x+(load64(p+40)-65536)*y+load64(p+8);
    let low=!load8(d+516);
    return av1d_lower_mv(d,av1d_signed_round(dx,13+low)<<low,av1d_signed_round(dy,13+low)<<low);
}
fn av1d_ref_bit(d,idx,a,l,mask0,mask1) {
    let ctx=av1d_ref_context(a,l,mask0,mask1);
    return av1d_symbol(d,AV1T_SINGLE_REF+24*(ctx*6+idx),2);
}
fn av1d_single_ref(d,a,l) {
    if av1d_ref_bit(d,0,a,l,30,224) {
        if av1d_ref_bit(d,1,a,l,96,128) {return 7;}
        return 5+av1d_ref_bit(d,5,a,l,32,64);
    }
    if av1d_ref_bit(d,2,a,l,6,24) {return 3+av1d_ref_bit(d,4,a,l,8,16);}
    return 1+av1d_ref_bit(d,3,a,l,2,4);
}
// At most eight candidates in the MV stack. Entries are pairs
// of packed MV and search weight, with the nearest region sorted first.
fn av1d_add_mv(s,mv,weight) {
    let count=load64(s);let i=0;
    while i<count && load64(s+32+i*16)!=mv {i=i+1;}
    if i<count {
        let p=s+40+i*16;store64(p,load64(p)+weight);
    }else if count<8 {
        store64(s+32+i*16,mv);store64(s+40+i*16,weight);store64(s,count+1);
    }
    return 1;
}
fn av1d_candidate(d,s,m,ref,weight) {
    if !load8(m+4) {return 0;}
    let other=load64(s+168);let mv=0;
    if other {
        if load8(m+4)!=ref || av1d_second(m)!=other {return 0;}
        mv=bytes_load32(m+12)|(bytes_load32(av1d_second_mv(d,m))<<32);
    }else if load8(m+4)==ref {mv=bytes_load32(m+12);}
    else if av1d_second(m)==ref {mv=bytes_load32(av1d_second_mv(d,m));}
    else {return 0;}
    if load8(m+5)==2 && vid_min(load8(m),load8(m+1))>=8 {
        let warp=load8(d+537);
        if warp&(1<<ref) {mv=(mv&(-4294967296))|av1d_global_mv(d,ref);}
        if other && (warp&(1<<other)) {mv=(mv&4294967295)|(av1d_global_mv(d,other)<<32);}
    }
    if load8(m+5)==3 {store64(s+8,1);} // At least one NEWMV component.
    return av1d_add_mv(s,mv,weight);
}
fn av1d_inside(d,x,y) {
    return x>=av1d_x0(d) && y>=av1d_y0(d) && x<av1d_x1(d) && y<av1d_y1(d);
}
fn av1d_scan_mv(d,s,b,vertical,dist) {
    let x=load64(b+40);let y=load64(b+48);let size=load8(b+vertical);let found=0;
    if vertical {x=x-dist;if dist>4 {x=x+((x+dist)&4);y=y|4;}}
    else {y=y-dist;if dist>4 {y=y+((y+dist)&4);x=x|4;}}
    let i=0;
    while i<vid_min(64,size) && av1d_inside(d,x,y) {
        let m=av1d_mi(d,x,y);let step=vid_min(size,load8(m+vertical));
        if !step {return found;}
        if dist>4 {step=av1d_max(8,step);}if size>=64 {step=av1d_max(16,step);}
        found=found|av1d_candidate(d,s,m,load8(b+4),step/2);
        if vertical {y=y+step;}else {x=x+step;}i=i+step;
    }
    return found;
}
fn av1d_mv_sort(s,lo,hi) {
    let i=lo+1;
    while i<hi {
        let p=s+32+i*16;let mv=load64(p);let weight=load64(p+8);let j=i;
        while j>lo && load64(p-8)<weight {
            store64(p,load64(p-16));store64(p+8,load64(p-8));p=p-16;j=j-1;
        }
        store64(p,mv);store64(p+8,weight);i=i+1;
    }
    return 1;
}
fn av1d_mv_extra(d,s,b,x,y) {
    let n=vid_min(64,vid_min(load8(b),load8(b+1)));
    n=vid_min(n,vid_min(av1d_cols(d)-x,av1d_rows(d)-y));let pass=0;
    let t=d+3072;let other=load64(s+168);
    if other {bytes_fill(t,0,96);}
    while pass<2 && load64(s)<2 {
        let i=0;
        while i<n && load64(s)<2 {
            let m=0;if pass {m=av1d_left(d,x,y+i);}else {m=av1d_above(d,x+i,y);}
            let step=load8(m+pass);if !step {i=n;}else {i=i+step;}
            let list=0;let ref=load8(m+4);
            // Section 7.10.2.13 scans both lists of this neighbour.
            // With one candidate already present a compound neighbour
            // can supply two more, which changes the DRL syntax.
            while list<2 && ref {
                let v=bytes_load32(m+12);if list {v=bytes_load32(av1d_second_mv(d,m));}
                if other {
                    av1d_partial_mv(d,t,load8(b+4),ref,v);
                    av1d_partial_mv(d,t+48,other,ref,v);
                }else {
                    v=av1d_rebias(d,v,ref,load8(b+4));let count=load64(s);
                    if !count || (load64(s+32)!=v && (count<2 || load64(s+48)!=v)) {
                        store64(s+32+16*count,v);store64(s+40+16*count,2);store64(s,count+1);
                    }
                }
                ref=av1d_second(m);list=list+1;
            }
        }
        pass=pass+1;
    }
    if other {av1d_fill_pairs(d,b,s,t);}
    return 1;
}
fn av1d_mv_stack(d,b,s,x,y) {
    store64(s,0);store64(s+8,0);store64(s+168,av1d_second(b));
    let w=load8(b);let h=load8(b+1);let ref=load8(b+4);
    let a=av1d_scan_mv(d,s,b,0,4);let l=av1d_scan_mv(d,s,b,1,4);
    if av1d_max(w,h)<=64 && av1d_inside(d,x+w,y-4) {
        a=a|av1d_candidate(d,s,av1d_mi(d,x+w,y-4),ref,4);
    }
    let close=a+l;let nearest=load64(s);let fresh=load64(s+8);let i=0;
    while i<nearest {let p=s+40+16*i;store64(p,load64(p)+640);i=i+1;}
    store64(s+160,0);
    if load8(d+529) {av1d_temporal_scan(d,s,ref,x,y,w,h);}
    if av1d_inside(d,x-4,y-4) {a=a|av1d_candidate(d,s,av1d_mi(d,x-4,y-4),ref,4);}
    a=a|av1d_scan_mv(d,s,b,0,12);l=l|av1d_scan_mv(d,s,b,1,12);
    if h>4 {a=a|av1d_scan_mv(d,s,b,0,20);}if w>4 {l=l|av1d_scan_mv(d,s,b,1,20);}
    av1d_mv_sort(s,0,nearest);av1d_mv_sort(s,nearest,load64(s));
    // The extra search only admits references later than INTRA_FRAME.
    if load64(s)<2 && !av1d_intrabc(d) {av1d_mv_extra(d,s,b,x,y);}
    i=load64(s);
    while i<2 {store64(s+32+16*i,av1d_global_mv(d,ref));i=i+1;}
    let total=a+l;let newctx=vid_min(1,total);let refctx=total;
    if close==1 {newctx=3-fresh;refctx=2+total;}
    else if close==2 {newctx=5-fresh;refctx=5;}
    store64(s+16,newctx);store64(s+24,refctx);
    return close;
}
fn av1d_mv_component(d,c) {
    let sign=av1d_symbol(d,AV1T_MV_SIGN+24*c,2);let cls=av1d_symbol(d,AV1T_MV_CLASS+96*c,11);
    let mag=0;let fract=3;let hp=1;
    if !cls {
        mag=av1d_symbol(d,AV1T_MV_CLASS0_BIT+24*c,2);
        if !load8(d+515) {fract=av1d_symbol(d,AV1T_MV_CLASS0_FR+40*(2*c+mag),4);}
        if load8(d+516) {hp=av1d_symbol(d,AV1T_MV_CLASS0_HP+24*c,2);}
    }else {
        mag=1<<cls;let i=0;
        while i<cls {mag=mag|(av1d_symbol(d,AV1T_MV_BIT+24*(10*c+i),2)<<i);i=i+1;}
        if !load8(d+515) {fract=av1d_symbol(d,AV1T_MV_FR+40*c,4);}
        if load8(d+516) {hp=av1d_symbol(d,AV1T_MV_HP+24*c,2);}
    }
    mag=8*mag+2*fract+hp+1;if sign {return -mag;}return mag;
}
fn av1d_drl(d,s,start) {
    let i=start;
    while i<start+2 && i+1<load64(s) {
        let ctx=0;
        if load64(s+40+16*i)<640 {ctx=2;}
        else if load64(s+56+16*i)<640 {ctx=1;}
        if !av1d_symbol(d,AV1T_DRL_MODE+24*ctx,2) {return i;}
        i=i+1;
    }
    return i;
}
fn av1d_assign_mv(d,b,s,x,y) {
    if load8(d+3844) && (load8(av1d_feature(d)+13) || load8(av1d_feature(d)+14)) {
        store8(b+5,2);return av1d_set_mv(d,b,s,x,y,0,2,0);
    }
    let mode=3;let pos=0; // 0 nearest, 1 near, 2 global, 3 new
    if !av1d_symbol(d,AV1T_NEW_MV+24*load64(s+16),2) {pos=av1d_drl(d,s,0);}
    else if !av1d_symbol(d,AV1T_ZERO_MV+24*load64(s+160),2) {mode=2;}
    else {
        mode=av1d_symbol(d,AV1T_REF_MV+24*load64(s+24),2);
        if mode {pos=av1d_drl(d,s,1);}
    }
    store8(b+5,mode);return av1d_set_mv(d,b,s,x,y,0,mode,pos);
}
fn av1d_set_mv(d,b,s,x,y,list,mode,pos) {
    if !mode {pos=0;}
    let mv=(load64(s+32+16*pos)>>(32*list))&4294967295;
    if mode==2 {mv=av1d_global_mv(d,load8(b+4-list));}
    let dx=av1d_mvx(mv);let dy=av1d_mvy(mv);
    if mode!=2 {
        if pos<load64(s) {
            dx=av1d_clip(dx,-128-8*(x+load8(b)),128+8*(av1d_cols(d)-x));
            dy=av1d_clip(dy,-128-8*(y+load8(b+1)),128+8*(av1d_rows(d)-y));
        }
        if mode==3 {
            let copy=av1d_intrabc(d);
            if copy && !mv {
                let sb=av1d_sb(d);
                if y-av1d_y0(d)<sb {dx=-(sb+256)*8;}else {dy=-sb*8;}
            }
            let joint=av1d_symbol(d,AV1T_MV_JOINT+40*copy,4);
            if joint&2 {dy=dy+av1d_mv_component(d,2*copy);}
            if joint&1 {dx=dx+av1d_mv_component(d,2*copy+1);}
        }
    }
    if av1d_abs(dx)>16383 || av1d_abs(dy)>16383 {return 0;}
    mv=av1d_mv(dx,dy);
    if list {bytes_store32(b+104,mv);}else {bytes_store32(b+12,mv);}
    return !av1d_error(d);
}
// Section 6.10, is_mv_valid. Both the four-column decoding delay and
// the wavefront constraint apply, even for a source on an earlier row.
fn av1d_copy_valid(d,b,x,y,mv) {
    let w=load8(b);let h=load8(b+1);let uv=load8(b+17);
    let sx=x+(av1d_mvx(mv)>>3);let sy=y+(av1d_mvy(mv)>>3);
    if sx-4*(uv && w<8)<av1d_x0(d) || sy-4*(uv && h<8)<av1d_y0(d) ||
       sx+w>av1d_x1(d) || sy+h>av1d_y1(d) {return 0;}
    let sb=av1d_sb(d);let rows=y/sb-(sy+h-1)/sb;
    let cols=(x>>6)-((sx+w-1)>>6);
    let stride=(av1d_x1(d)-av1d_x0(d)+63)>>6;
    return rows>=0 && rows*stride+cols>4 && rows*(5+(sb==128))+cols>4;
}
fn av1d_copy_mode(d,b,x,y) {
    // On an intra picture, the only inter-coded blocks reference this
    // picture. Use a single local reference number for the spatial stack.
    // Both mode bytes remain DC_PRED for neighbouring intra contexts.
    store8(b+4,1);store8(b+9,3);store8(b+10,3);
    let s=d+2304;av1d_mv_stack(d,b,s,x,y);
    if !av1d_set_mv(d,b,s,x,y,0,3,!load64(s+32)) {return 0;}
    return av1d_copy_valid(d,b,x,y,bytes_load32(b+12));
}
fn av1d_overlap(d,b,x,y) {
    let i=0;
    while i<load8(b) && x+i<av1d_cols(d) {
        if load8(av1d_above(d,(x+i)|4,y)+4) {return 1;}i=i+8;
    }
    i=0;
    while i<load8(b+1) && y+i<av1d_rows(d) {
        if load8(av1d_left(d,x,(y+i)|4)+4) {return 1;}i=i+8;
    }
    return 0;
}
fn av1d_interp_mode(d,b,above,left,dir) {
    let ref=load8(b+4);let a=3;let l=3;
    if load8(above+4)==ref || av1d_second(above)==ref {a=load8(above+9+dir);}
    if load8(left+4)==ref || av1d_second(left)==ref {l=load8(left+9+dir);}
    let ctx=3;
    if a==l || l==3 {ctx=a;}else if a==3 {ctx=l;}
    return av1d_symbol(d,AV1T_INTERP_FILTER+32*(8*dir+4*(av1d_second(b)>0)+ctx),3);
}
fn av1d_inter_mode(d,b,above,left) {
    let x=load64(b+40);let y=load64(b+48);
    let size=load8(b+21);let large=vid_min(load8(b),load8(b+1))>=8;
    if !av1d_read_refs(d,b,above,left) {return 0;}
    let ref=load8(b+4);let other=av1d_second(b);
    let s=d+2304;av1d_mv_stack(d,b,s,x,y);
    if other {
        if !av1d_assign_pair(d,b,s,x,y) || !av1d_comp_type(d,b,above,left,size) {return 0;}
    }else {
        if !av1d_assign_mv(d,b,s,x,y) {return 0;}
        if load8(d+260) && size>=3 && size<=9 && !av1d_interintra_mode(d,b,size) {return 0;}
        let global_warp=load8(b+5)==2 && !load8(d+515) && (load8(d+537)&(1<<ref));
        if large && !global_warp && !load8(b+23) && load8(d+518) && av1d_overlap(d,b,x,y) {
            if load8(d+525) && !load8(d+515) && av1d_warp_samples(d,b,x,y) {
                store8(b+22,av1d_symbol(d,AV1D_MOTION_MODE+32*size,3));
            }else {store8(b+22,av1d_symbol(d,AV1D_OBMC+24*size,2));}
        }
    }
    let v=load8(d+517);let h=v;
    if v==4 {
        v=0;h=0;
        let translated=load8(d+528)&((1<<ref)|(1<<other));
        if !load8(b+102) && load8(b+22)!=2 && (!large || load8(b+5)!=2 || translated) {
            v=av1d_interp_mode(d,b,above,left,0);h=v;
            if load8(d+263) {h=av1d_interp_mode(d,b,above,left,1);}
        }
    }
    store8(b+9,v);store8(b+10,h);
    return !av1d_error(d);
}
