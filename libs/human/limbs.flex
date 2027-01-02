// The gathered cloth at knees, waist and cuffs lies on the bone that
// carries the panel. Displacement falls to zero at the bend-strip seams.
fn hu_fold(b,ring,j,seed,mm) {
    if !mm || !ring {return 1;}
    let i=0;let n=load64(b+8);
    while i<n {
        let q=ring+24*i;let a=i*360000/n;
        let slant=fixed3_sin((a+seed*49030+j*6100)%360000);
        let pinch=fixed3_cos((a*3+seed*43210-j*6800)%360000);
        let radial=fixed3_cos((a*7+j*23000+seed*17000)%360000);
        let crease=fixed3_sin((j*87700+slant/9+pinch/27+seed*26200)%360000);
        let displacement=mm*(crease*59/100+radial/4+game_abs(crease)/7+pinch/4)/10000;
        store64(q,game_x(q)+fixed3_sin(a)*displacement/1000000);
        store64(q+16,game_z(q)+fixed3_cos(a)*displacement/1000000);
        store64(q+8,game_y(q)+mm*(slant+pinch/3)/23700);
        i=i+1;
    }
    return 1;
}
// Rounded hard and soft goods. A closed bevelled panel with its own local
// axes is useful for zips, pocket flaps, webbing, soles and buckles.
fn hu_case(b,x,y,z,w,h,d,yaw,roll) {
    let m=en_rotation(b+376,0,yaw,roll);
    hu_grid(b,16);let j=0;
    while j<=7 {
        let radius=1000;let rise=h-4;
        if j==0 || j==7 {radius=0;rise=h;}
        if j==1 || j==6 {radius=864;rise=h;}
        if j==2 || j==5 {radius=966;rise=h-1;}
        if j<4 {rise= -rise;}
        let row=hu_section(b,0,rise*100,0,w*radius/10,d*radius/10,996);
        let i=0;
        while i<16 {
            let at=row+i*24;let u=game_x(at);let v=game_y(at);let f=game_z(at);
            en_vec(at,x*100+en_axis(m,u,v,f),y*100+en_axis(m+8,u,v,f),z*100+en_axis(m+16,u,v,f));
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_arm(p,b,index,slot) {
    let tee=hu_short(p);let rolled=hu_rolled(p);
    let drop=hu_socket_drop(p)-24;
    let r=hu_elbow_r(p);let extent=hu_arm_span(p,r);let length=hu_upper(p);
    let skin=hu_arm_r(p);let sleeve=skin+hu_loose(p);
    let wrist=hu_hand_scale(p)*25/1000;
    let end=length-extent;let side=1;if index==HUMAN_LEFT_SHOULDER {side= -1;}
    let flight=human_get(p,HUMAN_TOP)==HUMAN_FLIGHT;
    if tee {
        end=length*59/100;
        hu_grid(b,20);hu_join_axes(b,en_identity(b+296),0);
        hu_ring(b,-length+extent,r,r,0);hu_ring(b,-length+extent+9,r,r,0);
        hu_ring(b,-game_min(length*68/100,length-extent-15),skin-4,skin+1,3);
        hu_ring(b,game_max(-length*57/100,-length+extent+22),skin,skin+3,2);
        hu_ring(b,game_max(-length*34/100,-length+extent+31),skin-8,skin-6,0);
        hu_ring(b,game_max(-length*24/100,-length+extent+41),0,0,0);hu_finish(b);
        if !hu_put(p,slot,index,hu_skin,1) {return 0;}
    }else if !hu_hide(p,slot) {return 0;}
    hu_grid(b,20);if !tee {hu_join_axes(b,en_identity(b+296),0);}
    let j=0;
    while j<=17 {
        let t=j*1000/17;
        let rad=hu_mix(r,sleeve+1,t)+hu_bump(t-414,439)*(6+flight*4)/1000;
        if tee {rad=sleeve+7-t/135;}
        let y=hu_mix(-end,-79+drop,t);
        let f=hu_bump(t-197,533)*(7+2*flight-4*tee)/1000;
        if j==0 && !tee {f=0;}
        let ring=hu_ring(b,y,rad,rad+hu_mix(0,14,t),0);
        hu_fold(b,ring,j,index,f);
        j=j+1;
    }
    // A diagonal shoulder seam continues underneath the torso cap.
    j=0;
    while j<8 {
        let angle=j*11250;
        let wide=fixed3_cos(angle);let rise=fixed3_sin(angle);
        let center=side*sleeve*(1000000-wide)/10900;
        let ring=hu_section(b,center,drop*100-7300+rise*83/10000,0,sleeve*wide/10000,(sleeve+14)*wide/10000,0);
        let i=0;
        while i<20 {
            let q=ring+i*24;
            store64(q+8,game_y(q)+side*fixed3_sin(i*18000)*wide/1000000*rise/614000000);
            i=i+1;
        }
        j=j+1;
    }
    hu_section(b,side*sleeve*92,drop*100+1030,0,0,0,0);hu_finish(b);
    if !hu_put(p,slot+1,index,hu_top,1) {return 0;}
    if tee {
        hu_grid(b,20);
        hu_ring(b,-end-6,skin-5,skin-2,0);hu_ring(b,-end-6,sleeve+9,sleeve+10,0);
        hu_ring(b,-end-4,sleeve+10,sleeve+11,0);hu_ring(b,-end+12,sleeve+10,sleeve+11,0);
        hu_ring(b,-end+14,sleeve+6,sleeve+7,0);hu_finish(b);
        if !hu_put(p,slot+2,index,hu_rib,1) {return 0;}
    }else if !hu_hide(p,slot+2) {return 0;}
    length=hu_fore(p);
    let bare=tee || rolled;let cuff=wrist+hu_loose(p)+3;let y0= -length+38;
    if bare {y0= -length+10;cuff=wrist;}
    if flight {y0= -length+82;}
    hu_grid(b,20);hu_join_axes(b,0,en_identity(b+296));
    hu_ring(b,y0-9,cuff-4,cuff-2,0);
    j=0;
    while j<=20 {
        let t=50*j;let start=cuff+3;let rise=hu_bump(t-730,380)*7/1000;
        if rolled {rise=hu_bump(t-752,499)*6/1000;}
        let rad=hu_mix(start,r,t)+rise;
        if rolled && t<845 {rad=hu_mix(start,skin-6,t)+rise;}
        if j==20 {rad=r;}
        let depth=rad+hu_bump(t-435,560)*5/1000;
        if bare {
            rad=rad-hu_bump(t,440)*3/1000;
            depth=depth+hu_bump(t,500)*5/1000;
        }
        let ring=hu_ring(b,hu_mix(y0,-extent,t),rad,depth,-rise/2);
        if !bare && j && j<20 {hu_fold(b,ring,j,index+2,hu_bump(t-420,600)*(7+2*flight)/1000);}
        j=j+1;
    }
    hu_finish(b);let dye=hu_top;if bare {dye=hu_skin;}
    if !hu_put(p,slot+3,index+1,dye,1) {return 0;}
    if tee {return hu_hide(p,slot+4) && hu_hide(p,slot+20);}
    hu_grid(b,24);let bottom= -length-4;let top=y0+8;
    if flight {bottom= -length+35;}
    if rolled {bottom= -extent-46;top= -extent+9;cuff=r+5;}
    hu_ring(b,bottom+1,wrist-7,wrist-7,0);
    j=0;
    while j<=8 {
        let v=hu_mix(bottom,top,j*125);let rad=cuff+hu_mix(-5,3,j*125);
        if rolled {rad=rad+hu_bump(j-2,3)*6/1000+hu_bump(j-7,3)*4/1000;}
        let ring=hu_ring(b,v,rad,rad+4,0);
        if rolled {hu_fold(b,ring,j,index,4);}
        j=j+1;
    }
    hu_ring(b,top,cuff-8,cuff-5,0);hu_finish(b);
    dye=hu_rib;if rolled {dye=hu_top;}
    if !hu_put(p,slot+4,index+1,dye,1) {return 0;}
    if flight {
        hu_grid(b,20);
        hu_ring(b,-length-6,wrist-4,wrist-4,0);hu_ring(b,-length+3,wrist,wrist+3,0);
        hu_ring(b,-length+44,wrist+3,wrist+6,0);hu_ring(b,-length+56,wrist-1,wrist+3,0);
        hu_finish(b);
        return hu_put(p,slot+20,index+1,hu_skin,1);
    }
    return hu_hide(p,slot+20);
}

// The cargo pocket crosses from the outer seam to the front of the thigh.
// Hinged flaps, edge binding and studs travel with that thigh.
fn hu_cargo_pocket(p,b,index,slot,s,x,z,at) {
    let a=s*50900;let tilt= -2350*s;
    let w=game_clamp(hu_leg_width(p)*85/100,50,73);
    let h=game_clamp(hu_thigh(p)*16/100,57,79);
    hu_case(b,x*s,at,z,w,h,16,a,tilt);
    hu_case(b,(x+10)*s,at-6,z+8,w-10,h-11,11,a,tilt);
    if !hu_put(p,slot+1,index,hu_seam,1) {return 0;}
    hu_case(b,(x+15)*s,at+h-26,z+12,w+2,23,11,a,tilt);
    hu_case(b,(x+15)*s,at-14,z+12,w-15,h-30,9,a,tilt);
    if !hu_put(p,slot+2,index,hu_bottom,1) {return 0;}
    hu_ball(b,s*(x+25-w*37/100),at+h-29,z+20+w*46/100,5,5,5,8);
    hu_ball(b,s*(x+25+w*37/100),at+h-29,z+20-w*46/100,5,5,5,8);
    if !hu_put(p,slot+14,index,hu_buckle,1) {return 0;}
    hu_bound_edge(b,(x+22)*s,at-14,z+18,w-19,h-34,a,124);
    hu_bound_edge(b,(x+24)*s,at+h-26,z+20,w-5,18,a,110);
    let edge=30;if s>0 {edge=31;}
    return hu_put(p,edge,index,hu_stitch,1);
}
fn hu_lower_leg(p,b,index,slot,s,r,extent,cargo,jog,linen,work) {
    let boot=human_get(p,HUMAN_SHOES)!=HUMAN_SNEAKERS;
    let cuff=hu_h(p)*23/1000+hu_bulk(p)/5+cargo*6-jog*5+linen*12;
    let length=hu_shin(p);let y= -length+8+boot*47+linen*4;
    let j=0;let stripe=0;
    while stripe<=jog+work {
        let marker=work && stripe;let last=28;
        if stripe && jog {hu_grid(b,8);}else {hu_grid(b,20);hu_join_axes(b,0,en_identity(b+296));}
        j=0;if marker {j=9;last=17;}
        while j<=last {
            let t=j*1000/28;
            let calf=hu_bump(t-676,324);let taper=hu_bump(t-313,309);
            let r0=hu_mix(cuff,r,t)+calf*6/1000-taper*(6-linen*3)/1000;
            let z= -calf*13/1000;
            let pos=hu_mix(y-9,-extent,t);
            let f=hu_bump(t-182,294)*(7+cargo*3+linen*2)/1000+hu_bump(t-861,219)*7/1000;
            if j && j<28 {r0=r0+f/3;}
            if marker {r0=r0+3;}
            if stripe && jog {
                hu_section(b,s*(r0*100-35),pos*100,z*100,243,515,0);
            }else {
                let row=hu_ring(b,pos,r0,r0+calf*9/1000,z);
                if j && j<28 {hu_fold(b,row,j,index+11,f);}
            }
            j=j+1;
        }
        hu_finish(b);
        if marker {
            if !hu_put(p,slot+15,index+1,hu_marker,1) {return 0;}
        }else if stripe {
            if !hu_put(p,slot+5,index+1,hu_accent,1) {return 0;}
        }else if !hu_put(p,slot+3,index+1,hu_bottom,1) {return 0;}
        stripe=stripe+1;
    }
    if !jog && !hu_hide(p,slot+5) {return 0;}
    hu_grid(b,24);let width=19+linen*21;
    hu_ring(b,y-14,cuff-16,cuff-16,0);hu_ring(b,y-15,cuff+3,cuff+4,0);
    hu_ring(b,y-12,cuff+6,cuff+7,0);hu_ring(b,y+width-2,cuff+8,cuff+10,0);
    hu_ring(b,y+width,cuff+7,cuff+8,0);hu_ring(b,y+width-3,cuff-4,cuff-4,0);hu_finish(b);
    let dye=hu_seam;if linen {dye=hu_stitch;}
    if !hu_put(p,slot+4,index+1,dye,1) {return 0;}
    return work || hu_hide(p,slot+15);
}
fn hu_leg(p,b,index,slot,s) {
    let length=hu_thigh(p);let r=hu_knee_r(p);let extent=hu_flex_span(r);
    let radius=hu_leg_width(p);let depth=hu_leg_depth(p);
    let style=human_get(p,HUMAN_BOTTOM);let work=style==HUMAN_WORKWEAR;
    let cargo=style==HUMAN_CARGO || work;let linen=style==HUMAN_LINEN;let jog=style==HUMAN_JOGGERS;
    let span=length-extent-hu_leg_top(p);
    hu_grid(b,20);let axis=en_identity(b+296);hu_join_axes(b,axis,axis);
    let j=0;
    while j<=16 {
        let t=j*1000/16;let f=hu_bump(t-365,525);
        let y= -length+extent+span*t/1000;
        let ring=hu_ring(b,y,hu_mix(r,radius,t)+f*3/1000,hu_mix(r,depth,t)+f*6/1000,4*t/1000);
        if j && j<16 {hu_fold(b,ring,j,index,f*(4+2*cargo+3*linen)/1000);}
        j=j+1;
    }
    hu_finish(b);if !hu_put(p,slot,index,hu_bottom,1) {return 0;}
    if cargo {
        if !hu_cargo_pocket(p,b,index,slot,s,(radius+r)*37/100,(depth+r)*32/100,-length*57/100) {return 0;}
    }else if !hu_hide(p,slot+1) || !hu_hide(p,slot+2) || !hu_hide(p,slot+14) || !hu_hide(p,30+(s>0)) {return 0;}
    return hu_lower_leg(p,b,index,slot,s,r,extent,cargo,jog,linen,work);
}

// Bound edges on equipment are narrow round cords in the panel's own
// plane. A rounded corner always has three segments, even on a refit.
fn hu_bound_edge(b,x,y,z,w,h,yaw,r) {
    hu_grid(b,6);let j=0;let u=fixed3_sin(yaw);let v=fixed3_cos(yaw);
    let bevel=game_min(12,game_min(w,h)/3);
    while j<=16 {
        let quadrant=j%16/4;let c=1;let s=1;
        if quadrant==1 || quadrant==2 {c= -1;}
        if quadrant>=2 {s= -1;}
        let a=quadrant*90000+(j%4)*30000;
        let dx=fixed3_cos(a);let dy=fixed3_sin(a);
        let hor=c*(w-bevel)*100+dx*bevel/10000;
        let ver=s*(h-bevel)*100+dy*bevel/10000;
        hu_sweep_row(b,2,x*100+hor*v/1000000,y*100+ver,z*100-hor*u/1000000,
            -dy*v/1000000,dx,dy*u/1000000,r,r);j=j+1;
    }
    return hu_finish(b);
}
