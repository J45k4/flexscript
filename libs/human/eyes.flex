// The eye opening, iris, lash and both lids use one pair of curves.
// t runs from the tear duct (-1000) to the temple (+1000) on either eye.
// Dimensions refer to the unscaled head, in hundredths of a millimetre.
fn hu_eye_span(p) {return 1440+human_get(p,HUMAN_CHEEKS)/13-human_get(p,HUMAN_AGE)/17;}
fn hu_eye_arch(t) {
    return fixed3_root(1000000-t*t)*(1000-t*t/2880)/1000;
}
fn hu_eye_centre(p,s) {return 10700+31*s+(human_get(p,HUMAN_SMILE)-500)/12;}
fn hu_lid(p,s,t,upper) {
    let c=human_get(p,HUMAN_CHEEKS);let age=human_get(p,HUMAN_AGE);
    let smile=human_get(p,HUMAN_SMILE)-500;
    let rise=47+c/6+smile/11-age/15;
    let mid=hu_eye_centre(p,s)+rise*t/1000;
    let arch=hu_eye_arch(t);let open=human_get(p,HUMAN_EYE_OPENING)-500;
    // At the narrowest setting leave room for the iris at either side
    // of the pupil, including on an older face with a broad smile.
    if upper {return mid+arch*game_max(144,469+c/11-age/7-t/9+open*39/100)/1000;}
    return mid-arch*game_max(117,417+c/22-age/16+t/10-smile/4+open*18/100)/1000;
}
// The outer corner is further back than the inner one. Bring the two
// arcs up to a common tangent at the pupil, then round the cornea.
fn hu_eye_plane(p,s,dx) {
    let ex=hu_eye_cx(p);let span=hu_eye_span(p);
    let t=dx*1000/span;let side=1;if dx<0 {side= -1;}
    let cy=hu_eye_centre(p,s)+56;
    let corner=hu_lid(p,s,side*1000,1)-cy;
    let edge=hu_face_at(p,ex+side*span,cy+corner)+61+corner*corner/3540;
    let front=hu_face_at(p,ex,cy)+826;
    return hu_mix(front,edge,t*t/1000);
}
fn hu_cornea(plane,dx,dy) {
    return plane-dy*dy/3540+hu_bump(dx,871)*hu_bump(dy,851)/10100;
}
fn hu_eye_z(p,s,dx,y) {
    return hu_cornea(hu_eye_plane(p,s,dx),dx,y-hu_eye_centre(p,s)-56);
}
// A curved, pigmented disk lies just over the white. Intersect each
// vertical slice with the margins before mapping its original iris UV.
// Neither looking from the side nor narrowing the lids exposes a rim.
fn hu_eye_patch(p,b,s,iris) {
    let span=hu_eye_span(p);let cy=hu_eye_centre(p,s)+56;let r=630;
    let ex=hu_eye_cx(p);let i= -20;
    hu_grid(b,24);hu_repeat(b,-3,0);
    while i<=20 {
        let dx=s*span*i/20;let cursor=s*r*i/20;
        if iris {dx=cursor-12;}
        let t=dx*1000/span;
        let hi=hu_lid(p,s,t,1);let lo=hu_lid(p,s,t,0);
        let top=hi;let bottom=lo;
        if iris {
            let half=fixed3_root(r*r-cursor*cursor);
            top=game_min(hi,cy+half);bottom=game_max(lo,cy-half);
        }
        let plane=hu_eye_plane(p,s,dx);let row=hu_row(b);let j=0;
        while j<24 {
            let a=j*15000;let v=fixed3_sin(a);
            let y=(top+bottom)/2-(top-bottom)*v/2000000;
            let z=hu_cornea(plane,dx,y-cy)+iris*27+fixed3_cos(a)*9/1000000;
            let q=en_vec(row+24*j,s*(ex+dx),y,z);
            if iris {hu_uv(b,q,5000+s*cursor*5000/r,5000+(y-cy)*5000/r);}
            else {hu_uv(b,q,5000+t*5,5000-v/200);}
            j=j+1;
        }
        i=i+1;
    }
    return hu_finish(b);
}
// Start just inside the aperture, roll out over the globe, and feather
// the edge into the surrounding skin. The upper lid has a small fold.
// Continuous rings meet at each corner, including their surface normals.
fn hu_socket(p,b,s) {
    let ex=hu_eye_cx(p);let span=hu_eye_span(p);
    let j=0;hu_grid(b,80);hu_repeat(b,-4,p);
    let start=hu_row(b);while j<13 {hu_row(b);j=j+1;}
    let i=0;
    while i<80 {
        let angle=i*4500;let t=s*fixed3_cos(angle)/1000;
        let v= -fixed3_sin(angle)/1000;let upper=v>=0;
        let dx=span*t/1000;
        let edge=hu_lid(p,s,t,upper);
        let globe=hu_eye_z(p,s,dx,edge);
        j=0;
        while j<=13 {
            let dist=0;let offset=0;
            if j==0 {dist= -12;offset= -112;}
            if j==1 {dist=0;offset=52;}
            if j==2 {dist=68;offset=111;}
            if j==3 {dist=137;offset=134;}
            if j==4 {dist=222;offset=107;}
            if j==5 {dist=298;offset=45;}
            if j==6 {dist=349;offset= -32;}
            if j==7 {dist=398;offset= -102;}
            if j==8 {dist=462;offset=2;}
            if j==9 {dist=560;offset=26;}
            if j==10 {dist=701;offset=48;}
            if j==11 {dist=910;offset=26;}
            if j==12 {dist=1130;offset=0;}
            if j==13 {dist=1330;offset= -83;}
            let x=s*(ex+dx+t*dist/1820);
            let y=edge+v*dist/1000;
            let skin=hu_face_at(p,x,y);
            let f=game_clamp(dist+28,0,1000);
            let blend=f*f*(3000-2*f)/1000000;
            if v<0 {
                // A thinner lower rim flows down to the cheek.
                blend=1000-(1000-f)*(1000-f)/1000;
                if j>=2 && j<13 {offset=hu_bump(j-3,5)*115/1000;}
            }
            if j && j<13 {offset=offset*(380+game_abs(v)*62/100)/1000;}
            let z=hu_mix(globe,skin,blend)+offset;
            en_vec(start+24*(j*80+i),x,y,z);j=j+1;
        }
        i=i+1;
    }
    return hu_finish(b);
}
fn hu_lashes(p,b,s) {
    let ex=hu_eye_cx(p);let span=hu_eye_span(p);
    hu_grid(b,8);let j= -20;
    while j<=20 {
        let t=s*j*50;let dx=t*span/1000;
        let y=hu_lid(p,s,t,1);let arch=hu_eye_arch(t);
        let w=7+arch*(51+t/17+human_get(p,HUMAN_CHEEKS)/17)/1000;
        let z=hu_eye_z(p,s,dx,y);
        hu_strip(b,s*(ex+dx),y+w/4,z+74,w,32+arch/26);
        j=j+1;
    }
    hu_finish(b);
    // Fine, tapered outer lashes grow out of the lid, not the iris.
    let i=0;
    while i<13 {
        let t=58+i*73;let dx=t*span/1000;let y=hu_lid(p,s,t,1);
        let x=s*(ex+dx);let z=hu_eye_z(p,s,dx,y)+72;
        let length=146+human_get(p,HUMAN_CHEEKS)/6+hu_grain(i,s)/2;
        hu_grid(b,5);j=0;
        while j<=4 {
            let k=j*250;let w=18-4*j;
            hu_sweep_row(b,1,x+s*t*length*k/1050000,y+k*k*length/1460000,z+k*length/1000,
                s*t,game_max(10,k),1000,w,w);j=j+1;
        }
        hu_finish(b);i=i+1;
    }
    // A very fine lower lash line tapers away before the tear duct.
    hu_grid(b,6);j= -16;
    while j<=16 {
        let t=348+s*j*40;let dx=t*span/1000;
        let y=hu_lid(p,s,t,0);let w=2+hu_bump(t-697,863)*18/1000;
        hu_strip(b,s*(ex+dx),y-6,hu_eye_z(p,s,dx,y)+54,w,w+14);
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_catchlights(p,b,s) {
    let ex=hu_eye_cx(p);let cy=hu_eye_centre(p,s)+56;
    let dx= -12-s*212;let span=hu_eye_span(p);
    let room=hu_lid(p,s,dx*1000/span,1)-cy;
    let y=cy+game_min(171,room/2);let r=game_min(73,room/3);
    hu_oval(b,s*(ex+dx),y,hu_eye_z(p,s,dx,y)+44,r,r*4/5,32,12);
    dx= -12+s*194;room=cy-hu_lid(p,s,dx*1000/span,0);
    y=cy-game_min(167,room/2);r=game_min(32,room/3);
    return hu_oval(b,s*(ex+dx),y,hu_eye_z(p,s,dx,y)+38,r,r,19,8);
}
fn hu_eye_pair(p,b) {
    hu_eye_patch(p,b,-1,0);hu_eye_patch(p,b,1,0);
    if !hu_put(p,1,HUMAN_HEAD,hu_white,1) {return 0;}
    hu_lashes(p,b,-1);hu_lashes(p,b,1);
    if !hu_put(p,2,HUMAN_HEAD,hu_ink,1) {return 0;}
    hu_eye_patch(p,b,-1,1);hu_eye_patch(p,b,1,1);
    if !hu_put(p,3,HUMAN_HEAD,hu_iris,1) {return 0;}
    hu_catchlights(p,b,-1);hu_catchlights(p,b,1);
    if !hu_put(p,4,HUMAN_HEAD,hu_glint,1) {return 0;}
    hu_socket(p,b,-1);hu_socket(p,b,1);
    return hu_put(p,28,HUMAN_HEAD,hu_face_skin,1);
}
// Raise the outer arch, taper the tail, and vary thickness independently
// of the expression. The strokes stay close to the fitted brow plane.
fn hu_brow_y(p,s,t) {
    let smile=human_get(p,HUMAN_SMILE)-500;
    let bone=human_get(p,HUMAN_JAW);
    let pitch=human_get(p,HUMAN_BROW_ANGLE)-500;
    let center=12500+69*s-bone/2+smile/8+t*pitch/1370;
    return center+hu_bump(t-339,1220)*(445-bone/4)/1000-
        hu_bump(t-1090,680)*341/1000+game_min(t,0)*(smile+82)/3250;
}
fn hu_brow_w(p,t) {
    let bone=human_get(p,HUMAN_JAW);
    return 7+fixed3_root(1000000-t*t)*(164+bone/5-t/7)/1000;
}
fn hu_brows(p,b,s) {
    let ex=hu_eye_cx(p)+162;let i= -22;
    hu_grid(b,10);
    while i<=22 {
        let t=i*1000/22*s;let x=s*(ex+2220*t/1000);
        let y=hu_brow_y(p,s,t);let w=hu_brow_w(p,t);
        let z=hu_face_at(p,x,y);
        hu_strip(b,x,y,z+6,w,43+w/6);i=i+1;
    }
    hu_finish(b);
    i=0;
    while i<38 {
        let grain=hu_grain(i,s);
        let start= -968+i*46+grain/7;let end=game_min(1000,start+126+i*3+hu_grain(i,9)/4);
        hu_grid(b,5);let j=0;
        while j<=4 {
            let k=j*250;let t=hu_mix(start,end,k);let w=hu_brow_w(p,t);
            let x=s*(ex+t*2220/1000);
            let y=hu_brow_y(p,s,t)+hu_mix(-w*3/4,w*3/4,k)+grain/2;
            let z=hu_face_at(p,x,y)+54+hu_bump(j-2,3)*31/1000;
            let r=3+hu_bump(j-2,2)*17/1000;
            hu_sweep_row(b,2,x,y,z,s*(end-start)*2,w,0,r,r);j=j+1;
        }
        hu_finish(b);i=i+1;
    }
    return 1;
}
