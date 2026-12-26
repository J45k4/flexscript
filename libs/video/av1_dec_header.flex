// Tile geometry in pixels, including the 8-aligned bottom and right edges.
fn av1d_ceil_log(n) {return word_high_bit(n-1)+1;}
fn av1d_tile_axis(d,p,count,pixels,bits,limit) {
    let n=0;let start=0;let sb=av1d_sb(d);let largest=0;let step=0;
    if bits>=0 {step=(count+(1<<bits)-1)>>bits;}
    while start<count {
        if n>=64 {return 0;}
        store64(p+8*n,start*sb);n=n+1;
        if bits<0 {step=1+av1d_ns(d,vid_min(count-start,limit));}
        largest=av1d_max(largest,step);start=start+step;
    }
    store64(p+8*n,pixels);store64(d+760,largest);return n;
}
fn av1d_tile_info(d) {
    let sb=av1d_sb(d);let cw=load64(d+192)/sb;let ch=load64(d+200)/sb;
    let maxw=4096/sb;let area=maxw*(2304/sb);
    let cl=av1d_ceil_log((cw+maxw-1)/maxw);
    let minbits=av1d_max(cl,av1d_ceil_log((cw*ch+area-1)/area));
    let rl=0;let cols=0;let rows=0;
    let uniform=av1d_bit(d);store8(d+541,uniform);
    if uniform {
        let cmax=av1d_ceil_log(vid_min(64,cw));let rmax=av1d_ceil_log(vid_min(64,ch));
        while cl<cmax && av1d_bit(d) {cl=cl+1;}
        rl=av1d_max(0,minbits-cl);
        while rl<rmax && av1d_bit(d) {rl=rl+1;}
        cols=av1d_tile_axis(d,d+1024,cw,av1d_cols(d),cl,maxw);
        rows=av1d_tile_axis(d,d+1552,ch,av1d_rows(d),rl,ch);
    }else {
        cols=av1d_tile_axis(d,d+1024,cw,av1d_cols(d),-1,maxw);
        if !cols {return 0;}
        area=cw*ch;
        if minbits {area=area>>(minbits+1);}
        let maxh=av1d_max(1,area/load64(d+760));
        rows=av1d_tile_axis(d,d+1552,ch,av1d_rows(d),-1,maxh);
        if !rows {return 0;}
        cl=av1d_ceil_log(cols);rl=av1d_ceil_log(rows);
    }
    if !cols || !rows || cols*rows>512 {return 0;}
    store64(d+608,cols);store64(d+616,rows);store64(d+624,cl+rl);
    if cl+rl {
        let id=av1d_bits(d,cl+rl);if id>=rows*cols {return 0;}
        store64(d+640,id);store64(d+632,1+av1d_bits(d,2));
    }
    return !av1d_error(d);
}
fn av1d_delta(d) {if !av1d_bit(d) {return 0;}return (av1d_bits(d,7)^64)-64;}
fn av1d_quant_scales(d,q) {
    store64(d+704,av1t_dc(av1d_sat(q+load64(d+568))));store64(d+712,av1t_ac(q));
    store64(d+720,av1t_dc(av1d_sat(q+load64(d+576))));store64(d+728,av1t_ac(av1d_sat(q+load64(d+584))));
    store64(d+736,av1t_dc(av1d_sat(q+load64(d+592))));store64(d+744,av1t_ac(av1d_sat(q+load64(d+600))));
    return 1;
}
fn av1d_quant(d) {
    let q=av1d_bits(d,8);let yd=av1d_delta(d);let diff=load8(d+271) && av1d_bit(d);
    let ud=av1d_delta(d);let ua=av1d_delta(d);let vd=ud;let va=ua;
    if diff {vd=av1d_delta(d);va=av1d_delta(d);}
    store64(d+560,q);store64(d+568,yd);store64(d+576,ud);store64(d+584,ua);
    store64(d+592,vd);store64(d+600,va);
    if av1d_bit(d) || !av1d_segments(d,!(yd|ud|ua|vd|va)) {return 0;} // no quantization matrices
    if q && av1d_bit(d) {
        store8(d+536,1<<av1d_bits(d,2));
        if !av1d_intrabc(d) && av1d_bit(d) {
            store8(d+4008,1<<av1d_bits(d,2));store8(d+4009,av1d_bit(d));
        }
    }
    return !av1d_error(d);
}
fn av1d_filters(d) {
    if !av1d_loop_params(d) || !av1d_cdef_params(d) {return 0;}
    if av1d_lossless(d) {return 1;}
    if !av1d_lr_params(d) {return 0;}
    store8(d+522,av1d_bit(d)); // TX_MODE_SELECT
    return !av1d_error(d);
}
fn av1d_size(d,override,refs) {
    let found=0;
    if refs && override {
        let i=0;while i<7 && !found {found=av1d_bit(d);i=i+1;}
    }
    if override && !found {
        if av1d_bits(d,load64(d+288))+1!=av1d_width(d) ||
           av1d_bits(d,load64(d+296))+1!=av1d_height(d) {return 0;}
    }
    if load8(d+268) && av1d_bit(d) {return 0;} // super-resolution
    if !found && av1d_bit(d) {
        if av1d_bits(d,16)+1!=av1d_width(d) || av1d_bits(d,16)+1!=av1d_height(d) {return 0;}
    }
    return !av1d_error(d);
}
fn av1d_dist(d,a,b) {
    let bits=load8(d+264);if !bits {return 0;}
    let m=1<<(bits-1);let diff=a-b;
    return (diff&(m-1))-(diff&m);
}
fn av1d_ref_hint(d,i) {return load64(d+448+8*load8(d+544+i));}
// Section 7.8. The signed distance from the current picture keeps
// order-hint wraparound and ties independent of the physical DPB slots.
fn av1d_find_ref(d,used,past,latest) {
    let best=-1;let value=0;let i=0;
    while i<8 {
        let dist=av1d_dist(d,load64(d+448+8*i),load8(d+519));
        if !(used&(1<<i)) && (dist<0)==past &&
           (best<0 || (dist>=value)==latest) {best=i;value=dist;}
        i=i+1;
    }
    return best;
}
fn av1d_short_refs(d,last,gold) {
    bytes_fill(d+545,255,7);store8(d+545,last);store8(d+548,gold);
    let hint=load8(d+519);
    if av1d_dist(d,av1d_ref_hint(d,1),hint)>=0 || av1d_dist(d,av1d_ref_hint(d,4),hint)>=0 {return 0;}
    let used=(1<<last)|(1<<gold);let i=0;
    // Farthest backward, then the two nearest backward references.
    // Fill any gaps with the latest remaining forward references.
    while i<8 {
        let ref=load8("75623567"+i)-48;
        if load8(d+544+ref)==255 {
            let idx=av1d_find_ref(d,used,i>=3,!i || i>=3);
            if idx<0 && i>=3 {idx=av1d_find_ref(d,0,1,0);}
            if idx>=0 {store8(d+544+ref,idx);used=used|(1<<idx);}
        }
        i=i+1;
    }
    return !av1d_error(d);
}
fn av1d_skip_allowed(d) {
    if !load8(d+264) {return 0;}
    let fwd=0;let back=0;let i=1;
    while i<=7 {
        let hint=av1d_ref_hint(d,i);let dist=av1d_dist(d,hint,load8(d+519));
        if dist>0 && (!back || av1d_dist(d,hint,av1d_ref_hint(d,back))<0) {back=i;}
        if dist<0 && (!fwd || av1d_dist(d,hint,av1d_ref_hint(d,fwd))>0) {fwd=i;}
        i=i+1;
    }
    if !fwd {return 0;}
    if !back {
        i=1;
        while i<=7 {
            let hint=av1d_ref_hint(d,i);
            if av1d_dist(d,hint,av1d_ref_hint(d,fwd))<0 &&
               (!back || av1d_dist(d,hint,av1d_ref_hint(d,back))>0) {back=i;}
            i=i+1;
        }
    }
    if !back {return 0;}
    store8(d+531,vid_min(fwd,back));store8(d+532,av1d_max(fwd,back));return 1;
}
// Frame IDs run in decode order, including hidden pictures. Reject a
// duplicate or backwards step, then retire any DPB entry too old for an
// explicitly signalled delta. Leave its order hint for short signalling.
fn av1d_read_id(d,reset) {
    let bits=load8(d+280);
    if !bits {return 1;}
    let id=av1d_bits(d,bits);let mask=(1<<bits)-1;
    store64(d+312,id);
    if reset {return !av1d_error(d);}
    let diff=(id+1-load64(d+304))&mask;
    if !diff || diff>=(1<<(bits-1)) {return 0;}
    let limit=1<<load8(d+279);let i=0;
    while i<8 {
        let slot=av1d_ref(d,i);
        if slot && ((id-av1d_frame_id(d,slot))&mask)>limit {store64(d+384+8*i,0);}
        i=i+1;
    }
    return !av1d_error(d);
}
fn av1d_inter_header(d,override,resilient) {
    let short=load8(d+264) && av1d_bit(d);
    if short {
        let last=av1d_bits(d,3);let gold=av1d_bits(d,3);
        if !av1d_short_refs(d,last,gold) {return 0;}
    }
    let i=1;
    while i<=7 {
        if !short {store8(d+544+i,av1d_bits(d,3));}
        let slot=av1d_slot(d,i);if !slot {return 0;}
        if load8(d+279) {
            let delta=1+av1d_bits(d,load8(d+279));
            let expected=(load64(d+312)-delta)&((1<<load8(d+280))-1);
            if expected!=av1d_frame_id(d,slot) {return 0;}
        }
        store8(d+552+i,av1d_dist(d,av1d_ref_hint(d,i),load8(d+519))>0);
        i=i+1;
    }
    if !av1d_size(d,override,!resilient) {return 0;}
    if !load8(d+515) {store8(d+516,av1d_bit(d));}
    let filter=4;if !av1d_bit(d) {filter=av1d_bits(d,2);}
    store8(d+517,filter);store8(d+518,av1d_bit(d));
    if !resilient && load8(d+265) {store8(d+529,av1d_bit(d));}
    return !av1d_error(d);
}
fn av1d_subexp(d,count) {
    let k=3;let start=0;
    while count>start+(3<<k) {
        if !av1d_bit(d) {return start+av1d_bits(d,k);}
        start=start+(1<<k);if start>8 {k=k+1;}
    }
    return start+av1d_ns(d,count-start);
}
fn av1d_recenter(r,v) {
    if v>2*r {return v;}
    if v&1 {return r-((v+1)>>1);}return r+(v>>1);
}
// All six parameters use 16 fractional bits in the saved model.
// The header codes reduced-precision deltas relative to the primary
// reference, with the two diagonal coefficients centred on unity.
fn av1d_global_param(d,prev,offset,mx,shift,center) {
    let r=0;if prev {r=(load64(prev+offset)-center)>>shift;}
    let v=av1d_subexp(d,2*mx+1);
    if r<=0 {v=av1d_recenter(r+mx,v)-mx;}
    else {v=mx-av1d_recenter(mx-r,v);}
    return (v<<shift)+center;
}
fn av1d_global_motion(d) {
    let primary=load8(d+526);let saved=0;
    if primary!=7 {saved=av1d_saved_global(d,av1d_slot(d,primary+1));}
    bytes_fill(av1d_global(d,0),0,AV1D_GLOBAL_BYTES);
    let i=1;
    while i<=7 {
        let p=av1d_global(d,i);store64(p+16,65536);store64(p+40,65536);
        if !av1d_intra(d) && av1d_bit(d) {
            let prev=0;if saved {prev=saved+80*i;}
            let rot=av1d_bit(d);let mx=4096;let shift=10;
            if !rot && av1d_bit(d) {
                store8(d+528,load8(d+528)|(1<<i));
                mx=512>>(!load8(d+516));shift=13+(!load8(d+516));
            }else {
                store8(d+537,load8(d+537)|(1<<i));
                store64(p+16,av1d_global_param(d,prev,16,4096,1,65536));
                store64(p+24,av1d_global_param(d,prev,24,4096,1,0));
                if rot {
                    store8(d+542,load8(d+542)|(1<<i));
                    store64(p+32,-load64(p+24));store64(p+40,load64(p+16));
                }
                else {
                    store64(p+32,av1d_global_param(d,prev,32,4096,1,0));
                    store64(p+40,av1d_global_param(d,prev,40,4096,1,65536));
                }
                if av1d_shear(p) {store8(d+538,load8(d+538)|(1<<i));}
            }
            store64(p,av1d_global_param(d,prev,0,mx,shift,0));
            store64(p+8,av1d_global_param(d,prev,8,mx,shift,0));
        }
        i=i+1;
    }
    return !av1d_error(d);
}
// Flags at 512: frame type, disable CDF update, screen tools, integer MV,
// high precision, interpolation filter, switchable motion, order hint,
// disable frame-end CDF update, lossless, select transform size, reduced
// transform set, reference select, warped motion, primary ref, refresh mask,
// translated references, use_ref_frame_mvs, skip mode and its reference pair,
// show_frame, showable_frame, show-existing slot (0 for coded), delta Q step,
// non-translational global references and those with valid shear, allow_intrabc,
// error resilient mode, uniform tile spacing, rotzoom references.
fn av1d_header(d) {
    bytes_fill(d+512,0,256);
    let reduced=load8(d+256);let type=0;let resilient=1;let shown=1;let showable=0;
    if !reduced {
        if av1d_bit(d) {
            let idx=av1d_bits(d,3);let slot=av1d_ref(d,idx);
            if av1d_error(d) || load64(d+32)!=3 || !slot || !load8(av1d_saved_info(d,slot)+2) {return 0;}
            if load8(d+280) && av1d_bits(d,load8(d+280))!=av1d_frame_id(d,slot) {return 0;}
            store8(d+535,slot);store8(d+512,load8(av1d_saved_info(d,slot)));
            store8(d+519,load64(d+448+8*idx));return !av1d_error(d);
        }
        type=av1d_bits(d,2);shown=av1d_bit(d);
        if (type || !shown) && (load8(d+275) || !load64(d+304)) {return 0;}
        if shown {showable=type!=0;}else {showable=av1d_bit(d);}
        if type!=3 && (type || !shown) {resilient=av1d_bit(d);}
    }
    store8(d+533,shown);store8(d+534,showable);store8(d+540,resilient);
    store8(d+512,type);store8(d+513,av1d_bit(d));
    let screen=load8(d+266);if screen==2 {screen=av1d_bit(d);}store8(d+514,screen);
    let integer=0;
    if screen {integer=load8(d+267);if integer==2 {integer=av1d_bit(d);}}
    store8(d+515,integer || av1d_intra(d));
    if !av1d_read_id(d,!type && shown) {return 0;}
    let override=type==3 || (!reduced && av1d_bit(d));
    let hints=load8(d+264);store8(d+519,av1d_bits(d,hints));
    let primary=7;if !av1d_intra(d) && !resilient {primary=av1d_bits(d,3);}
    store8(d+526,primary);
    let refresh=255;if type!=3 && (type || !shown) {refresh=av1d_bits(d,8);}
    if type==2 && refresh==255 {return 0;}
    store8(d+527,refresh);
    if (!av1d_intra(d) || refresh!=255) && resilient && hints {
        let i=0;
        while i<8 {
            if av1d_bits(d,hints)!=load64(d+448+8*i) {store64(d+384+8*i,0);}
            i=i+1;
        }
    }
    if av1d_intra(d) {
        if !av1d_size(d,override,0) {return 0;}
        if screen {store8(d+539,av1d_bit(d));}
    }else if !av1d_inter_header(d,override,resilient) {return 0;}
    store8(d+520,reduced || load8(d+513) || av1d_bit(d));
    if !av1d_tile_info(d) || !av1d_quant(d) || !av1d_filters(d) {return 0;}
    if !av1d_intra(d) {
        let select=av1d_bit(d);store8(d+524,select);
        if select && av1d_skip_allowed(d) {store8(d+530,av1d_bit(d));}
        if !resilient && load8(d+262) {store8(d+525,av1d_bit(d));}
    }
    store8(d+523,av1d_bit(d));
    if !av1d_global_motion(d) {return 0;}
    if load8(d+274) && (shown || showable) && av1d_bit(d) {return 0;} // no film grain synthesis
    return !av1d_error(d);
}
