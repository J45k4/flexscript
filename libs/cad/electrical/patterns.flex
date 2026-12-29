// Explicit PuppyCAD land patterns or deterministic legacy package layouts.
// Array position is the physical identity: several pads may share a number.
import "../api.flex";

fn pc_pattern(x,y,r,t,height) {
    let fp=j_object();let body=j_array();
    j_add(body,0,j_number(x));j_add(body,0,j_number(y));j_add(body,0,j_number(0));
    j_add(body,0,j_number(r-x));j_add(body,0,j_number(t-y));j_add(body,0,j_number(height));
    j_add(fp,"body",body);cg_j_int(fp,"pad_count",0);cg_j_int(fp,"drill",0);
    cg_j_int(fp,"pad_table",cg_array());return fp;
}
fn pc_land(fp,number,x,y,w,h,dx,dy,shape) {
    if w<2 || h<2 || w>100000 || h>100000 || dx<0 || dy<0 || dx>w || dy>h
        || ((dx==0)!=(dy==0)) || (m_eq(shape,"circle") && w!=h)
        || (!m_eq(shape,"oval") && !m_eq(shape,"circle") && !m_eq(shape,"rect")) {
        return cg_fail("Invalid pad size, drill or shape in land pattern");
    }
    let table=j_integer(fp,"pad_table");let row=m_take(64);
    if !number {number=m_int(cg_count(table)+1);}
    if !pc_text(number) || (!m_len(number) && !dx) {return cg_fail("Only unplated drill pads may omit a pad number");}
    store64(row,x);store64(row+8,y);store64(row+16,w);store64(row+24,h);
    store64(row+32,dx);store64(row+40,dy);store64(row+48,shape);store64(row+56,number);
    cg_push_limit(table,row,pc_pin_limit());cg_j_int(fp,"pad_count",cg_count(table));
    if dx && m_len(number) {cg_j_int(fp,"drill",1);}
    return 1;
}
fn pc_authored_pattern(pattern,name) {
    if j_kind(pattern)!=4 || (j_get(pattern,"footprint") && !m_eq(name,j_string(pattern,"footprint"))) {
        return cg_fail("Land pattern does not match the footprint");
    }
    let lo=pc_xy(j_get(pattern,"min"));let hi=pc_xy(j_get(pattern,"max"));
    if cg_error || load64(lo)>=load64(hi) || load64(lo+8)>=load64(hi+8) {return cg_fail("Invalid footprint body bounds");}
    let fp=pc_pattern(load64(lo),load64(lo+8),load64(hi),load64(hi+8),pc_field(pattern,"height",0,0,500000));
    let p=load64(pc_list(pattern,"pads",pc_pin_limit())+16);
    if !p {return cg_fail("A land pattern requires physical pads");}
    while p && !cg_error {
        let xy=pc_xy(j_get(p,"at"));let wh=pc_xy(j_get(p,"size"));
        let dx=pc_field(p,"drill",0,0,100000);let dy=dx;
        if j_get(p,"drillXY") {
            let drill=pc_xy(j_get(p,"drillXY"));dx=load64(drill);dy=load64(drill+8);
        }
        let shape=j_string(p,"shape");if !m_len(shape) {shape="rect";}
        if j_kind(j_get(p,"number"))!=2 {return cg_fail("Land pattern pad numbers are strings");}
        pc_land(fp,j_string(p,"number"),load64(xy),load64(xy+8),load64(wh),load64(wh+8),dx,dy,shape);
        p=load64(p+24);
    }
    return fp;
}
fn pc_pattern_two(x,y,pitch,w,h) {
    let fp=pc_pattern(-x,-y,x,y,0);
    pc_land(fp,0,-pitch,0,w,h,0,0,"rect");pc_land(fp,0,pitch,0,w,h,0,0,"rect");return fp;
}
fn pc_pattern_rows(n,x,top,pitch,w,h,d,bx,by) {
    let fp=pc_pattern(-bx,-by,bx,by,0);let i=0;let left=(n+1)/2;
    while i<n && !cg_error {
        let px=-x;let y=top-i*pitch;
        if i>=left {px=x;y=top-(n-1-i)*pitch;}
        let shape="rect";if d && i {shape="circle";}
        pc_land(fp,0,px,y,w,h,d,d,shape);i=i+1;
    }
    return fp;
}
fn pc_named_pattern(name,count) {
    if count>pc_pin_limit() {return cg_fail("Package pad budget exceeded");}
    if m_eq(name,"0603") || m_eq(name,"0603_LED") {return pc_pattern_two(1500,750,850,900,1000);}
    if m_eq(name,"0805") {return pc_pattern_two(1750,900,1000,1000,1300);}
    if m_eq(name,"1206") {return pc_pattern_two(2350,1050,1500,1200,1600);}
    if m_eq(name,"DF40HC(3.0)-100DS-0.4V") {
        let fp=pc_pattern(-11300,-1500,11300,1500,0);let i=0;
        while i<50 && !cg_error {
            pc_land(fp,0,-9800+i*400,-1540,200,700,0,0,"rect");
            pc_land(fp,0,-9800+i*400,1540,200,700,0,0,"rect");i=i+1;
        }
        return fp;
    }
    if m_eq(name,"SOT-23-6") {return pc_pattern_rows(6,1700,1400,1400,1100,650,0,1000,2000);}
    if m_eq(name,"SOIC-8") {return pc_pattern_rows(8,2900,2400,1600,1500,750,0,2000,3300);}
    if m_eq(name,"SOT-223") {
        let fp=pc_pattern(-3300,-1800,3300,1800,0);let i=0;
        while i<3 {pc_land(fp,0,(i-1)*2300,-3100,1200,1600,0,0,"rect");i=i+1;}
        pc_land(fp,0,0,3100,3400,1800,0,0,"rect");return fp;
    }
    if m_eq(name,"USB_C") || m_eq(name,"USB-C") || m_eq(name,"USB-C-16P") || m_eq(name,"USB_C_Receptacle") {
        let fp=pc_pattern(-4500,-3600,4500,3600,0);let n=count;if !n {n=8;}
        if n<4 || n>12 {return cg_fail("Provide the authored USB-C pad pattern for this pin count");}
        let i=0;while i<n {pc_land(fp,0,(2*i-n+1)*500,-2800,550,1400,0,0,"rect");i=i+1;}return fp;
    }
    if m_eq(name,"ESP32-WROOM") || m_eq(name,"ESP32-S3-WROOM-1") || m_eq(name,"ESP32-WROOM-32") {
        let n=count;if !n {n=14;}
        return pc_pattern_rows(n,9000,4000,2000,1600,1000,0,9000,12000);
    }
    let headers=0;
    if m_eq(name,"PinHeader_1x02") || m_eq(name,"Header_1x02") {headers=2;}
    if m_eq(name,"PinHeader_1x03") || m_eq(name,"Header_1x03") {headers=3;}
    if m_eq(name,"PinHeader_1x04") || m_eq(name,"Header_1x04") {headers=4;}
    let dual=m_eq(name,"PinHeader_2x02") || m_eq(name,"Header_2x02");
    if headers || dual {
        let fp=pc_pattern(-1300,-headers*1270,1300,headers*1270,0);
        if dual {headers=4;fp=pc_pattern(-2540,-2540,2540,2540,0);}
        let i=0;
        while i<headers {
            let x=0;let y=(headers-1-2*i)*1270;let shape="circle";if !i {shape="rect";}
            if dual {x=(2*(i%2)-1)*1270;y=(1-2*(i/2))*1270;}
            pc_land(fp,0,x,y,1800,1800,1000,1000,shape);i=i+1;
        }
        return fp;
    }
    let jst=0;
    if m_eq(name,"JST_PH_2") || m_eq(name,"JST-PH-2") {jst=2;}
    if m_eq(name,"JST_PH_3") || m_eq(name,"JST-PH-3") {jst=3;}
    if jst {
        let fp=pc_pattern(-(jst+1)*1000,-2200,(jst+1)*1000,2200,0);let i=0;
        while i<jst {
            let shape="circle";if !i {shape="rect";}
            pc_land(fp,0,(2*i-jst+1)*1000,0,1200,1200,750,750,shape);i=i+1;
        }
        return fp;
    }
    let dip=0;
    if m_eq(name,"DIP-8") {dip=8;}else if m_eq(name,"DIP-14") {dip=14;}else if m_eq(name,"DIP-16") {dip=16;}
    if dip {let top=(dip/2-1)*1270;return pc_pattern_rows(dip,3810,top,2540,1700,1700,800,2700,top+1270);}
    return 0;
}
fn pc_placement_geometry(component,placement) {
    let pattern=j_get(placement,"landPattern");if !pattern {pattern=j_get(component,"landPattern");}
    let name=j_string(placement,"footprint");
    if pattern {return pc_authored_pattern(pattern,name);}
    let n=cg_j_count(j_get(placement,"pad_pins"));
    if !n {n=cg_j_count(j_get(placement,"pins"));}
    let fp=pc_named_pattern(name,n);if fp || cg_error {return fp;}
    return pc_package_footprint(name);
}
