// Tileable dye and fibre maps are generated on the first use of a finish.
// They have no per-person pigment in them. Identical maps share one engine
// texture and a colour change needs only a new instance tint.
fn hu_grain(x,y) {
    let n=(x*65149+y*32452843+818319)&0xffffffff;
    n=((n^(n>>15))*155538839)&0xffffffff;
    return ((n^(n>>13))&255)-128;
}
fn hu_noise(x,y,period) {
    let u=x/period;let v=y/period;let mask=256/period-1;
    let a=(u+1)&mask;let b=(v+1)&mask;
    let s=x%period;let t=y%period;
    let top=(period-s)*hu_grain(u,v)+s*hu_grain(a,v);
    let bottom=(period-s)*hu_grain(u,b)+s*hu_grain(a,b);
    return (top*(period-t)+bottom*t)/(period*period);
}
fn hu_rgb(dst,r,g,b) {
    store8(dst,game_clamp(r,0,255));store8(dst+1,game_clamp(g,0,255));
    store8(dst+2,game_clamp(b,0,255));store8(dst+3,255);
}
// The same azimuth drives the sculpt and the lateral part of the skin UV.
// Rolling the map around each cheek avoids a long streak at the tangent.
fn hu_meridian(i,n) {
    let a=i*360000/n;
    return a-33900*fixed3_sin(a)/1000000-3620*fixed3_sin(a*2)/1000000;
}
fn hu_skull_uv(b,v,point,i,n) {
    let x=game_x(point);let y=game_y(point);
    let p=load64(b+128);let ex=hu_eye_cx(p);
    let d=(3300-ex)*game_clamp((game_abs(x)-1000)*1000/(ex-1000),0,1000)/1000;
    d=d*hu_bump(y-10700,3720)/1000;
    if load64(b+120)== -1 {
        let a=hu_meridian(game_min(i,n-i),n);
        let turn=game_max(0,a-35000);
        d=d+turn*turn/1120000;
        if a>112000 {x=12000;y=22600;d=0;}
    }
    // Keep the soft colour around each nasal wing registered to the
    // sculpt even at the two ends of the width control.
    if game_abs(x)<3710 && y>4440 && y<10260 {
        let w=hu_alar(p);
        let f=hu_bump(y-7350,2910)*game_clamp((3710-game_abs(x))*1000/2110,0,1000)/1000;
        x=hu_mix(x,x*1000/w,f);
    }
    if x<0 {x=x-d;}else {x=x+d;}
    render_float(v+24,12800+x,25600);render_float(v+28,800+y,25600);
}
// Half-millimetre texels. Keep tone changes broad around the cheek and
// narrow around the nostril, lower lid and lip. Stubble is pigment here,
// so it follows the surface across the chin and under the ear.
fn hu_complexion(dst,x,y,fine,broad,aged,stubble) {
    let ax=game_abs(x);let ex=ax-66;
    let socket=hu_bump(ex,55)*hu_bump(y-217,38)/1000;
    let cheek=hu_bump(ax-84,65)*hu_bump(y-161,52)/1000;
    let tip=hu_bump(x,37)*hu_bump(y-148,29)/1000;
    let lip=hu_bump(x,64)*hu_bump(y-86,26)/1000;
    let arch=hu_bump(ex,42);
    let lids=hu_bump(y-221-arch/96-ex/7,6)*arch/1000;
    let soft=hu_bump(ex,45)*hu_bump(y-199+arch/104,9)/1000;
    let side=hu_bump(ax-23,12)*hu_bump(y-184,47)/1000;
    let base=hu_bump(x,31)*hu_bump(y-132,9)/1000;
    let shade=socket*(36+aged*7)/1000+lids*47/1000+soft*(12+15*aged)/1000;
    shade=shade+tip/154+side/38+base/18+lip/45;
    let rim=hu_bump(y-213+hu_bump(ex,39)/83-ex/15,6)*hu_bump(ex,36)/1000;
    shade=shade+rim/32;
    let wing=hu_bump(ax-34+(y-143)*(y-143)/36,7)*hu_bump(y-143,15)/1000;
    shade=shade+wing/24+hu_bump(ax-113,59)*hu_bump(y-112,49)/59000;
    shade=shade+hu_bump(ax-19,18)*hu_bump(y-135,9)/22300;
    shade=shade+hu_bump(ax-12,16)*hu_bump(y-247,34)/57000;
    shade=shade+hu_bump(x,35)*hu_bump(y-57,11)/59200;
    let red=cheek/39+tip/45+lip/42+socket/104+rim/57;
    let pore=fine/18+broad/23;
    let freckles=hu_bump(ax-67,83)*hu_bump(y-164,35)/1000;
    if fine< -110 && ((x*127+y*149)&7)<3 {pore=pore-freckles/19-tip/30;}
    let smile=hu_bump(ax-36-(136-y)*39/100,9)*hu_bump(y-102,41)/1000;
    shade=shade+smile*(12+26*aged)/1000;
    if aged {
        let line=y+ax*ax/1384+broad/52;
        shade=shade+(hu_bump(line-280,4)+hu_bump(line-294,4)+hu_bump(line-310,4))*hu_bump(x,114)/48100;
        shade=shade+hu_bump(ax-11,6)*hu_bump(y-256,25)/28400;
        let corner=hu_bump(ax-113,26);
        shade=shade+corner*(hu_bump(y-207+ex/4,4)+hu_bump(y-216+ex/8,5))/37000;
        shade=shade+hu_bump(y-188-ex*ex/94,6)*hu_bump(ex,37)/35000;
    }
    let tint=242+pore-shade;
    if stubble {
        let line=71+ax*ax/230;
        let jaw=game_clamp((line-y+broad/12+fine/16)*30,0,1000);
        let arc=y-111+ax*ax/166;
        let whiskers=hu_bump(ax-20,49)*hu_bump(arc,22)/1000;
        let corner=hu_bump(ax-57,26)*hu_bump(y-78,42)/1000;
        let patch=hu_bump(x,35)*hu_bump(y-61,18)/1000;
        let beard=game_max(game_max(jaw,corner*59/100),game_max(whiskers*87/100,patch*72/100));
        let fade=game_clamp((210-ax)*25,0,1000);
        let follicle=game_max(0,39-fine);
        let amount=beard*fade/1000*(36+aged*24+follicle*7/20)/1000;
        tint=tint-amount;red=red-amount/5;
    }
    hu_rgb(dst,tint+red/5,tint-red,tint-red*8/7);
}
// Paint and stitching for the single blended trouser yoke. Both halves
// share this map. The inseam joins at 230 and the side seam is at 64.
fn hu_seat(x,y,grain) {
    let v=0;
    let side=game_abs(x-64);
    if side<4 {v=24-(side<2)*94;}
    if side==4 && y%5<3 {v=51;}
    if x>=76 && x<=147 && y<202 {
        let t=game_abs(2*x-223)/2;
        let edge=game_min(game_min(x-76,147-x),game_min(y-32-t*54/100,201-y));
        if edge>= -2 {
            v=23;
            if edge<2 {v= -82;}
            if edge==2 || edge==6 {v=32+((x+3*y)%6<4)*57;}
            if edge>7 {v= -13+grain/16;}
            if game_abs(y-169)<2 {v=63;}
            if game_abs(y-128-t)<2 {v=52;}
        }
    }
    let fly=game_abs(x-230);
    if x>=224 && x<=252 && y>98 {
        if fly<2 {v= -72;}
        if game_abs(fly-7)<2 && y%5<4 {v=60;}
    }
    if x<59 && y>95 && y<222 {
        let seam=game_abs(y-(174-x*95/59));
        if seam<5 {v=45-(seam<3)*115;}
        if game_abs(y-196)<3 {v=47;}
    }
    if y>212 {v= -15;}
    if game_abs(y-212)<5 {v=38-(game_abs(y-212)<2)*101;}
    return v;
}
// Multiscale ridges break up the surface of woven cotton. Each lattice
// wraps exactly at the texture boundary, including the tangent map.
fn hu_crinkle(x,y,h,g) {
    let crease=hu_noise((x+y*2+512+h/6)&255,(x+256+g/10)&255,32);
    let secondary=hu_noise((x-y+256)&255,(x+3*y)&255,16);
    return game_clamp(29-game_abs(crease-11),0,29)-game_clamp(27-game_abs(secondary+15),0,27);
}
fn hu_make_map(data,kind,size) {
    let y=0;
    while y<size {
        let x=0;
        while x<size {
            let at=data+(y*size+x)*4;
            let f=hu_grain(x,y);let g=hu_noise(x,y,8);let h=hu_noise(x,y,32);
            if kind==15 {
                let depth=game_clamp(201-y,0,123);
                let value=239-depth*3/5+f/24+g/28;
                hu_rgb(at,value+12,value-depth/5,value-depth/6);
            }else if kind==14 {
                // The mouth seam uses the corner of this map. The nostril
                // uses the centre and fades out into its own skin colour.
                let u=x-128;let v=y-128;
                let r=fixed3_root(u*u+v*v);
                let value=hu_mix(36,190,game_clamp((r-59)*15,0,1000));
                if r>155 {value=74;}
                hu_rgb(at,value+26,value-11,value);
            }else if kind==13 {
                // Feather the vermilion border and keep the lower lip
                // slightly lighter. U follows the width of the smile.
                let upper=y>128;let edge=game_abs(y-128);
                let lip=game_clamp((127-edge)*24,0,1000);
                let striation=hu_grain(x,1)/16+f/24;
                let hollow=hu_bump(edge,50);
                let value=239+striation-lip*(14+upper*13)/1000-hollow/21;
                hu_rgb(at,value-lip/69,value-lip/23,value-lip/52);
            }else if kind==11 {
                // Pigment spokes, pupil and limbal ring share a single
                // surface. A tint edit keeps the iris and its pupil aligned.
                let u=x-128;let v=y-128;let r=fixed3_root(u*u+v*v);
                let spoke=fixed3_atan2_mdeg(v,u);
                let fibres=fixed3_sin(spoke*83+g*97+r*1061)/39700+fixed3_sin(spoke*127-r*1910)/43900;
                let ring=hu_bump(r-73,29);
                let value=168+fibres+f/7+ring/29-v/2;
                value=hu_mix(9,value,game_clamp((r-57)*153,0,1000));
                value=hu_mix(value,42,game_clamp((r-106)*67,0,1000));
                hu_rgb(at,value+ring/61,value,value-ring/29);
            }else if kind==12 {
                // Warm inner canthus and a soft shadow from the upper lid.
                let corner=hu_bump(x,64);let side=hu_bump(255-x,56);
                let value=221-corner/9-side/16-hu_bump(y-255,162)/12-hu_bump(y,76)/25;
                hu_rgb(at,value+corner/15,value-corner/36,value-corner/29);
            }else if kind>=6 && kind<=9 {
                hu_complexion(at,x-256,y-16,f,g,kind&1,kind>=8);
            }else if kind==5 {
                // Dark root variation, narrower wisps and broader locks.
                let k=(x+h/25+g/64+256)&255;
                let dye=193+hu_grain(k,0)/3+hu_grain(k/5,1)/7+f/9+g/7;
                hu_rgb(at,dye+6,dye,dye-4);
            }else if kind==4 {
                let t=236+f/16+g/25+h/29;
                hu_rgb(at,t+6,t,t-4);
            }else if kind==3 {
                // Fine diagonal twill, in tangent-space +Y.
                let bump=(x*2+y*3)&7;
                let relief=hu_crinkle(x,y,h,g);
                let a=hu_grain(x,y)/10+g/12+bump*3-11+relief/2;
                let b=hu_grain(y,x)/10+h/12+bump*3-11+relief;
                hu_rgb(at,128+a,128+b,255-(a*a+b*b)/256);
            }else if kind==2 {
                let t=204+f/9+g/13+hu_grain(x,1)/13+((x+1)%5)*13-26;
                hu_rgb(at,t,t,t);
            }else {
                // Canvas mottling and a worn diagonal weave on two scales.
                let twill=((x*2+y*3)&7)*3-10;
                let t=210+f/6+g/8+h/10+hu_noise(x,y,2)/9+hu_noise(x,y,16)/9+twill;
                t=t+hu_crinkle(x,y,h,g)*2/3;
                if kind==1 || kind==10 {
                    t=t+hu_noise(x,y,64)/8+hu_noise(y,x,4)/8+f/18-5;
                    if kind==10 {t=t+hu_seat(x,y,f);}
                }
                hu_rgb(at,t+2,t,t-2);
            }
            x=x+1;
        }
        y=y+1;
    }
}
fn hu_map(p,kind) {
    let cache=p+hu_textures+kind*8;
    if load64(cache) {return load64(cache);}
    // The engine has already copied this surface by the time its finish
    // is resolved. Reuse its vertex scratch for up to 512 x 512 RGBA texels.
    let data=load64(p+32)+hu_output;
    let size=256;if kind>=6 && kind<=9 {size=512;}
    hu_make_map(data,kind,size);
    let id=engine_texture(load64(p),data,size,size);
    store64(cache,id);return id;
}
fn hu_finish_id(p,role) {
    let e=load64(p);
    if role==hu_metal || role==hu_buckle || role==hu_zip || role==hu_silver {
        return engine_pbr(e,0xffffff,800,330,200,0,0);
    }
    if role==hu_glint {return engine_surface(e,0xffffff,255,0,730,250);}
    if role==hu_frame {return engine_pbr(e,0xffffff,0,290,300,0,0);}
    if role==hu_ink {return engine_pbr(e,0xffffff,0,715,0,0,0);}
    if role==hu_marker {return engine_pbr(e,0xffffff,340,520,110,95,0);}
    let kind=0;let rough=805;
    if role==hu_rib || role==hu_webbing || role==hu_under {kind=2;}
    if role==hu_bottom || role==hu_seam || role==hu_gear || role==hu_canvas {kind=1;}
    if role==hu_trouser_top {kind=10;}
    if role==hu_skin || role==hu_neck_skin {
        kind=4;rough=620;
    }
    if role==hu_blush {kind=15;rough=624;}
    if role==hu_shadow {kind=14;rough=805;}
    if role==hu_face_skin {kind=6+(human_get(p,HUMAN_AGE)>460)+2*(human_get(p,HUMAN_BEARD)==HUMAN_STUBBLE);rough=600;}
    if role==hu_iris {kind=11;rough=365;}
    if role==hu_white {kind=12;rough=485;}
    if role==hu_lips {kind=13;rough=555;}
    if role==hu_hair || role==hu_highlight || role==hu_beard || role==hu_brow {kind=5;rough=601;}
    if role==hu_shoe || role==hu_binding || role==hu_leather {rough=553;}
    if role==hu_top && human_get(p,HUMAN_TOP)==HUMAN_FLIGHT {rough=610;}
    let tex=hu_map(p,kind);if !tex {return 0;}
    let mat=engine_pbr(e,0xffffff,0,rough,0,0,tex);
    if kind<3 || kind==10 {
        let bump=hu_map(p,3);if !bump {return 0;}
        mat=engine_maps(e,mat,bump,0);
    }
    if kind<6 {mat=engine_wrap(e,mat,ENGINE_REPEAT,ENGINE_REPEAT);}
    return mat;
}
