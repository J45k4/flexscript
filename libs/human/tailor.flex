// Tailoring space is common to the front, back, closures and outer
// layers. Horizontal fractions run from -1000 to +1000 across the torso,
// vertical fractions from 0 at the hem to 1000 on the shoulder line.
// Thickness and stand-off use hundredths of a millimetre.
fn hu_layer(j,depth,thick) {
    if j>=16 {return depth-thick;}
    return depth+thick*(840+hu_bump(j*2-15,15)/6)/1000;
}
fn hu_patch_row(p,b,front,across,v,x,w,d,thick) {
    let r=hu_row(b);let i=0;
    while i<32 {
        let j=i;if i>=16 {j=31-i;}
        let u=x+across*w*(j*2-15)/15;
        let lift=hu_layer(i,d,thick);
        en_vec(r+24*i,hu_width(p,v)*u/10,hu_cloth_y(p,u,v),hu_cloth_z(p,u,v,front)+front*lift);
        i=i+1;
    }
}
fn hu_patch(p,b,front,lo,hi,x0,x1,w0,w1,d,thick) {
    hu_grid(b,32);
    let rows=14;if hi-lo>700 {rows=32;}
    let row=0;
    while row<=rows {
        hu_patch_row(p,b,front,front,lo+(hi-lo)*row/rows,x0+(x1-x0)*row/rows,w0+(w1-w0)*row/rows,d,thick);
        row=row+1;
    }
    return hu_finish(b);
}
fn hu_trim(p,b,front,u0,v0,u1,v1,r,offset) {
    let j=0;hu_grid(b,6);
    while j<=16 {
        let u=u0+(u1-u0)*j/16;let v=v0+(v1-v0)*j/16;
        let x=hu_width(p,v)*u/10;let y=hu_cloth_y(p,u,v);let z=hu_cloth_z(p,u,v,front)+front*offset;
        hu_sweep_row(b,2,x,y,z,(u1-u0)*hu_width(p,v),(v1-v0)*hu_length(p),0,r,r);j=j+1;
    }
    return hu_finish(b);
}
fn hu_snap(p,b,u,v,depth,r) {
    return hu_oval(b,hu_width(p,v)*u/10,hu_cloth_y(p,u,v),hu_front_cloth(p,u,v)+depth,r,r,248,10);
}
// A folded collar starts at the back of the neck. Both edges are swept
// to the front of the shirt, leaving a V for the exposed neckline.
fn hu_collar(p,b,flight) {
    let r=hu_neck_r(p);let d=hu_side_depth(p,997);
    hu_grid(b,64);let j=0;
    while j<=10 {
        let row=hu_row(b);let i=0;
        while i<64 {
            let outer=i<32;let k=i;if !outer {k=63-i;}
            let a=37100+k*285800/31;let u=fixed3_sin(a);let v=fixed3_cos(a);
            let f=hu_bump(game_min(k,31-k),6);let t=game_min(j,7)*1000/7;
            // Fold both walls over the upper rim. Meet on the centre
            // line even at the open tips, where the band bends forward.
            let roll=game_max(0,j-7)*30000;
            let wall=500+(2*outer-1)*fixed3_cos(roll)/2000;
            let w=hu_mix(3940,1460,t);
            if flight {w=hu_mix(2860,1060,t);}
            w=w-850+wall*850/1000;
            let x=(r*100+w)*u/1000000;let z=(r*100+w+410)*v/1000000+240;
            let y=hu_mix(1010,6160,t)-f*(5220-3*t)/1000+fixed3_sin(roll)*391/1000000;
            if flight {
                y=y-230-f*1150/1000;
                z=hu_mix(z,hu_mix(d*94+1510,r*100+1970,t)+wall*532/1000,f);
            }else {z=hu_mix(z,hu_mix(d*90+840,r*100+1060,t)+wall*524/1000,f);}
            en_vec(row+24*i,x,y,z);i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
// The open shirt exposes a dipped ribbed neckline. The base layer, welt
// and skin all sample the same edge, even when the shoulders are resized.
fn hu_scoop(u) {return 792+u*u*61/1000000;}
fn hu_base_layer(p,b,low,high) {
    hu_grid(b,32);
    let j=0;
    while j<=14 {
        let row=hu_row(b);let k=0;
        while k<32 {
            let outer=k<16;let i=k;if !outer {i=31-k;}
            let u=(i*2-15)*1000/15;let v=hu_scoop(u)*j/14;
            let x=hu_mix(low,high,v*1000/834)*u/1000;
            let lift=65+outer*820;
            en_vec(row+24*k,hu_width(p,v)*x/10,hu_cloth_y(p,x,v),hu_front_cloth(p,x,v)+lift);
            k=k+1;
        }
        j=j+1;
    }
    hu_finish(b);
    hu_grid(b,10);j= -16;
    while j<=16 {
        let u=j*1000/16;let v=hu_scoop(u);let x=hu_mix(low,high,v*1000/834)*u/1000;
        hu_sweep_row(b,2,hu_width(p,v)*x/10,hu_cloth_y(p,x,v),hu_front_cloth(p,x,v)+1030,
            hu_width(p,v)*high/10,hu_length(p)*122*u/10000,0,510,260);
        j=j+1;
    }
    hu_finish(b);
    return hu_put(p,160,HUMAN_CHEST_JOINT,hu_under,1);
}
fn hu_throat(p,point,open,u,t) {
    let r=hu_neck_r(p);let width=hu_quad(2,109,r-2,t);
    let y0= -hu_length(p)*146/10;let z0=hu_side_depth(p,1000)*100+1753;
    if open {
        let v=hu_scoop(u);let edge=hu_mix(389,261,v*1000/834);
        width=hu_quad(hu_width(p,v)*edge/1000,86,r-2,t);
        y0=hu_cloth_y(p,u*edge/1000,v)-160;
        z0=hu_front_cloth(p,u*edge/1000,v)+870;
    }
    let round=fixed3_root(1000000-u*u*98/100);
    let edge=(1000-round)*hu_mix(14*(1-open),r,t)/10;
    let valley=hu_bump(u,480)*hu_bump(t-590,220)/2160;
    let hollow=hu_bump(game_abs(u)-487,681)*hu_bump(t-458-u*u/7600,94)/2630;
    // Ease into the circular neck at a shallow angle. Keep the centre
    // and both sides of the collar opening on the same rising curve.
    let z=hu_profile(t,0,1000,z0,(r+4)*100,-3,-1);
    return en_vec(point,width*u/10,hu_mix(y0,6410,t),z-edge-valley+hollow);
}
fn hu_neck_opening(p,b,open) {
    hu_grid(b,40);let j=0;
    while j<=20 {
        let row=hu_row(b);let t=j*50;
        let i=0;
        while i<40 {
            let outer=i<20;let k=i;if !outer {k=39-i;}
            let u=(k*2-19)*1000/19;
            let q=hu_throat(p,row+24*i,open,u,t);
            if !outer {
                // The inside of the neckline disappears into the round
                // neck. A constant thickness would stick out behind it.
                let join=hu_bump(t-1000,436);
                store64(q,game_x(q)*(1000-join*2/3)/1000);
                store64(q+16,hu_mix(game_z(q)-5880,0,join));
            }
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
// The front follows the chest. The last quarter turn on either side
// rests under the collar and closes at the nape.
fn hu_chain_point(p,at,j) {
    let u=game_clamp(j*1000/24,-1000,1000);let t=195+game_abs(u)*52/100+u*u/5200;
    hu_throat(p,at,1,u,t);
    let a=game_max(0,game_abs(j)-24)*7500;let s=fixed3_sin(a);
    return en_vec(at,game_x(at)*fixed3_cos(a)/1000000,game_y(at)+s/2050,
        hu_mix(game_z(at)+165,-(hu_neck_r(p)+5)*100,s/1000));
}
fn hu_pendant(p,b) {
    if !human_get(p,HUMAN_JEWELLERY) || human_get(p,HUMAN_TOP)!=HUMAN_OVERSHIRT {return hu_hide(p,161);}
    let j= -36;let at=b+368;
    hu_grid(b,6);
    while j<=36 {
        hu_chain_point(p,at,j);
        let prev=hu_chain_point(p,b+392,(j+107)%72-36);
        let next=hu_chain_point(p,b+416,(j+37)%72-36);
        hu_sweep_row(b,1,game_x(at),game_y(at),game_z(at),
            game_x(next)-game_x(prev),game_y(next)-game_y(prev),game_z(next)-game_z(prev),116,131);
        j=j+1;
    }
    hu_finish(b);
    hu_throat(p,at,1,0,195);
    hu_oval(b,0,game_y(at)-536,game_z(at)+374,512,670,201,14);
    return hu_put(p,161,HUMAN_CHEST_JOINT,hu_metal,1);
}
fn hu_lapel_point(p,q,side,t,f,inside) {
    let u=side*hu_mix(436,hu_mix(106,574,f),t);
    let v=hu_mix(804,1000,t);
    let x=hu_width(p,v)*u/10;
    let y=hu_cloth_y(p,u,v);let z=hu_front_cloth(p,u,v)+2240;
    let tip=hu_bump(t-1000,486);
    y=y+tip*hu_mix(1010,2120,f)/1000;
    x=x+side*tip*hu_mix(2210,-1130,f)/1000;
    z=z-tip*hu_mix(1380,3610,f)/1000-inside*1390;
    return en_vec(q,x,y,z);
}
fn hu_lapel(p,b,side) {
    hu_grid(b,28);let j=0;
    while j<=13 {
        let t=j*1000/13;let row=hu_row(b);let k=0;
        while k<28 {
            let front=k<14;let i=k;if !front {i=27-k;}
            let f=i*1000/13;if side<0 {f=1000-f;}
            hu_lapel_point(p,row+24*k,side,t,f,1-front);k=k+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_lapel_edge(p,b,side,f) {
    hu_grid(b,6);let j=0;
    while j<=13 {
        let t=j*1000/13;
        let a=hu_lapel_point(p,b+224,side,t,f,0);
        let c=hu_lapel_point(p,b+248,side,game_max(0,t-41),f,0);
        let d=hu_lapel_point(p,b+272,side,game_min(1000,t+41),f,0);
        hu_sweep_row(b,2,game_x(a),game_y(a),game_z(a)+39,game_x(d)-game_x(c),
            game_y(d)-game_y(c),game_z(d)-game_z(c),86,79);j=j+1;
    }
    return hu_finish(b);
}
fn hu_chest_pockets(p,b,slot) {
    let s= -1;
    while s<=1 {
        hu_patch(p,b,1,478,757,s*476,s*476,255,269,270,855);
        s=s+2;
    }
    if !hu_put(p,slot,HUMAN_CHEST_JOINT,hu_top,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_patch(p,b,1,686,773,s*476,s*476,258,274,1230,352);
        hu_trim(p,b,1,s*235,478,s*717,478,163,965);
        hu_trim(p,b,1,s*231,480,s*215,682,153,1130);
        hu_trim(p,b,1,s*711,480,s*737,682,160,1030);
        s=s+2;
    }
    if !hu_put(p,slot+1,HUMAN_CHEST_JOINT,hu_rib,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_trim(p,b,1,s*222,702,s*732,702,104,1610);
        hu_trim(p,b,1,s*234,493,s*715,493,91,1170);
        hu_trim(p,b,1,s*261,502,s*246,679,92,1180);
        s=s+2;
    }
    if !hu_put(p,slot+2,HUMAN_CHEST_JOINT,hu_top_edge,1) {return 0;}
    hu_snap(p,b,-481,728,1690,594);hu_snap(p,b,481,728,1690,594);
    return hu_put(p,slot+3,HUMAN_CHEST_JOINT,hu_buckle,1);
}
fn hu_flight_trim(p,b) {
    let s= -1;
    while s<=1 {
        hu_trim(p,b,1,s*485,992,s*913,779,391,392);
        hu_trim(p,b,-1,s*451,992,s*913,779,391,392);
        let x=s*hu_width(p,992)*485/1000;let v=hu_cloth_y(p,485,992)/100;
        let z=hu_front_cloth(p,s*485,992)/100+4;
        let back=hu_cloth_z(p,s*451,992,-1)/100-4;
        let top=hu_shoulder_top(p,x*100)/100+3;
        hu_curve(b,0,8,14,4,4,0,x,v,z,x,top*2-v,0,s*hu_width(p,992)*451/1000,v,back);
        hu_ball(b,x,v,z,4,5,4,8);hu_ball(b,s*hu_width(p,992)*451/1000,v,back,4,5,4,8);
        s=s+2;
    }
    if !hu_put(p,105,HUMAN_CHEST_JOINT,hu_accent,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_patch(p,b,1,95,381,s*754,s*563,52,47,334,630);
        s=s+2;
    }
    if !hu_put(p,106,HUMAN_CHEST_JOINT,hu_rib,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_trim(p,b,1,s*748,102,s*563,367,227,1042);
        hu_trim(p,b,1,s*707,100,s*520,365,110,934);
        hu_snap(p,b,s*586,336,1230,425);
        s=s+2;
    }
    return hu_put(p,107,HUMAN_CHEST_JOINT,hu_zip,1);
}
// Fit the shoulder tab and its button to the sloping seam of the shirt.
// Each runs from beside the collar to the sleeve, even on narrow builds.
fn hu_tab_span(p,t) {
    return hu_mix((hu_neck_r(p)+29)*100,hu_width(p,1000)*100+460,t);
}
fn hu_shoulder_tab(p,b,s) {
    hu_grid(b,20);let j=0;
    while j<=20 {
        let t=j*50;if s<0 {t=1000-t;}
        let x=hu_tab_span(p,t);let y=hu_shoulder_top(p,x);
        let round=1000-hu_bump(t,215)*71/100-hu_bump(1000-t,96)/3;
        let row=hu_row(b);let i=0;
        while i<20 {
            let a=i*18000;let f=hu_round(fixed3_cos(a),854);
            let z=1210+f*round*2330/1000000000;
            let drop=z*z/47000;
            let h=y+186-drop-hu_round(fixed3_sin(a),854)*525/1000000;
            if !j || j==20 {h=y;z=1210;}
            en_vec(row+24*i,s*x,h,z);i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_tab_button(p,b,s) {
    let x=hu_tab_span(p,173);
    hu_grid(b,14);let j=0;
    while j<=8 {
        let a=j*22500-90000;let r=635*fixed3_cos(a)/1000000;
        let row=hu_section(b,s*x,785+fixed3_sin(a)*363/1000000,1210,r,r,0);let i=0;
        while i<14 {
            let q=row+i*24;store64(q+8,game_y(q)+hu_shoulder_top(p,game_x(q)));i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
// The inner shirt turns back towards the neck above the zip. Its top
// edge follows the curve of the collar instead of bridging the opening.
fn hu_flight_neck(p,b) {
    let r=hu_neck_r(p);let d=hu_front_cloth(p,0,1000);
    hu_grid(b,40);let j=0;
    while j<=10 {
        let row=hu_row(b);let i=0;let t=j*100;
        while i<40 {
            let k=i;if i>=20 {k=39-i;}
            let u=(k*2-19)*1000/19;
            let x=hu_mix(hu_width(p,1000)*96/10,(r+6)*69,t)*u/1000;
            let y=hu_mix(-760,1590+u*u/2270,t);
            let z=hu_mix(d+948,d+12,t)-u*u*(170+t/4)/1000000;
            z=z+hu_bump(t-871,151)/6-901*(i>=20);
            if j==10 {z=z-250;}
            en_vec(row+24*i,x,y,z);i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_shirting(p,b,style) {
    if !hu_clear(p,96,111) {return 0;}
    let flight=style==HUMAN_FLIGHT;let open=style==HUMAN_OVERSHIRT;
    let uniform=style==HUMAN_UNIFORM;
    let low=57;let high=69;
    if flight {low=198;high=86;}
    if open {low=389;high=261;}
    // The full-length underlayer is fitted beneath raised plackets. Its
    // opening widens at the waist. Buttoned shirts use a narrow fly.
    let dye=hu_rib;let end=855;
    if flight {end=1000;dye=hu_under;}
    if open {
        if !hu_base_layer(p,b,low,high) {return 0;}
        end=845;
    }else {
        hu_patch(p,b,1,0,end,0,0,low,high,390,315);
        if !hu_put(p,96,HUMAN_CHEST_JOINT,dye,1) {return 0;}
    }
    let s= -1;
    while s<=1 {
        hu_patch(p,b,1,0,end,s*(low+19),s*(high+19),42,42,683,427);
        s=s+2;
    }
    if !hu_put(p,97,HUMAN_CHEST_JOINT,hu_top,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_trim(p,b,1,s*low,6,s*high,end,164+flight*118,1070);
        hu_trim(p,b,1,s*(low+52),11,s*(high+52),end-6,103,1030);s=s+2;
    }
    dye=hu_top_edge;if flight {dye=hu_zip;}
    if !hu_put(p,98,HUMAN_CHEST_JOINT,dye,1) {return 0;}
    if !flight {
        hu_neck_opening(p,b,open);
        if !hu_put(p,99,HUMAN_CHEST_JOINT,hu_neck_skin,1) {return 0;}
        let j=0;
        while j<6 {
            let u=0;if open {u= -hu_mix(low+24,high+24,55+j*141);}
            hu_snap(p,b,u,55+j*141,1170,658);
            j=j+1;
        }
        dye=hu_buckle;if open {dye=hu_metal;}
        if !hu_put(p,100,HUMAN_CHEST_JOINT,dye,1) {return 0;}
        s= -1;
        while s<=1 {
            hu_lapel(p,b,s);s=s+2;
        }
        if !hu_put(p,101,HUMAN_CHEST_JOINT,hu_top,1) {return 0;}
        s= -1;
        while s<=1 {
            hu_lapel_edge(p,b,s,60);hu_lapel_edge(p,b,s,940);s=s+2;
        }
        if !hu_put(p,102,HUMAN_CHEST_JOINT,hu_top_edge,1) {return 0;}
    }
    hu_collar(p,b,flight);
    if !hu_put(p,103,HUMAN_CHEST_JOINT,hu_rib,1) {return 0;}
    if flight {
        hu_flight_neck(p,b);
        if !hu_put(p,157,HUMAN_CHEST_JOINT,hu_under,1) {return 0;}
        return hu_flight_trim(p,b);
    }
    if uniform {
        hu_shoulder_tab(p,b,-1);hu_shoulder_tab(p,b,1);
        if !hu_put(p,104,HUMAN_CHEST_JOINT,hu_rib,1) {return 0;}
        hu_tab_button(p,b,-1);hu_tab_button(p,b,1);
        if !hu_put(p,155,HUMAN_CHEST_JOINT,hu_buckle,1) {return 0;}
    }
    return hu_chest_pockets(p,b,108);
}

// Silk-screen ink is a thin mesh on the actual back panel. Sampling
// each stripe independently leaves visible lines of cloth in the sun.
fn hu_sun_band(p,b,lo,hi) {
    hu_grid(b,48);let j=0;
    while j<=7 {
        let v=lo+(hi-lo)*j/7;
        let f=(v-548)*1000/246;let w=game_max(33,570*fixed3_root(1000000-f*f)/1000);
        let row=hu_row(b);let i=0;
        while i<48 {
            let k=i;if i>=24 {k=47-i;}
            let u=w*(23-2*k)/23;
            let z=hu_cloth_z(p,u,v,-1)-468+522*(i>=24);
            en_vec(row+24*i,hu_width(p,v)*u/10,hu_cloth_y(p,u,v),z);
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_wave(p,b,start,span,v0,bend,phase,slope) {
    hu_grid(b,6);let j=0;
    while j<=36 {
        let u=start+span*j/36;
        let v=v0+bend*fixed3_sin(j*11300+phase)/1000000+slope*j/36;
        let r=hu_row(b);let i=0;
        while i<6 {
            let lip=(242+fixed3_sin(j*5000)/2430)*fixed3_sin(i*60000)/1000000;
            let y=hu_cloth_y(p,u,v)+lip;
            let z=hu_cloth_z(p,u,v,-1)-409-fixed3_cos(i*60000)/3950;
            en_vec(r+24*i,hu_width(p,v)*u/10,y,z);i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_back_print(p,b) {
    let print=human_get(p,HUMAN_PRINT);
    if !hu_clear(p,112,117) {return 0;}
    if !print {return 1;}
    if print==HUMAN_SUNSET {
        hu_sun_band(p,b,727,793);
        if !hu_put(p,112,HUMAN_CHEST_JOINT,hu_apricot,1) {return 0;}
        hu_sun_band(p,b,679,720);
        if !hu_put(p,113,HUMAN_CHEST_JOINT,hu_orange,1) {return 0;}
        hu_sun_band(p,b,635,668);
        if !hu_put(p,114,HUMAN_CHEST_JOINT,hu_red,1) {return 0;}
        hu_sun_band(p,b,593,621);hu_sun_band(p,b,552,576);
        if !hu_put(p,115,HUMAN_CHEST_JOINT,hu_scarlet,1) {return 0;}
    }
    hu_wave(p,b,-747,422,503,15,227000,24);
    hu_wave(p,b,-457,573,509,18,262000,1);
    hu_wave(p,b,35,673,519,18,284000,-23);
    hu_wave(p,b,-759,593,448,21,155000,24);
    hu_wave(p,b,-167,680,459,17,298000,9);
    hu_wave(p,b,415,356,447,9,180000,-10);
    hu_wave(p,b,-633,682,403,19,161000,22);
    hu_wave(p,b,-84,705,414,21,208000,1);
    return hu_put(p,116,HUMAN_CHEST_JOINT,hu_foam,1);
}
