// The rest head is 240 mm from chin to crown. A common facial surface
// locates the lids, lips and brows, including after a morph. Positive Z
// is the front in modelling space. The root turns to face game -Z.
fn hu_bump(x,r) {
    if x<= -r || x>=r {return 0;}
    let q=1000-x*x*1000/(r*r);return q*q/1000;
}
// Cubic profiles with shared endpoint slopes avoid a crease at each
// landmark. Values are in hundredths and slopes are per millimetre.
fn hu_profile(x,lo,hi,a,b,m,n) {
    let t=(x-lo)*10000/(hi-lo);let u=10000-t;
    return hu_mix(a,b,t*t*(10000+2*u)/1000000000)+(m*u-n*t)*t*u*(hi-lo)/1000000000000;
}
fn hu_half_face(p,y) {
    if y<=0 || y>=240 {return 0;}
    let jaw=human_get(p,HUMAN_JAW)-500;
    let cheek=human_get(p,HUMAN_CHEEKS)-500;
    let w=0;
    if y<12 {w=fixed3_root(y*748000);}
    else if y<30 {w=hu_profile(y,12,30,2996,4780,125,77);}
    else if y<54 {w=hu_profile(y,30,54,4780,6220,77,39);}
    else if y<90 {w=hu_profile(y,54,90,6220,7175,39,16);}
    else if y<119 {w=hu_profile(y,90,119,7175,7270,16,2);}
    else if y<154 {w=hu_profile(y,119,154,7270,7750,2,0);}
    else {w=fixed3_root((7396-(y-154)*(y-154))*8121);}
    // The mandibular angle and zygoma have separate centres. Tighten the
    // line beneath the bone without pulling the ear or temple with it.
    let breadth=human_get(p,HUMAN_FACE_WIDTH)-500;
    let change=breadth*hu_bump(y-79,79)/875+jaw*hu_bump(y-47,47)/648+cheek*hu_bump(y-82,52)/1540;
    // At the limits all three sliders can pull the same cross-section
    // in the same direction. Ease the combined displacement there.
    change=change*1000/(1000+game_max(0,game_abs(change)-362)/2);
    return w+change-hu_bump(y-58,26)*(575-cheek)/8800;
}
fn hu_front(y) {
    if y<15 {return hu_profile(y,0,15,5910,8000,334,3);}
    if y<29 {return hu_profile(y,15,29,8000,7910,3,-2);}
    if y<48 {return hu_profile(y,29,48,7910,8330,-2,5);}
    if y<70 {return hu_profile(y,48,70,8330,8270,5,4);}
    if y<110 {return hu_profile(y,70,110,8270,8450,4,11);}
    if y<148 {return hu_profile(y,110,148,8450,8950,11,0);}
    return fixed3_root((8464-(y-148)*(y-148))*10744)-586;
}
fn hu_back(y) {
    if y<17 {return hu_profile(y,0,17,5910,195,-555,-230);}
    if y<72 {return hu_profile(y,17,72,195,-8140,-230,-68);}
    if y<150 {return hu_profile(y,72,150,-8140,-10350,-68,0);}
    return -586-fixed3_root((8100-(y-150)*(y-150))*11770);
}
fn hu_eye_cx(p) {return 2800+human_get(p,HUMAN_EYES)*85/100;}
fn hu_alar(p) {return 742+human_get(p,HUMAN_NOSE_WIDTH)*535/1000;}
// Offsets from the front plane of the skull, in hundredths of a mm.
// Blend the bridge into the brow, keep the alae low on either side of
// the tip, then cut back below the septum to meet the upper lip.
fn hu_bridge(y) {
    if y<=59 || y>=137 {return 0;}
    if y<66 {return hu_profile(y,59,66,0,828,0,183);}
    if y<75 {return hu_profile(y,66,75,828,2100,183,0);}
    if y<90 {return hu_profile(y,75,90,2100,1595,0,-45);}
    if y<109 {return hu_profile(y,90,109,1595,878,-45,-27);}
    return hu_profile(y,109,137,878,0,-27,0);
}
fn hu_nose(p,ax,y) {
    let n=human_get(p,HUMAN_NOSE);let width=hu_alar(p);
    ax=ax*1000/width;
    let tip=hu_bump(y-75,14);
    let w=1490+n/4+tip/6+hu_bump(y-111,37)*48/100-hu_bump(y-65,8)/4;
    let z=hu_bump(ax,w)*hu_bridge(y)*(792+n*42/100)/1000000;
    let wing=hu_bump(ax-1140-n/4,855+n/9);
    z=z+wing*hu_bump(y-72,12)*(751+n/5)/1000000;
    z=z-hu_bump(ax-790-n/4,425)*hu_bump(y-67,5)*164/1000000;
    return z+hu_bump(ax,563)*hu_bump(y-66,8)*183/1000000;
}
fn hu_relief(p,x,y) {
    let ax=game_abs(x);let eye=ax-hu_eye_cx(p);
    let cheek=human_get(p,HUMAN_CHEEKS);let jaw=human_get(p,HUMAN_JAW);
    let age=human_get(p,HUMAN_AGE);let smile=human_get(p,HUMAN_SMILE)-500;
    let z=hu_nose(p,ax,y);
    // Orbital rim and the soft plane of the temple.
    z=z-hu_bump(eye,2900)*hu_bump(y-107,23)*(799+age/7)/1000000;
    z=z+hu_bump(eye+260,3350)*hu_bump(y-123-eye/710,18)*(218+jaw/5+age/6)/1000000;
    z=z-hu_bump(ax-6480,1680)*hu_bump(y-118,25)*247/1000000;
    // The high point of a cheek travels upwards and out with a smile.
    let lift=smile/147;
    z=z+hu_bump(ax-4260-smile/3,3720)*hu_bump(y-86-lift,30)*(304+cheek/4)/1000000;
    z=z+hu_bump(ax-2980,2550)*hu_bump(y-74-lift,34)*(153+cheek/4+smile/4)/1000000;
    z=z-hu_bump(ax-4810,2760)*hu_bump(y-53,31)*(209+age/8-cheek/5)/1000000;
    // Upper dental arch, paired columns of the philtrum and chin pad.
    z=z+hu_bump(ax,3750)*hu_bump(y-47,25)*492/1000000;
    z=z+hu_bump(ax-477,386)*hu_bump(y-56,11)*107/1000000;
    z=z-hu_bump(ax,1680)*hu_bump(y-30,8)*98/1000000;
    z=z+hu_bump(ax,2220+jaw/2)*hu_bump(y-16,16)*(225+jaw/3)/1000000;
    z=z-hu_bump(ax-1730-(68-y)*43,557)*hu_bump(y-53,21)*(80+age/5+smile/8)/1000000;
    if age>460 {
        z=z-hu_bump(ax-585,421)*hu_bump(y-126,15)*(age-460)/3280000;
        z=z-hu_bump(ax-4090,1560)*hu_bump(y-94-eye/584,5)*(age-460)/4410000;
    }
    return z;
}
fn hu_face_z(p,x,y) {
    let width=hu_half_face(p,y);
    let t=x*10000/game_max(1,width);
    let q=fixed3_root(100000000-t*t);
    let fore=hu_front(y);let back=hu_back(y);
    let arc=q+q*(10000-q*q/10000)*27/1000000;
    return (back+fore)/2+(fore-back)*arc/20000+hu_relief(p,x,y);
}
// A fractional height keeps a fine line like a lip border or eyebrow
// from snapping a whole millimetre when a feature slides over the face.
fn hu_face_at(p,x,y) {
    let k=y/100;
    return hu_mix(hu_face_z(p,x,k),hu_face_z(p,x,k+1),y%100*10);
}
fn hu_skull(p,b) {
    hu_grid(b,96);hu_repeat(b,-1,p);let j= -3;
    while j<=76 {
        let y=0;
        if j<=0 {y=j+3;}
        else if j<3 {y=3+j*2;}
        else if j<=10 {y=j*3;}
        else if j<=26 {y=30+(j-10)*2;}
        else if j<=42 {y=62+j-26;}
        else if j<=58 {y=78+(j-42)*3;}
        else if j<=63 {y=126+(j-58)*5;}
        else if j<=72 {y=151+(j-63)*9;}
        else if j==73 {y=235;}
        else if j==74 {y=237;}
        else if j==75 {y=239;}
        else {y=240;}
        let width=hu_half_face(p,y);let back=hu_back(y);let fore=hu_front(y);
        let row=hu_row(b);let i=0;
        while i<96 {
            let a=hu_meridian(i,96);
            let x=width*fixed3_sin(a)/1000000;let c=fixed3_cos(a);
            let z=(back+fore)/2+(fore-back)*c/2000000;
            if c>=0 && width {z=hu_face_z(p,x,y);}
            en_vec(row+24*i,x,y*100,z);i=i+1;
        }
        j=j+1;
    }
    hu_finish(b);
    return hu_put(p,0,HUMAN_HEAD,hu_face_skin,1);
}
// Fold a single surface around the rim of the ear, back over the inner
// ridge and into the bowl. The lower third blends into a soft lobe.
fn hu_ear_shift(p) {return (hu_half_face(p,87)-7090)*72/100;}
fn hu_ear_ring(b,s,r,depth,shift) {
    let row=hu_row(b);let i=0;
    while i<48 {
        let a=i*7500;let u=fixed3_cos(a)*r/1000000;let v= -s*fixed3_sin(a)*r/1000000;
        let y=9320+v*263/100;
        let z= -245+u*(1530+v/5)/1000-v*38/100;
        let lobe=game_clamp((-v-211)*2,0,1000);
        let outer=depth;
        if depth>=0 {
            let pad=185+hu_bump(r-650,360)*153/1000;
            outer=hu_mix(depth,pad,lobe);
            outer=outer+hu_bump(u-502,309)*hu_bump(v+38,262)*310/1000000;
            outer=outer-hu_bump(u-211,338)*hu_bump(v-363,348)*214/1000000;
        }
        let x=7440-z*31/100+v/6+outer+shift*(1000-v/2)/1000;
        let point=en_vec(row+24*i,s*x,y,z+outer*34/100);
        hu_uv(b,point,5000+v*5,game_clamp(5000+outer*9,0,10000));i=i+1;
    }
}
fn hu_ears(p,b) {
    let s= -1;let shift=hu_ear_shift(p);
    while s<=1 {
        hu_grid(b,48);hu_repeat(b,-3,0);
        hu_ear_ring(b,s,0,-2030,shift);hu_ear_ring(b,s,548,-1510,shift);
        hu_ear_ring(b,s,823,-628,shift);hu_ear_ring(b,s,968,-165,shift);
        hu_ear_ring(b,s,1000,103,shift);hu_ear_ring(b,s,962,335,shift);
        hu_ear_ring(b,s,887,472,shift);hu_ear_ring(b,s,802,430,shift);
        hu_ear_ring(b,s,745,207,shift);hu_ear_ring(b,s,693,88,shift);
        hu_ear_ring(b,s,620,180,shift);hu_ear_ring(b,s,545,301,shift);
        hu_ear_ring(b,s,472,318,shift);hu_ear_ring(b,s,391,217,shift);
        hu_ear_ring(b,s,292,27,shift);hu_ear_ring(b,s,174,-86,shift);
        hu_ear_ring(b,s,0,-132,shift);hu_finish(b);s=s+2;
    }
    return hu_put(p,7,HUMAN_HEAD,hu_blush,1);
}
// Horizontal sections follow the local surface. The longitudinal tangent
// is +X, so the first meridian faces +Z and the quarter turn faces -Y.
fn hu_strip(b,x,y,z,ry,rz) {
    let row=hu_row(b);if !row {return 0;}
    let n=load64(b+8);let i=0;
    while i<n {
        let a=i*360000/n;
        en_vec(row+i*24,x,y-ry*fixed3_sin(a)/1000000,z+rz*fixed3_cos(a)/1000000);i=i+1;
    }
    return 1;
}
// Sweep the lip surfaces out from the same mouth line. At each corner
// both the depth and the height vanish into the surrounding skin. The
// smile parameter lifts the corners and stretches the lips sideways.
fn hu_mouth_span(p) {
    return 1860+human_get(p,HUMAN_MOUTH_WIDTH)+human_get(p,HUMAN_JAW)/6+(human_get(p,HUMAN_SMILE)-500)*2/5;
}
fn hu_lip_y(p,t) {
    let smile=human_get(p,HUMAN_SMILE)-500;let ax=game_abs(t);
    let rise=smile*16/10+33;if smile<0 {rise=smile*11/10+33;}
    let y=4350+rise*t*t/1000000+61*t/1000;
    y=y-55*hu_bump(t,243)/1000+hu_bump(ax-337,253)*27/1000;
    y=y-66*hu_bump(t+741,326)/1000+hu_bump(t-863,242)*38/1000;
    return y-hu_bump(ax-723,294)*(48+smile/7)/1000;
}
fn hu_mouth(p,b,kind) {
    let smile=human_get(p,HUMAN_SMILE)-500;let age=human_get(p,HUMAN_AGE);
    let jaw=human_get(p,HUMAN_JAW);let cheek=human_get(p,HUMAN_CHEEKS);
    let width=hu_mouth_span(p);let i= -24;
    if !kind {hu_grid(b,8);hu_repeat(b,0,0);}else {hu_grid(b,24);hu_repeat(b,-3,0);}
    while i<=24 {
        let t=i*1000/24;let ax=game_abs(t);let x=t*width/1000;
        let span=1000-t*t/1000;let arch=fixed3_root(span*1000);
        let y=hu_lip_y(p,t);
        let full=1060+cheek/4-jaw/6-age/6-game_abs(smile)/7;
        let project=full*span/1000;let line=project*251/1000;
        if !kind {
            hu_strip(b,x,y,hu_face_at(p,x,y)+line,14+arch*34/1000,33+arch/15);
        }else {
            let height=0;let sign=1;
            if kind==1 {
                height=project*(514+hu_bump(ax-271,269)*158/1000)/1000;
            }else {
                sign= -1;
                height=project*(746+hu_bump(ax-324,430)*74/1000)/1000;
            }
            let row=hu_row(b);let j=0;
            while j<24 {
                let a=j*15000;let f=(1000-sign*fixed3_sin(a)/1000)/2;
                let v=y+sign*(25+height*f/1000);
                let arc=fixed3_sin(f*180)/1000;
                let depth=hu_mix(line+11,-34,f)+arc*project*(219+81*(kind==2))/1000000;
                let z=hu_face_at(p,x,v)+depth;
                if j>6 && j<18 {z=z-(6-game_abs(12-j))*147;}
                let at=en_vec(row+j*24,x,v,z);
                hu_uv(b,at,5000+t*5,5000+sign*f*5);
                j=j+1;
            }
        }
        i=i+1;
    }
    return hu_finish(b);
}
// The nostril follows the inclined underside of each wing. Sample the
// actual surface across the crescent to avoid a dot floating in front.
fn hu_nostril(p,b,s) {
    let nose=human_get(p,HUMAN_NOSE);
    let centre=(803+nose/4)*hu_alar(p)/1000;let width=(443+nose/12)*hu_alar(p)/1000;
    hu_grid(b,16);hu_repeat(b,-3,0);let i= -12;
    while i<=12 {
        let t=s*i*1000/12;let x=s*(centre+width*t/1000);
        let span=1000-t*t/1000;
        let arch=fixed3_root(span*1000);let h=arch*(157-t/23)/1000;
        let y=6645+t/12+span*11/100;
        let row=hu_row(b);let k=0;
        while k<16 {
            let a=k*22500;let u= -fixed3_sin(a);let v=y+h*u/1000000;
            let z=hu_face_at(p,x,v)+17+fixed3_cos(a)*42/1000000;
            let at=en_vec(row+24*k,x,v,z);
            hu_uv(b,at,5000+t*5,5000+arch*u/200000);k=k+1;
        }
        i=i+1;
    }
    return hu_finish(b);
}
// The beard grows up the sides and leaves clearance around the lips.
// The outer rows turn into the cheek and taper to the sideburn.
fn hu_beard_edge(p,a) {
    let k=game_min(a,360000-a);
    if k<48000 {
        let w=hu_mouth_span(p);let x=hu_half_face(p,44)*fixed3_sin(k)/1000000;
        let y=2880+hu_bump(x,1000)*408/1000;
        let rise=game_clamp((x-w+575)*1000/1560,0,1000);
        let edge=5140+(human_get(p,HUMAN_SMILE)-500)*4/5;
        let height=hu_mix(y,edge,rise*rise*(3000-2*rise)/1000000);
        return hu_mix(height,5780,game_clamp((k-38900)*1000/9100,0,1000));
    }
    if k<76200 {return hu_profile(k,48000,76200,5780,11200,0,0);}
    if k<93500 {return hu_profile(k,76200,93500,11200,5720,0,0);}
    if k<135000 {return hu_profile(k,93500,135000,5720,2040,0,0);}
    return 2040;
}
fn hu_facial_hair(p,b) {
    let style=human_get(p,HUMAN_BEARD);
    if style==2 {
        hu_grid(b,96);hu_repeat(b,3,945);
        let start=hu_row(b);let j=0;while j<22 {hu_row(b);j=j+1;}
        let i=0;
        while i<96 {
            let a=i*3750;let u=fixed3_sin(a);let v=fixed3_cos(a);
            let edge=hu_beard_edge(p,a)+hu_grain(i,7);
            j=0;
            while j<=22 {
                let t=game_min(1000,j*1000/21);let y=edge*t/100000;
                let x=hu_half_face(p,y)*u/1000000;
                let z=(hu_front(y)+hu_back(y))/2+(hu_front(y)-hu_back(y))*v/2000000;
                if v>0 {z=hu_face_z(p,x,y);}
                let r=79+hu_bump(t-420,627)*621/1000+hu_grain(i,j/6)/2;
                if j==22 {r= -218;}
                if j==0 {x=0;z=5910;r=0;}
                let drop=(847+hu_grain(i,1)*t/1000)*(1000-t)/1000;
                en_vec(start+24*(j*96+i),x+u*r/1000000,y*100-drop,z+v*r/1000000);
                j=j+1;
            }
            i=i+1;
        }
        hu_finish(b);
        if !hu_put(p,8,HUMAN_HEAD,hu_beard,1) {return 0;}
    }else if !hu_hide(p,8) {return 0;}
    if style && style!=HUMAN_STUBBLE {
        // Lay each cross-section onto the actual smile instead of
        // bridging the philtrum with a straight cylinder.
        let width=hu_mouth_span(p);let span=width+475+(style==2)*458;
        hu_grid(b,16);hu_repeat(b,-3,0);let i= -30;
        while i<=30 {
            let x=i*span/30;let t=i*1000/30;let ax=game_abs(t);
            let lip=hu_lip_y(p,game_clamp(x*1000/width,-1000,1000));
            let rim=hu_bump(ax-312,891);let split=hu_bump(t,157);
            let bottom=lip+hu_bump(t,896)*583/1000+156+split/7-game_max(0,ax-803)*4;
            let h=(94+rim*45/100-split/4)*fixed3_root(1000000-t*t)/1000;
            let row=hu_row(b);let j=0;
            while j<16 {
                let a=j*22500;let f=(1000-fixed3_sin(a)/1000)/2;
                let y=bottom+f*h*2/1000+hu_grain(i,1)/3;
                let z=hu_face_at(p,x,y)+h*(218+fixed3_cos(a)/1350)/1000;
                let at=en_vec(row+24*j,x,y,z);
                hu_uv(b,at,5000+t*5-t*f/483,10000-f*10);
                j=j+1;
            }
            i=i+1;
        }
        hu_finish(b);return hu_put(p,9,HUMAN_HEAD,hu_beard,1);
    }
    return hu_hide(p,9);
}
fn hu_spectacles(p,b) {
    if !human_get(p,HUMAN_GLASSES) {return hu_hide(p,10);}
    let centre=3440+(hu_eye_cx(p)-3225)/2;let w=centre-898;
    let bridge=hu_face_at(p,0,11100);let depth=bridge+492;
    let ear=(7700+hu_ear_shift(p))/100;
    let s= -1;
    while s<=1 {
        hu_grid(b,8);let i=0;
        while i<=36 {
            let t=i*10000;let x=fixed3_cos(t);let y=fixed3_sin(t);
            hu_sweep_row(b,2,centre*s+hu_round(x,500)*w/1000000,10600+hu_round(y,500)*2040/1000000,
                depth-x*s/1490,-y,x,0,146,139);i=i+1;
        }
        hu_finish(b);
        hu_curve(b,1,8,10,2,2,0,s*(centre+w)/100,111,(depth-670)/100,s*(ear+3),117,52,s*ear,119,-6);
        hu_curve(b,1,8,7,2,3,110,s*ear,119,-6,s*ear,119,-22,s*(ear-1),99,-30);
        let pad=hu_face_at(p,s*912,10400)/100;
        hu_curve(b,1,8,6,1,1,0,s*9,108,(depth+667)/100,s*9,105,pad+4,s*9,104,pad);
        hu_ball(b,s*9,104,pad,2,4,3,8);
        s=s+2;
    }
    let end=(depth+652)/100;
    hu_cord(b,2,-9,111,end,0,119,(bridge+253)*2/100-end,9,111,end);
    return hu_put(p,10,HUMAN_HEAD,hu_frame,1);
}
// Only changes to the common facial surface require every detail to
// follow it. Independent width, eyelid and brow edits stay local.
fn hu_refit_head(p,b,bits) {
    let contour=bits&((1<<HUMAN_JAW)|(1<<HUMAN_CHEEKS)|(1<<HUMAN_FACE_WIDTH));
    let sculpt=contour || (bits&((1<<HUMAN_EYES)|(1<<HUMAN_NOSE)|(1<<HUMAN_SMILE)|
        (1<<HUMAN_NOSE_WIDTH)|(1<<HUMAN_AGE)));
    if sculpt && !hu_skull(p,b) {return 0;}
    if (sculpt || bits&(1<<HUMAN_EYE_OPENING)) && !hu_eye_pair(p,b) {return 0;}
    if sculpt || bits&(1<<HUMAN_BROW_ANGLE) {
        hu_brows(p,b,-1);hu_brows(p,b,1);
        if !hu_put(p,5,HUMAN_HEAD,hu_brow,1) {return 0;}
    }
    let lips=sculpt || (bits&(1<<HUMAN_MOUTH_WIDTH));
    if lips {
        hu_mouth(p,b,1);hu_mouth(p,b,2);
        if !hu_put(p,6,HUMAN_HEAD,hu_lips,1) {return 0;}
        hu_mouth(p,b,0);hu_nostril(p,b,-1);hu_nostril(p,b,1);
        if !hu_put(p,29,HUMAN_HEAD,hu_shadow,1) {return 0;}
    }
    if contour && !hu_ears(p,b) {return 0;}
    if (contour || bits&(1<<HUMAN_JEWELLERY)) && !hu_hoops(p,b) {return 0;}
    if (sculpt || bits&(1<<HUMAN_GLASSES)) && !hu_spectacles(p,b) {return 0;}
    if !sculpt && bits&(1<<HUMAN_BEARD) {
        // Stubble is pigment shared by the head and the eyelid surfaces.
        let mat=hu_finish_id(p,hu_face_skin);let e=load64(p);
        if !mat || !engine_set_material(e,load64(hu_slot(p,0)),mat) ||
           !engine_set_material(e,load64(hu_slot(p,28)),mat) {return 0;}
    }
    if (lips || bits&(1<<HUMAN_BEARD)) && !hu_facial_hair(p,b) {return 0;}
    return 1;
}
