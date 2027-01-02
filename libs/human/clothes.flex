// The clothes are pattern pieces fitted directly to the measurements.
// A short sleeve ends on the upper arm. A long sleeve follows the same
// elbow as the arm, so there is no second surface clipping through it.
fn hu_length(p) {return hu_shoulder_y(p)-hu_hip_y(p)-32;}
fn hu_loose(p) {
    let style=human_get(p,HUMAN_TOP);
    if style==HUMAN_FLIGHT {return 17;}
    if style==HUMAN_OVERSHIRT {return 13;}
    if style==HUMAN_FIELD_SHIRT {return 11;}
    if style==HUMAN_UNIFORM {return 7;}
    if style==HUMAN_HOODIE {return 18;}
    if style==HUMAN_JACKET {return 13;}
    return 4;
}
fn hu_neck_r(p) {return hu_h(p)*20/1000+hu_bulk(p)*2/3;}
fn hu_neckline(p,b) {
    let r=hu_neck_r(p);let h=hu_chin(p)-hu_shoulder_y(p);
    hu_grid(b,24);
    hu_ring(b,-25,r*2,r,1);hu_ring(b,5,r*3/2,r+2,2);
    hu_ring(b,17,r+11,r+4,2);
    let j=0;
    while j<=8 {
        let t=j*125;let y=28+(h-18)*t/1000;
        let w=r+6-hu_bump(t-724,775)*7/1000;
        let q=hu_ring(b,y,w,w+2,4-hu_bump(t,395)*4/1000);let k=0;
        while k<24 {
            let at=q+k*24;let tension=hu_bump(game_min(k,24-k)*1000-1400-j*448,1490);
            store64(at+16,game_z(at)+tension*37/100+hu_bump(k,2)*hu_bump(t-627,333)/1980);
            k=k+1;
        }
        j=j+1;
    }
    hu_ring(b,h+47,r+4,r+12,9);hu_ring(b,h+86,r+6,r+9,13);
    hu_ring(b,h+95,0,0,16);
    hu_finish(b);
    if !hu_put(p,14,HUMAN_CHEST_JOINT,hu_neck_skin,1) {return 0;}
    if human_get(p,HUMAN_TOP)>=HUMAN_FLIGHT {return hu_hide(p,17);}
    let jacket=human_get(p,HUMAN_TOP)==HUMAN_JACKET;let lip=9+jacket*14;
    hu_grid(b,28);
    hu_ring(b,1,r+34,r+36,2);hu_ring(b,20,r+29,r+27,2);
    hu_ring(b,29,r+20,r+24,2);hu_ring(b,29+lip,r+17,r+21,2);
    hu_ring(b,32+lip,r+14,r+18,2);hu_ring(b,31+lip,r+6,r+10,2);
    hu_ring(b,21,r+4,r+7,2);
    hu_finish(b);
    return hu_put(p,17,HUMAN_CHEST_JOINT,hu_rib,1);
}
// v runs from the hem (0) up to the shoulder line (1000).
fn hu_width(p,v) {
    let waist=hu_waist(p);let shoulder=hu_shoulder_r(p);
    let low=game_max(hu_hip_r(p)-3,waist-5);
    if human_get(p,HUMAN_TOP)==HUMAN_UNIFORM {low=hu_hip_r(p)-10;}
    let w=waist+(low-waist)*hu_bump(v,392)/1000;
    w=w+(shoulder-waist)*hu_bump(v-870,538)/1000;
    let drape=hu_loose(p);
    if human_get(p,HUMAN_TOP)==HUMAN_UNIFORM {w=w-hu_bump(v-108,246)*15/1000;}
    return w+drape+hu_bump(v-157,155)*drape/2520;
}
fn hu_side_depth(p,v) {
    let waist=hu_depth(p);let drape=hu_loose(p);
    return waist+drape-hu_bump(v-302,324)*10/1000+hu_bump(v-680,290)*hu_muscle(p)/77000;
}
fn hu_bust(p,u,v) {
    let a=hu_bump(game_abs(u)-404,525);let c=hu_bump(v-718,277);
    return (330+human_get(p,HUMAN_CHEST)*3)*a*c/1000000;
}
fn hu_cloth_y(p,u,v) {
    return (v-1000)*hu_length(p)/10-3810*u*u/1000000*hu_bump(v-1000,232)/1000;
}
// The same height field is sampled when cutting the shirt and sewing the
// pockets, topstitching and graphic onto it. A fold never detaches a patch.
fn hu_cloth_z(p,u,v,front) {
    let edge=game_clamp(u,-1000,1000);let arc=fixed3_root(1000000-edge*edge);
    let z=hu_side_depth(p,v)*arc/10;
    if front>0 {z=z+hu_bust(p,edge,v);}
    let turn=edge*front;
    let gathers=hu_bump(v-157,212);
    let creases=fixed3_sin(turn*1130+v*310+fixed3_sin(v*372+turn*280)/16);
    let bias=game_abs(edge)-520;
    let under=hu_bump(bias,498)*hu_bump(v-647,410)/1000;
    let pressure=fixed3_cos(turn*251+front*71900+v*1940+fixed3_sin(edge*310)/8);
    let seams=fixed3_sin(turn*896-v*96+pressure/17);
    let wr=(creases*gathers/1360000+pressure*under/2270000+seams/4050);
    // Taper into the collar bone. Matching the sleeve cap's slope
    // removes the horizontal shelf across the top of a heavy garment.
    if front>0 && v>793 {
        let t=v-793;
        z=z-hu_bump(edge,711)*t*t*(hu_side_depth(p,1000)-hu_neck_r(p))*42/42849000;
    }
    return front*(z+arc*wr/1000*(14+hu_loose(p))/38);
}
fn hu_front_cloth(p,u,v) {return hu_cloth_z(p,u,v,1);}
fn hu_cloth_row(p,b,v) {
    let w=hu_width(p,v);let row=hu_row(b);if !row {return 0;}
    let i=0;let n=load64(b+8);
    while i<n {
        let a=i*360000/n;let u=fixed3_sin(a)/1000;
        let front=1;if a>90000 && a<270000 {front= -1;}
        let x=w*u/10+u*hu_bump(v-203,231)/1000*fixed3_cos(a*7+v*2300)/2200000;
        let z=hu_cloth_z(p,u,v,front);
        // Turn the facing back inside the opening, behind the skin.
        if front>0 && human_get(p,HUMAN_TOP)>HUMAN_FLIGHT && v>822 {
            let neck=hu_bump(u,381)*game_min(1000,(v-822)*9)/1000;
            z=z-neck*84/10;
        }
        en_vec(row+i*24,x,hu_cloth_y(p,u,v),z);
        i=i+1;
    }
    return 1;
}
fn hu_hem(p,b,y,w,d) {
    let row=hu_ring(b,y,w,d,0);
    if human_get(p,HUMAN_TOP)!=HUMAN_FLIGHT {return row;}
    // The flight jacket is open down the middle. Turn the ribbing
    // inside the plackets so it cannot cross the wrinkled base layer.
    let i=0;
    while i<48 {
        let q=row+i*24;
        if game_z(q)>0 {
            let u=game_abs(game_x(q))*10/w;
            store64(q+16,game_z(q)-game_clamp((337-u)*7,0,1050));
        }
        i=i+1;
    }
    return row;
}
fn hu_jacket_body(p,b) {
    let w=hu_width(p,1000);let r=hu_neck_r(p);let h=hu_length(p);let d=hu_side_depth(p,1000);
    hu_grid(b,64);hu_repeat(b,3,1550);
    hu_ring(b,-h+6,0,0,0);hu_ring(b,-h+3,hu_width(p,0)-10,hu_depth(p)-3,0);
    let i=0;while i<=40 {hu_cloth_row(p,b,i*25);i=i+1;}
    let j=0;
    while j<3 {
        let q=hu_section(b,0,490+j*860,0,hu_mix(w,r+15,229+j*229)*100,hu_mix(d,r+18,238+j*238)*100,0);
        let k=0;
        while k<64 {
            let at=q+k*24;let slope=fixed3_sin(k*5625);
            store64(at+8,game_y(at)-slope*slope/1000000*(2460-860*j)/1000000);
            if game_z(at)>0 {
                let u=game_x(at)*10/w;
                let cut=hu_bump(u,711)*(3-j)*(d-r)*116/10000;
                if human_get(p,HUMAN_TOP)>HUMAN_FLIGHT {cut=cut+hu_bump(u,382)*(3-j)*22/10;}
                store64(at+16,game_z(at)-cut);
            }
            k=k+1;
        }
        j=j+1;
    }
    let fold=(human_get(p,HUMAN_TOP)>HUMAN_FLIGHT)*48;
    hu_ring(b,31,r+15,r+18-fold,2);hu_ring(b,28,r+5,r+8-fold,2);
    hu_ring(b,9,0,0,2);hu_finish(b);
    if !hu_put(p,15,HUMAN_CHEST_JOINT,hu_top,1) {return 0;}
    if human_get(p,HUMAN_TOP)>HUMAN_FLIGHT {return hu_hide(p,16);}
    let band=38;if human_get(p,HUMAN_TOP)==HUMAN_TEE {band=12;}
    w=hu_width(p,0);d=hu_side_depth(p,0);
    hu_grid(b,48);hu_hem(p,b,-h-3,w-7,d-7);hu_hem(p,b,-h-2,w+1,d+1);
    hu_hem(p,b,-h+2,w+3,d+3);
    let rim=hu_side_depth(p,band*1000/h);
    hu_hem(p,b,-h+band,w+3,rim+3);hu_hem(p,b,-h+band+2,w,rim);hu_hem(p,b,-h+band-2,w-9,rim-9);
    hu_finish(b);
    return hu_put(p,16,HUMAN_CHEST_JOINT,hu_rib,1);
}
// Pipe seams and appliques follow the front surface as the waist or chest
// changes. Offsets and half-widths here are hundredths of a millimetre.
fn hu_piping(p,b,u0,v0,u1,v1,r,offset) {
    let j=0;hu_grid(b,6);
    while j<=10 {
        let u=hu_mix(u0,u1,j*100);let v=hu_mix(v0,v1,j*100);
        let x=hu_width(p,v)*u/10;let y=hu_length(p)*(v-1000)/10;
        let z=hu_front_cloth(p,u,v)+offset;
        hu_sweep_row(b,2,x,y,z,(u1-u0)*hu_width(p,v),(v1-v0)*hu_length(p),0,r,r);j=j+1;
    }
    return hu_finish(b);
}
fn hu_panel(p,b,cx,w,low,high) {
    let j=0;hu_grid(b,20);
    while j<=12 {
        let row=hu_row(b);let v=low+(high-low)*j/12;
        let y=hu_length(p)*(v-1000)/10;
        let i=0;
        while i<20 {
            let a=i*18000;let u=cx+w*hu_round(fixed3_sin(a),820)/1000000;
            let thickness=520+hu_bump(j-6,7)/2;
            let z=hu_front_cloth(p,u,v)+thickness*hu_round(fixed3_cos(a),880)/1000000;
            en_vec(row+24*i,hu_width(p,v)*u/10,y,z);i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_jacket(p,b) {
    if !hu_hide(p,155) || !hu_hide(p,157) || !hu_hide(p,160) {return 0;}
    let style=human_get(p,HUMAN_TOP);let j=18;
    while j<=26 {
        let visible=(j<=22 && style==HUMAN_JACKET) || (j>=23 && j<=25 && style==HUMAN_HOODIE) ||
                    (j==26 && style==HUMAN_TEE);
        if !visible && !hu_hide(p,j) {return 0;}
        j=j+1;
    }
    let radius=hu_neck_r(p);
    if style>=HUMAN_FLIGHT {return hu_shirting(p,b,style);}
    if !hu_clear(p,96,111) {return 0;}
    if style==HUMAN_JACKET {
        hu_piping(p,b,0,48,0,985,560,20);
        hu_piping(p,b,-783,120,-530,370,510,190);hu_piping(p,b,783,120,530,370,510,190);
        if !hu_put(p,18,HUMAN_CHEST_JOINT,hu_rib,1) {return 0;}
        hu_piping(p,b,0,58,0,986,176,565);
        let h=hu_length(p);
        hu_ball(b,0,-h*176/1000,hu_front_cloth(p,0,824)/100+9,5,14,4,10);
        if !hu_put(p,19,HUMAN_CHEST_JOINT,hu_metal,1) {return 0;}
        hu_panel(p,b,437,237,556,759);
        if !hu_put(p,20,HUMAN_CHEST_JOINT,hu_top,1) {return 0;}
        hu_piping(p,b,215,737,658,737,290,725);
        hu_piping(p,b,-775,110,-518,360,138,500);hu_piping(p,b,775,110,518,360,138,500);
        if !hu_put(p,21,HUMAN_CHEST_JOINT,hu_rib,1) {return 0;}
        hu_piping(p,b,328,638,409,680,360,1080);
        hu_piping(p,b,423,638,504,680,360,1080);
        return hu_put(p,22,HUMAN_CHEST_JOINT,hu_accent,1);
    }
    if style==HUMAN_HOODIE {
        hu_panel(p,b,0,620,113,385);
        if !hu_put(p,23,HUMAN_CHEST_JOINT,hu_rib,1) {return 0;}
        hu_grid(b,32);hu_ring(b,-88,0,0,-106);hu_ring(b,-64,118,62,-99);
        hu_ring(b,-20,148,101,-86);hu_ring(b,23,149,116,-60);
        hu_ring(b,61,126,108,-52);hu_ring(b,81,102,80,-62);
        hu_ring(b,71,79,72,-52);hu_ring(b,48,radius+10,radius+8,-7);
        hu_ring(b,27,radius,radius,0);hu_finish(b);
        if !hu_put(p,24,HUMAN_CHEST_JOINT,hu_top,1) {return 0;}
        let s= -1;
        while s<=1 {
            hu_piping(p,b,s*154,680+s*43,s*179,994,310,605);
            hu_curve(b,0,6,8,3,3,0,s*27,39,radius+15,s*36,23,hu_side_depth(p,1000)+15,
                s*hu_width(p,1000)*179/1000,0,hu_side_depth(p,1000)+4);
            s=s+2;
        }
        return hu_put(p,25,HUMAN_CHEST_JOINT,hu_under,1);
    }
    hu_piping(p,b,-280,653,-32,790,680,660);
    hu_piping(p,b,-32,790,210,653,680,660);
    hu_piping(p,b,41,652,185,744,580,660);
    hu_piping(p,b,185,744,325,652,580,660);
    return hu_put(p,26,HUMAN_CHEST_JOINT,hu_accent,1);
}
fn hu_torso(p,b) {return hu_neckline(p,b) && hu_jacket_body(p,b) && hu_jacket(p,b);}
fn hu_leg_top(p) {return hu_thigh(p)*36/100;}
fn hu_leg_width(p) {return hu_leg_x(p)*(84+6*(human_get(p,HUMAN_BOTTOM)>=HUMAN_CARGO))/100+hu_bulk(p)/3;}
fn hu_leg_depth(p) {return hu_depth(p)*86/100;}

// Each top-of-leg ring opens into half the waistband. The remaining six
// segments run around a shared inseam from front to back. Interpolate from
// the moving thigh to that fixed edge, with extra room behind the seat.
fn hu_yoke_side(p,b,rotation,side) {
    let m=en_rotation(b+224,game_x(rotation),game_y(rotation),game_z(rotation));
    let offset=side*hu_leg_x(p)*100;let d=hu_depth(p);
    let r=hu_leg_width(p);let depth=hu_leg_depth(p);let len=hu_leg_top(p);
    hu_grid(b,20);hu_repeat(b,-2,side);
    hu_join_axes(b,m,0);
    let j=0;while j<=6 {hu_row(b);j=j+1;}
    let i=0;
    while i<20 {
        let u=fixed3_sin(i*18000);let v=fixed3_cos(i*18000);
        let x=r*u/10000;let y= -len*100;let z=depth*v/10000+400;
        let x0=offset+en_axis(m,x,y,z);let y0=en_axis(m+8,x,y,z);let z0=en_axis(m+16,x,y,z);
        let k=(22+i*side)%20;let a=k*180000/14;
        let x2=side*(hu_hip_r(p)-5)*fixed3_sin(a)/10000;
        let y2=6300;let z2=(d-10)*fixed3_cos(a)/10000-510;
        if k>14 {
            let t=(k-14)*30000;
            x2=0;y2=6300-fixed3_sin(t)*(63+len*57/100)/10000;
            z2= -(d-10)*fixed3_cos(t)/10000-510;
        }
        let x1=offset+en_axis(m,x*112/100,y/2,z/2);
        let z1=en_axis(m+16,x/2,y/2,z*65/100)+z2*75/100-1230;
        let y1=(y2+y0)/2-480;
        if k>14 {x1=(x0+x2)/2;z1=(z0+z2)/2-500;}
        j=0;
        while j<=6 {
            let t=j*1000/6;
            en_vec(b+512+(j*20+i)*24,hu_quad(x0,x1,x2,t),hu_quad(y0,y1,y2,t),hu_quad(z0,z1,z2,t));
            j=j+1;
        }
        i=i+1;
    }
    return hu_finish(b);
}
fn hu_yoke(p,b,refresh) {
    if load64(p+120) {return 1;}
    let e=load64(p);let right=en_node(e,human_bone(p,HUMAN_RIGHT_HIP));let left=en_node(e,human_bone(p,HUMAN_LEFT_HIP));
    if !right || !left {return 0;}
    let cache=p+528;
    if !refresh && load64(hu_slot(p,27)) && en_equal(cache,right+88,24) && en_equal(cache+24,left+88,24) {return 1;}
    if !hu_yoke_side(p,b,right+88,-1) || !hu_yoke_side(p,b,left+88,1) || !hu_put(p,27,HUMAN_PELVIS,hu_trouser_top,1) {return 0;}
    en_copy(cache,right+88,24);en_copy(cache+24,left+88,24);return 1;
}

// Elbows and knees share a small flexible section. Both ends are exact
// copies of the adjoining rings, with their own rigid bone transforms.
// Only this band needs vertex updates when a joint bends.
fn hu_short(p) {
    let style=human_get(p,HUMAN_TOP);return style==HUMAN_TEE || style==HUMAN_UNIFORM;
}
fn hu_rolled(p) {
    let style=human_get(p,HUMAN_TOP);return style==HUMAN_FIELD_SHIRT || style==HUMAN_OVERSHIRT;
}
fn hu_elbow_r(p) {
    if hu_short(p) {return hu_arm_r(p)*77/100;}
    return hu_arm_r(p)*92/100+hu_loose(p);
}
fn hu_knee_r(p) {
    return hu_h(p)*26/1000+hu_bulk(p)/2+(human_get(p,HUMAN_BOTTOM)>=HUMAN_CARGO)*7;
}
fn hu_flex_span(r) {return r*5/4;}
// For an uncovered elbow, keep the arc radius beyond the inside of the
// arm even at the tightest wave. Sleeves can gather into a shorter fold.
fn hu_arm_span(p,r) {
    if hu_short(p) {return r*193/100;}
    return hu_flex_span(r);
}
fn hu_arm_role(p) {if hu_short(p) {return hu_skin;}return hu_top;}
fn hu_hinge(p,b,arm,index,slot,angle,refresh) {
    if load64(p+120) {return 1;}
    let cache=p+656+(index-5)*8;
    if !refresh && load64(cache)==angle && load64(hu_slot(p,slot)) {return 1;}
    let r=hu_knee_r(p);let length=hu_thigh(p);let role=hu_bottom;
    if arm {r=hu_elbow_r(p);length=hu_upper(p);role=hu_arm_role(p);}
    let span=hu_flex_span(r);if arm {span=hu_arm_span(p,r);}
    let j=0;hu_grid(b,20);
    hu_join_axes(b,en_rotation(b+224,angle,0,0),en_identity(b+296));
    // A circular fillet is tangent to both adjoining segments. Its signed
    // radius is span / tan(angle/2). Near zero use the straight-line limit.
    let radius=0;
    if game_abs(angle)>500 {radius=span*100*fixed3_cos(angle/2)/fixed3_sin(angle/2);}
    while j<=8 {
        let alpha=angle*(8-j)/8;let c=fixed3_cos(alpha);let s=fixed3_sin(alpha);
        let y=span*100*(j-4)/4;let depth=0;
        if j==0 {y= -span*c/10000;depth= -span*s/10000;}
        else if radius && j<8 {y=span*100-radius*s/1000000;depth=radius*(c-1000000)/1000000;}
        let fold=game_clamp((game_abs(angle)-57000)/54,0,1000)*hu_bump(j-4,5)/1000;
        let row=hu_section(b,0,0,0,r*100,r*100,0);
        let i=0;
        while i<20 {
            let at=row+i*24;
            if j && j<8 && role!=hu_skin {
                let w=hu_bump(j-4,4);
                let a=fixed3_sin(i*18000+index*32000);
                let f=fixed3_sin(j*116000+a/9+index*26600);
                let dr=w*(f/2210+game_abs(f)/4800)/1000;
                store64(at,game_x(at)+game_x(at)*dr/(r*100));
                store64(at+16,game_z(at)+game_z(at)*dr/(r*100));
            }
            let z=game_z(at);
            if j && j<8 && angle*z<0 && role!=hu_skin {z=z-z*fold/2800;}
            if j && j<8 && angle*z>0 && role==hu_skin {
                z=z+z*fold/1000*hu_bump(j-4,3)/7350;
            }
            store64(at+8,y-s*z/1000000);store64(at+16,depth+c*z/1000000);
            i=i+1;
        }
        j=j+1;
    }
    hu_finish(b);
    if !hu_put(p,slot,index,role,1) || !engine_position(load64(p),load64(hu_slot(p,slot)),0,-length,0) {return 0;}
    store64(cache,angle);return 1;
}
// Hands are authored in a 1750 mm reference pose. A separate local scale
// keeps attached tools in world units. The palm faces the thigh.
fn hu_gesture(p) {
    let action=load64(p+16);
    if action==HUMAN_JOG {return 1;}
    if action==HUMAN_WAVE {return 2;}
    return 0;
}
// Trace the same bent digits for a bare hand and for the fingers of a
// glove. The glove stops partway along each curve to leave the tips free.
fn hu_digit(b,axis,r,depth,x0,y0,z0,x1,y1,z1,x2,y2,z2,cover) {
    if !cover {return hu_curve(b,axis,10,9,r,depth,110,x0,y0,z0,x1,y1,z1,x2,y2,z2);}
    return hu_curve(b,axis,8,7,r+3,depth+3,0,x0,y0,z0,
        hu_mix(x0,x1,cover),hu_mix(y0,y1,cover),hu_mix(z0,z1,cover),
        hu_quad(x0,x1,x2,cover),hu_quad(y0,y1,y2,cover),hu_quad(z0,z1,z2,cover));
}
fn hu_digits(p,b,s,glove) {
    let open=s>0 && hu_gesture(p)==2;let fist=hu_gesture(p)==1;
    let i=0;
    while i<4 {
        let z=30-i*20;let length=79-game_abs(i-1)*6-(i==3)*11;
        let x= -s*(24+i*5);let r=9-(i==3);let end=z+2-i*2;
        let control=s*11;let reach= -82-length;
        if open {end=z+13-i*10;x= -s*(i*2+2);control=s*7;}
        if fist {
            hu_digit(b,2,r,r+1,s*4,-77,z,s*6,-129,z+1,-s*31,-119,end,glove*447);
            if !glove {hu_curve(b,2,10,6,r,r+1,103,-s*31,-119,end,-s*53,-114,end,-s*31,-79,end);}
            x= -s*31;reach= -79;
        }else {hu_digit(b,2,r,r+1,s*4,-77,z,control,-129,(end+z)/2,x,reach,end,glove*(350-i*15));}
        if !glove {
            hu_ball(b,x,reach,end,r-1,r,r-1,8);
            hu_ball(b,s*10,-82,z,r+1,13,r,8);
        }
        i=i+1;
    }
    let thumb= -s*(36-21*open+16*fist);let z=47+31*open-31*fist;
    hu_digit(b,0,12,13,-s*10,-38,31,-s*23,-59,56,thumb,-99+10*open,z,glove*663);
    if !glove {hu_ball(b,thumb,-99+10*open,z,10,11,10,8);}
    return 1;
}
fn hu_hand(p,b,index,slot,s) {
    hu_grid(b,16);hu_ring(b,-102,0,0,0);hu_ring(b,-93,14,30,1);
    hu_ring(b,-83,20,40,2);hu_ring(b,-70,22,42,2);hu_ring(b,-55,23,43,3);
    hu_ring(b,-38,24,41,3);hu_ring(b,-21,23,37,2);hu_ring(b,-8,24,34,0);
    hu_ring(b,0,25,33,0);hu_ring(b,11,26,32,0);hu_ring(b,28,24,29,0);
    hu_ring(b,38,0,0,0);hu_finish(b);
    hu_ball(b,-s*11,-46,27,16,27,17,12);
    hu_digits(p,b,s,0);
    if !hu_put(p,slot,index+2,hu_skin,0) {return 0;}
    return engine_scale(load64(p),load64(hu_slot(p,slot)),hu_hand_scale(p));
}

// The ankle pivot is 75 mm above the floor in the reference shoe.
fn hu_shoe_row(b,y,rx,rz,z,slope) {
    let row=hu_section(b,0,100*y,100*z,100*rx,100*rz,780);
    let i=0;
    while i<24 {
        let q=row+i*24;let t=fixed3_cos(i*15000);
        store64(q,game_x(q)*(10000000+t)/10000000);
        store64(q+8,game_y(q)-slope*t/10000);i=i+1;
    }
}
// Eyelets sit at equal intervals along the tongue, from the sloping
// instep to the upright ankle. Lace both directions between adjacent rows.
fn hu_lace_y(i) {return -18+11*i;}
fn hu_lace_z(i) {
    if i<3 {return 144-21*i;}
    return 93-(i-3)*4;
}
fn hu_tongue(b,rows) {
    hu_grid(b,16);let i=0;
    while i<rows {
        let y=hu_lace_y(i);let z=hu_lace_z(i);
        hu_sweep_row(b,0,0,y*100,z*100-745,0,2200,100*(hu_lace_z(i+1)-hu_lace_z(i-1)),3630,920);
        i=i+1;
    }
    hu_finish(b);
    let s= -1;
    while s<=1 {
        hu_grid(b,12);i=0;
        while i<rows {
            hu_sweep_row(b,0,s*3170,hu_lace_y(i)*100,hu_lace_z(i)*100-1000,0,2200,
                100*(hu_lace_z(i+1)-hu_lace_z(i-1)),860,1100);
            i=i+1;
        }
        hu_finish(b);
        hu_curve(b,0,8,7,3,7,210,s*45,7,73,s*54,-13,28,s*53,-42,7);
        s=s+2;
    }
    return 1;
}
fn hu_footwear(p,b,index,slot) {
    let boot=human_get(p,HUMAN_SHOES)==HUMAN_BOOTS;
    let high=human_get(p,HUMAN_SHOES)==HUMAN_HIGH_TOPS;
    let rise=67*boot+54*high;
    hu_grid(b,24);hu_shoe_row(b,-75,0,0,61,0);hu_shoe_row(b,-75,48,127,61,0);
    hu_shoe_row(b,-71,55,137,61,-3);hu_shoe_row(b,-57,58,139,61,-4);
    hu_shoe_row(b,-52,56,138,61,-4);hu_shoe_row(b,-51,49,131,61,-4);
    hu_shoe_row(b,-58,0,0,61,0);hu_finish(b);
    if !hu_put(p,slot,index,hu_sole,0) {return 0;}
    hu_grid(b,24);
    hu_shoe_row(b,-58,55,136,61,-4);hu_shoe_row(b,-40,55,136,61,-2);
    hu_shoe_row(b,-23,54,130,57,4);hu_shoe_row(b,-7,51,110,39,14);
    hu_shoe_row(b,13,49,85,13,11);hu_shoe_row(b,19+rise*63/100,49,72,5,7);
    hu_shoe_row(b,28+rise,47,64,2,7);
    hu_shoe_row(b,31+rise,41,57,0,6);hu_shoe_row(b,23+rise,37,48,0,3);
    hu_shoe_row(b,6,0,0,0,0);hu_finish(b);
    let i=0;let rows=4+(boot+high)*4;
    hu_tongue(b,rows);
    hu_grid(b,24);hu_shoe_row(b,10+rise,50,68,0,7);hu_shoe_row(b,26+rise,50,65,0,7);
    hu_shoe_row(b,29+rise,45,59,0,7);hu_finish(b);
    if !hu_put(p,slot+1,index,hu_shoe,0) {return 0;}
    while i<rows-1 {
        let z=hu_lace_z(i);let y=hu_lace_y(i);let next=hu_lace_z(i+1);
        hu_curve(b,2,8,8,3,3,0,-31,y,z,0,y+10,(z+next)/2+11,31,y+11,next);
        hu_curve(b,2,8,8,3,3,0,31,y,z,0,y+14,(z+next)/2+17,-31,y+11,next);
        i=i+1;
    }
    hu_curve(b,2,8,7,3,3,0,-31,-18,144,0,-9,152,31,-18,144);
    if high {
        hu_grid(b,24);hu_shoe_row(b,-54,54,67,135,0);hu_shoe_row(b,-41,56,66,136,-3);
        hu_shoe_row(b,-28,53,68,132,5);hu_shoe_row(b,-18,42,57,127,8);
        hu_shoe_row(b,-12,0,0,111,0);hu_finish(b);
    }
    if !hu_put(p,slot+2,index,hu_laces,0) {return 0;}
    let s= -1;
    while s<=1 {
        i=0;
        while i<rows {
            hu_ball(b,s*31,hu_lace_y(i),hu_lace_z(i),5,5,3,8);i=i+1;
        }
        s=s+2;
    }
    let dye=hu_zip;if !boot && !high {dye=hu_accent;}
    if !hu_put(p,slot+3,index,dye,0) {return 0;}
    if boot {
        i=0;
        while i<8 {
            let w=53;if i==7 || i==0 {w=44;}
            hu_case(b,0,-67,-56+i*33,w,8,12,0,0);i=i+1;
        }
        hu_grid(b,24);hu_shoe_row(b,-62,56,138,61,-4);hu_shoe_row(b,-54,58,140,61,-4);
        hu_shoe_row(b,-42,55,138,61,-4);hu_shoe_row(b,-39,52,135,61,-4);hu_finish(b);
        if !hu_put(p,slot+8,index,hu_leather,0) ||
           !engine_scale(load64(p),load64(hu_slot(p,slot+8)),hu_ankle(p)*1000/75) {return 0;}
    }else if !hu_hide(p,slot+8) {return 0;}
    i=0;
    while i<4 {
        if !engine_scale(load64(p),load64(hu_slot(p,slot+i)),hu_ankle(p)*1000/75) {return 0;}
        i=i+1;
    }
    return 1;
}
fn hu_clothe(p,b,bits) {
    let body=bits&255;let upper=body || (bits&(1<<HUMAN_TOP));
    let lower=body || (bits&(1<<HUMAN_BOTTOM)) || (bits&(1<<HUMAN_SHOES));
    if upper && !hu_torso(p,b) {return 0;}
    let s= -1;let index=5;let slot=32;
    while s<=1 {
        if upper && !hu_arm(p,b,index,slot) {return 0;}
        if body && !hu_hand(p,b,index,slot+5,s) {return 0;}
        if lower && !hu_leg(p,b,index+3,slot+8,s) {return 0;}
        if (body || bits&(1<<HUMAN_SHOES)) && !hu_footwear(p,b,index+5,slot+16) {return 0;}
        s=s+2;index=index+6;slot=slot+32;
    }
    return 1;
}
