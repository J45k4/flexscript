// Compound prediction, sections 5.11.23–33 and 7.10. A block stores
// reference zero in MI byte 4 and its optional second reference in byte
// 3. Byte 3 contains the luma mode for intra blocks, 8 for inter-intra.
fn av1d_compound_cdfs(p) {
    p=av1t_rows(p,2,"1198 2070 9166 7499 22475");
    p=av1t_rows(p,2,"5284 3865 3128 23152 14173 15270 31774 25120 26710");
    p=av1t_rows(p,2,"4946 9468 1503 19891 22441 15160 30731 31059 27544");
    p=av1t_rows(p,2,"2235 1423 17182 15175 30606 30489");
    p=av1t_rows(p,8,"7760 13823 15808 17641 19156 20666 26891 10730 19452 21145 22749 24039 25131 28724 10664 20221 21588 22906 24295 25387 28436 13298 16984 20471 24182 25067 25736 26422 18904 23325 25242 27432 27898 28258 30758 10725 17454 20124 22820 24195 25168 26046 17125 24273 25814 27492 28214 28704 30592 13046 23214 24505 25942 27435 28442 29330");
    p=av1t_rows(p,2,"26607 22891 18840 24594 19934 22674");
    p=av1t_rows(p,2,"18244 12865 7053 13259 9334 4644");
    av1t_rows(p,2,"23431 13171 11470 9770 9100 8233 6172 11820 7701");
    return 1;
}
fn av1d_second(m) {
    if !load8(m+4) {return 0;}return load8(m+3)&7;
}
fn av1d_second_mv(d,m) {return load64(d+368)+((m-load64(d+240))>>2);}
fn av1d_ref_pair(m) {return load8(m+4)|(av1d_second(m)<<4);}
fn av1d_ref_context(a,l,mask0,mask1) {
    let v=(a&15);let w=(l&15);let x=a>>4;let y=l>>4;
    let score=((mask0>>v)&1)+((mask0>>w)&1)+((mask0>>x)&1)+((mask0>>y)&1)
             -((mask1>>v)&1)-((mask1>>w)&1)-((mask1>>x)&1)-((mask1>>y)&1);
    return 1+(score>0)-(score<0);
}
fn av1d_comp_mode_context(above,left) {
    let a=load8(above+4);let l=load8(left+4);
    let ac=av1d_second(above);let lc=av1d_second(left);
    if !load8(above) {
        if !load8(left) {return 1;}if lc {return 3;}return l>=5;
    }
    if !load8(left) {if ac {return 3;}return a>=5;}
    if !ac && !lc {return (a>=5)!=(l>=5);}
    if !ac {return 2+(!a || a>=5);}if !lc {return 2+(!l || l>=5);}
    return 4;
}
fn av1d_comp_ref_context(above,left) {
    let a=load8(above+4);let l=load8(left+4);
    let ac=av1d_second(above);let lc=av1d_second(left);
    let au=ac && ((a>=5)==(ac>=5));let lu=lc && ((l>=5)==(lc>=5));
    if a && l {
        let same=(a>=5)==(l>=5);
        if !ac && !lc {return 1+2*same;}
        if !ac || !lc {if au || lu {return 3+same;}return 1;}
        if !au && !lu {return 0;}if !au || !lu {return 2;}
        return 3+((a==5)==(l==5));
    }
    if !ac && !lc {return 2;}
    if load8(above) && load8(left) {return 1+2*(au||lu);}
    return 4*(au||lu);
}
fn av1d_read_refs(d,b,above,left) {
    if load8(d+3844) {
        let f=av1d_feature(d);
        if load8(f+12) {store8(b+4,load8(f+12)-1);return load8(b+4)!=0;}
        if load8(f+13) || load8(f+14) {store8(b+4,1);return 1;}
    }
    if load8(b+102) {
        store8(b+4,load8(d+531));store8(b+3,load8(d+532));return 1;
    }
    let a=av1d_ref_pair(above);let l=av1d_ref_pair(left);
    if !load8(d+524) || vid_min(load8(b),load8(b+1))<8 ||
       !av1d_symbol(d,AV1T_COMP_MODE+24*av1d_comp_mode_context(above,left),2) {
        store8(b+4,av1d_single_ref(d,a,l));return !av1d_error(d);
    }
    let first=1;let other=2;
    if !av1d_symbol(d,AV1D_PAIR_TYPE+24*av1d_comp_ref_context(above,left),2) {
        if av1d_symbol(d,AV1D_PAIR_UNI+72*av1d_ref_context(a,l,30,224),2) {first=5;other=7;}
        else if av1d_symbol(d,AV1D_PAIR_UNI+24+72*av1d_ref_context(a,l,4,24),2) {
            other=3+av1d_symbol(d,AV1D_PAIR_UNI+48+72*av1d_ref_context(a,l,8,16),2);
        }
    }else {
        if av1d_symbol(d,AV1D_PAIR_FWD+72*av1d_ref_context(a,l,6,24),2) {
            first=3+av1d_symbol(d,AV1D_PAIR_FWD+48+72*av1d_ref_context(a,l,8,16),2);
        }else {first=1+av1d_symbol(d,AV1D_PAIR_FWD+24+72*av1d_ref_context(a,l,2,4),2);}
        if av1d_symbol(d,AV1D_PAIR_BWD+48*av1d_ref_context(a,l,96,128),2) {other=7;}
        else {other=5+av1d_symbol(d,AV1D_PAIR_BWD+24+48*av1d_ref_context(a,l,32,64),2);}
    }
    store8(b+4,first);store8(b+3,other);return !av1d_error(d);
}
// A compound search stores two 32-bit vectors in each 64-bit stack
// entry. If fewer than two pairs match, rank exact reference matches
// ahead of sign-adjusted substitutions and then global motion.
fn av1d_rebias(d,mv,source,target) {
    if load8(d+552+source)!=load8(d+552+target) {return av1d_mv(-av1d_mvx(mv),-av1d_mvy(mv));}
    return mv;
}
fn av1d_partial_mv(d,p,target,ref,mv) {
    let count=load64(p);
    if target==ref && count<2 {store64(p+16+count*8,mv);store64(p,count+1);}
    else {
        count=load64(p+8);
        if count<2 {
            store64(p+32+count*8,av1d_rebias(d,mv,ref,target));store64(p+8,count+1);
        }
    }
    return 1;
}
fn av1d_partial_pick(d,p,ref,i) {
    let count=load64(p);if i<count {return load64(p+16+8*i);}
    i=i-count;if i<load64(p+8) {return load64(p+32+8*i);}
    return av1d_global_mv(d,ref);
}
fn av1d_fill_pairs(d,b,s,t) {
    let i=0;
    while i<2 && load64(s)<2 {
        let v=av1d_partial_pick(d,t,load8(b+4),i)|(av1d_partial_pick(d,t+48,load8(b+3),i)<<32);
        let count=load64(s);
        if i || !count || load64(s+32)!=v {
            store64(s+32+16*count,v);store64(s+40+16*count,2);store64(s,count+1);
        }
        i=i+1;
    }
    return 1;
}
fn av1d_assign_pair(d,b,s,x,y) {
    let mode=0;
    if !load8(b+102) {
        let idx=5*(load64(s+24)>>1)+vid_min(4,load64(s+16));
        let ctx=load8("011111234444567"+idx)-48;
        mode=av1d_symbol(d,AV1D_PAIR_MODE+72*ctx,8);
    }
    let i=0;
    if mode==7 {i=av1d_drl(d,s,0);}
    else if mode==1 || mode==4 || mode==5 {i=av1d_drl(d,s,1);}
    let a=load8("01031323"+mode)-48;let l=load8("01303123"+mode)-48;
    store8(b+5,av1d_max(a,l));
    return av1d_set_mv(d,b,s,x,y,0,a,i) && av1d_set_mv(d,b,s,x,y,1,l,i);
}
fn av1d_comp_context(m,group) {
    if av1d_second(m) {return (load8(m+11)>>(1+group))&1;}
    return (load8(m+4)==7)*(1+2*group);
}
fn av1d_comp_distance(d,ref) {return av1d_abs(av1d_dist(d,av1d_ref_hint(d,ref),load8(d+519)));}
fn av1d_comp_weight(d0,d1) {
    d0=vid_min(31,d0);d1=vid_min(31,d1);
    let order=d0<=d1;let lo=vid_min(d0,d1);let hi=av1d_max(d0,d1);
    let weight=3;
    if 3*lo>2*hi {weight=7;}else if 5*lo>2*hi {weight=5;}else if 7*lo>2*hi {weight=4;}
    if order {return weight;}return 16-weight;
}
fn av1d_comp_type(d,b,above,left,size) {
    let group=0;let index=1;let weight=32;
    if !load8(b+102) {
        if load8(d+261) {
            let ctx=vid_min(5,av1d_comp_context(above,1)+av1d_comp_context(left,1));
            group=av1d_symbol(d,AV1D_PAIR_GROUP+24*ctx,2);
        }
        if group {
            let wedge=(size>=3 && size<=9) || size==18 || size==19;
            let idx=size-3;if size>=18 {idx=size-11;}
            if wedge && !av1d_symbol(d,AV1D_PAIR_MASK+24*idx,2) {
                store8(b+98,1+av1d_wedge_index(d,size));
            }
            store8(b+101,av1d_bool(d,16384));
        }else if load8(d+276) {
            let d0=av1d_comp_distance(d,load8(b+3));let d1=av1d_comp_distance(d,load8(b+4));
            let ctx=3*(d0==d1)+av1d_comp_context(above,0)+av1d_comp_context(left,0);
            index=av1d_symbol(d,AV1D_PAIR_INDEX+24*ctx,2);
            if !index {weight=4*av1d_comp_weight(d0,d1);}
        }
    }
    store8(b+11,load8(b+102)+2*index+4*group);store8(b+100,weight);
    return !av1d_error(d);
}
// Preserve four fractional bits in both predictions until after blending.
// A signed 64-bit word per sample also handles negative interpolation taps.
fn av1d_pair_value(d,b,c,x,y,w,h,ref,mv,dst) {
    let sub=c!=0;let stride=av1d_stride(d,c);let width=av1d_width(d)>>sub;let height=av1d_height(d)>>sub;
    let slot=av1d_slot(d,ref);if !slot {return 0;}
    let src=av1d_sample(d,av1d_pic(d,slot),c,0,0);
    if w>=8 && h>=8 && load8(b+5)==2 && !load8(d+515) && (load8(d+538)&(1<<ref)) {
        return av1d_warp(d,av1d_global(d,ref),dst,src,stride,sub,x,y,w,h,width,height,w);
    }
    let dx=av1d_mvx(mv)<<(1-sub);let dy=av1d_mvy(mv)<<(1-sub);
    let sx=x+(dx>>4);let sy=y+(dy>>4);
    if !((dx|dy)&15) {
        let j=0;
        while j<h {
            let row=src+stride*av1d_clip(sy+j,0,height-1);let i=0;
            while i<w {
                store64(dst,load8(row+av1d_clip(sx+i,0,width-1))<<4);dst=dst+8;i=i+1;
            }
            j=j+1;
        }
        return 1;
    }
    let fx=av1d_kernel(d,load8(b+10),w,dx&15);let fy=av1d_kernel(d,load8(b+9),h,dy&15);
    return av1d_motion_filter(d,dst,src,stride,w,h,sx,sy,width,height,fx,fy,1);
}
fn av1d_pair_plane(d,b,c,x,y,w,h) {
    let uv=c!=0;x=x>>uv;y=y>>uv;w=w>>uv;h=h>>uv;
    let a=d+1490944;let l=a+131072;let mask=l+131072;
    if !av1d_pair_value(d,b,c,x,y,w,h,load8(b+4),bytes_load32(b+12),a) ||
       !av1d_pair_value(d,b,c,x,y,w,h,load8(b+3),bytes_load32(b+104),l) {return 0;}
    let masked=load8(b+11)&4;let wedge=load8(b+98);let sign=load8(b+101);
    if !uv && wedge {av1d_wedge_mask(mask,w,h,wedge-1,sign);}
    let dst=av1d_dst(d,c,x,y);let stride=av1d_stride(d,c);
    let j=0;let m=load8(b+100);
    while j<h {
        let i=0;
        while i<w {
            let v=load64(a);let r=load64(l);
            if masked {
                if !uv && !wedge {
                    m=vid_min(64,38+((av1d_abs(v-r)+8)>>8));if sign {m=64-m;}
                    store8(mask+j*w+i,m);
                }else {m=av1d_mask_sample(mask,load8(b),i,j,uv);}
            }
            store8(dst+i,av1d_sat((m*v+(64-m)*r+512)>>10));
            a=a+8;l=l+8;i=i+1;
        }
        dst=dst+stride;j=j+1;
    }
    return 1;
}
