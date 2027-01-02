// The lower hairline sweeps from the forehead, over the ear to the nape.
// The cap has shallow swept ridges. Larger locks define each silhouette.
// A continuous curl mass. Sample three-dimensional waves on the dome
// itself so there is no seam or shrinking curl size near the crown.
fn hu_curl_depth(x,y,z) {
    let a=fixed3_sin(x*42-y*66+z*28);
    let b=fixed3_sin(y*59+z*81+x*15+65420);
    let c=fixed3_sin(x*82+z*29+y*38+37000);
    let f=fixed3_cos(x*179+y*69-z*85+a/14);
    let g=fixed3_sin(z*152-y*225+x*55+b/14);
    let h=fixed3_sin(y*88-z*176+x*156+c/14);
    return (a+b+c)/5700+(f+g+h)/4700+fixed3_cos(x*218+y*146+z*85+h/17)/7500;
}
fn hu_curls(b) {
    hu_grid(b,112);let j= -1;
    while j<=34 {
        let row=hu_row(b);let i=0;
        while i<112 {
            let a=i*360000/112;let u=fixed3_sin(a);let v=fixed3_cos(a);
            let edge= -39600+v*212/10000+fixed3_sin(a*6)/210+fixed3_cos(a*9)/390;
            if v>0 {edge=edge+v/115;}
            let pitch=edge+(90000-edge)*game_max(j,0)/34;
            let x=fixed3_cos(pitch)*u/100000000;let z=fixed3_cos(pitch)*v/100000000;
            let y=fixed3_sin(pitch)/100;
            let wave=hu_curl_depth(x,y,z);
            let volume=10440+wave-x/17+z/19;
            if j<0 {volume=5870;}else if j==0 {volume=8070+wave;}else if j==1 {volume=9510+wave;}
            let w=x*(volume+560)/10000-y/12;
            let h=17600+y*(11100+wave)/10000+wave/4;
            if j<0 {h=h+1430;}
            en_vec(row+24*i,w,h,-740+z*(volume+1780)/10000);
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_ringlet(b,a,offset,span,turn,radius) {
    hu_grid(b,8);let j=0;let u=fixed3_sin(a);let v=fixed3_cos(a);
    while j<=18 {
        let t=j*1000/18;let angle=turn+t*485;
        let c=fixed3_cos(angle);let q=fixed3_sin(angle);
        let x=radius*c/1000000;let y=offset-span*t/1000+q*radius/1650000;
        let r=hu_quad(8100,11500,8250,t)+q*radius/2450000;
        let side=game_clamp((v+340000)/970,0,1000);
        r=r*(707+293*side/1000)/1000;
        let d=hu_quad(550,1540,31,t);
        hu_sweep_row(b,1,(r*u+x*v)/1000000,y,((r+1230)*v-x*u)/1000000-460,
            -v*q/1000000,-span*118+c*radius/1650,u*q/1000000,d,d);
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_cap(b,style,hat) {
    if style==HUMAN_HAIR_CURLS {return hu_curls(b);}
    let combed=style==HUMAN_HAIR_BUN || style==HUMAN_HAIR_KNOT || style==HUMAN_HAIR_TOUSLED;
    hu_grid(b,120);let j= -1;
    if combed {hu_repeat(b,-3,0);}
    while j<=42 {
        let row=hu_row(b);let i=0;
        while i<120 {
            let a=i*3000;let u=fixed3_sin(a);let v=fixed3_cos(a);
            let edge=112+v*54/1000000+game_abs(u)*12/1000000;
            edge=edge-13*hu_bump(game_abs(u)-920000,120000)/1000;
            if style==HUMAN_HAIR_BUN {edge=edge+fixed3_sin(a*3)/202000+u/168000;}
            if style==HUMAN_HAIR_KNOT {edge=edge+(fixed3_cos(a*8)/199000+fixed3_sin(a*5)/226000)*game_max(0,v)/1000000;}
            if style==HUMAN_HAIR_TOUSLED {edge=edge+fixed3_sin(a*5)/126000;}
            if style==HUMAN_HAIR_WAVES {edge=edge+u/95000;}
            if style==HUMAN_HAIR_BOB {edge=edge+u/90000;}
            let end=247;
            if style==HUMAN_HAIR_WAVES {end=255;}
            if style==HUMAN_HAIR_SHORT {end=254;}
            let t=game_max(j,0)*1000/42;
            let angle=t*(44000+t*46)/1000;
            let y=edge*100+(end-edge)*fixed3_sin(angle)/10000;
            let dy=game_max(0,y-14500);
            let r=fixed3_root(100000000-dy*dy*10000/((end-145)*(end-145)));
            if y<14500 {r=fixed3_root(100000000-(14500-y)*(14500-y)*10000/15376);}
            let x=8460*u/1000000*r/10000;
            let z= -660+10650*hu_round(v,320)/1000000*r/10000;
            let ridge=fixed3_sin(a*17+angle*3)*11/100000;
            let flow=x*92-y*52+z*48+fixed3_sin(a*3)/11;
            if combed {
                let f=hu_bump(angle-28600,68000);
                if style==HUMAN_HAIR_BUN {
                    // Comb the sides from an off-centre part towards the tie.
                    flow=(y-14800)*129+z*38+fixed3_cos(a*2)/8-x*32;
                }
                if style==HUMAN_HAIR_KNOT {flow=x*109+z*27+angle*2+fixed3_sin(a*3)/19;}
                let ripples=fixed3_sin(flow)+fixed3_cos(flow*3+fixed3_sin(a*5)/8)/3;
                ridge=ridge/2+ripples*f/6550000;
                let bias=game_clamp((v+951000)/1460,0,1000);
                let body=f*(119+(style==HUMAN_HAIR_KNOT)*222)/1000;
                y=y+body*bias/1470;
                x=x+u*body/1000000;z=z+v*body/1000000;
                let line=game_max(0,4-j);
                x=x-x*line*16/1000;z=z-z*line*13/1000;
                y=y+hu_grain(i,3)*line/5;
            }
            if style==HUMAN_HAIR_WAVES || style==HUMAN_HAIR_BOB {
                let crest=hu_bump(u+225000,840000)*hu_bump(angle-34600,51900)/1000*game_max(0,v)/1000000;
                let curl=fixed3_sin(a*12+angle*5);
                y=y+crest*(9+11*(style==HUMAN_HAIR_WAVES))/10;
                x=x-crest;z=z+crest*8/10;ridge=ridge+curl/11000;
            }
            if style==HUMAN_HAIR_SHORT {
                // Raise the front in a sweep over one temple. The part is
                // anchored to the crown rather than a row of separate tubes.
                let front=game_clamp((v+178000)/700,0,1000);
                let crest=hu_bump(u+100000,1070000)*hu_bump(angle-34600,51900)/1000;
                let part=hu_bump(u-608000+angle*53/10,104000);
                let wave=fixed3_sin(u*16/10+angle*8+fixed3_sin(a*3)/12);
                ridge=(wave/5100-part/3)*front/1000+(1000-front)*ridge/1800;
                let windswept=crest*front/1000*game_clamp(angle,0,13800)/13800;
                x=x-windswept*15/10;z=z+windswept*13/10;
                y=y+(windswept*19/10-part*7/10+wave/5600)*front/1000*hu_bump(angle-34600,55400)/1000;
            }
            x=x+x*ridge/10000;z=z+z*ridge/10000;
            if hat {
                let fit=1000-game_clamp(y-11300,0,4100)*76/4100;
                fit=fit+hu_bump(a-180000,29500)*86/1000;
                x=x*fit/1000;z=z*fit/1000;
            }
            if j<0 {
                // Turn the hairline back into the scalp at the temples.
                x=x*78/100;z=z*74/100;y=y+480;
                if v<0 {z=z*60/100;}
            }else if j==0 {x=x*97/100;z=z*96/100;}
            if j==42 {x=0;z= -660;y=end*100;}
            let point=en_vec(row+i*24,x,y,z);
            if combed {hu_uv(b,point,flow/76,y*3/4);}
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
// Sweep a lock around the scalp in azimuth, rather than taking a
// straight chord through the forehead. Ease the ends back into the cap.
fn hu_fringe(b,begin,end,y0,y1,y2,offset,width,depth) {
    hu_grid(b,12);let i=0;
    while i<=24 {
        let t=i*1000/24;let a=hu_mix(begin,end,t);
        let y=hu_quad(y0*100,y1*100,y2*100,t);
        let f=fixed3_sin(t*180);let u=fixed3_sin(a);let v=fixed3_cos(a);
        let dy=game_max(0,y-14700);let r=fixed3_root(100000000-dy*dy*10000/13225);
        let bulk=r*(8940+f*(1130+offset)/1000000)/10000;
        let x=bulk*89/100*u/1000000;let z= -630+bulk*107/100*v/1000000;
        let w=game_min(1000,(f/680)*(1350-t)/1000);
        let direction=1;if begin>end {direction= -1;}
        hu_sweep_row(b,1,x,y,z,v*direction,hu_mix(y1-y0,y2-y1,t)*5800,-u*direction,
            width*w/1000,depth*w/1000);
        i=i+1;
    }
    return hu_finish(b);
}
fn hu_swept_front(b,waves) {
    // All grooves in the fringe share one closed section. The bottom lip
    // curls back toward the brow. The upper one blends into the crown.
    hu_grid(b,56);let j=0;
    while j<=40 {
        let row=hu_row(b);let t=j*25;let f=fixed3_sin(t*180);
        let mid=hu_quad(18300,18800+waves*1330,12300,t);let i=0;
        while i<56 {
            let a=i*360000/56;let up=fixed3_sin(a);let out=fixed3_cos(a);
            let across=up*f/1000000;
            let turn=48500-127*t-across/98;
            let y=mid+across*(4120+waves*1200)/1000000;
            let dy=game_max(0,y-14500);let r=fixed3_root(100000000-dy*dy*10000/12544);
            let wave=fixed3_sin(a*11+t*149+fixed3_sin(t*300)/19);
            let w=out*(2250+680*waves+wave/3230)/1000000;
            let depth=r*(8500+(w+1250)*f/1000000)/10000;
            let x=fixed3_sin(turn)*depth*88/100000000;
            let z= -630+fixed3_cos(turn)*depth*105/100000000;
            en_vec(row+24*i,x,y,z);
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_bob(b,hat) {
    // A continuous outer and inner curtain, joined along the cut edge.
    // The part opens slightly as the silhouette approaches the chin.
    hu_grid(b,112);let j=0;
    while j<=20 {
        let row=hu_row(b);let t=j*50;let i=0;
        while i<112 {
            let outer=i<56;let k=i;if !outer {k=111-i;}
            let edge=51400+fixed3_sin(t*180)/188;
            let a=edge+(360000-edge*2)*k/55;
            let u=fixed3_sin(a);let v=fixed3_cos(a);
            let wave=fixed3_sin(a*14+t*144+fixed3_cos(a*3)/11);
            let clump=fixed3_sin(a*8-t*117);
            let hem=1580+v/1000+clump/1820+wave/4030+u/1390;
            let y=hu_mix(hem,21800,t);
            let h=hu_bump(t-414,680);
            let radius=9370+h*19/10+wave/3700+clump/4200;
            radius=radius-hu_bump(t-1170,553)*54/10;
            if hat {radius=radius-game_clamp(y-7330,0,6600)*34/100;}
            let thick=game_min(1000,j*450)*game_min(1000,game_min(k,55-k)*425)/1000;
            if !outer {radius=radius-thick*23/10;}
            if k==0 || k==55 {radius=radius-530;}
            if !j {radius=radius-860;}
            let x=u*radius/1000000;
            let z= -840+v*radius*112/100000000;
            en_vec(row+24*i,x,y,z);
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_hairstyle(p,b) {
    let style=human_get(p,HUMAN_HAIR);
    let hat=human_get(p,HUMAN_HAT);
    if style>=HUMAN_HAIR_TOUSLED || hat {return hu_street_hair(p,b,style,hat);}
    if style==HUMAN_HAIR_NONE {return hu_hide(p,11) && hu_hide(p,12) && hu_hide(p,13);}
    hu_cap(b,style,0);
    if !hu_put(p,11,HUMAN_HEAD,hu_hair,0) {return 0;}
    let i=0;let s= -1;
    if style==HUMAN_HAIR_SHORT {
        while s<=1 {
            hu_curve(b,0,10,9,7,9,940,s*68,169,46,s*83,127,30,s*76,95,22);
            s=s+2;
        }
    }
    if style==HUMAN_HAIR_WAVES {
        hu_swept_front(b,1);
        hu_fringe(b,42400,86300,191,173,104,75,1630,1040);
    }
    if style==HUMAN_HAIR_BUN {
        hu_knot(b,0,0);
        while s<=1 {
            hu_tendril(b,s,83100*s,17100,5700+s*1390,3570,162,855);
            hu_tendril(b,s,18100*s,16600,3380+s*1330,1220,124,1270);
            i=0;
            while i<11 {
                hu_tied_lock(b,s,i,0);i=i+1;
            }
            s=s+2;
        }
    }
    if style==HUMAN_HAIR_BOB {
        hu_bob(b,0);hu_swept_front(b,0);
    }
    if style==HUMAN_HAIR_CURLS {
        while i<26 {
            let a=i*360000/26+fixed3_cos(i*136000)/226;
            let start=16400+fixed3_cos(a)/289+fixed3_sin(i*75000)/1200;
            hu_ringlet(b,a,start,3550+i*719%1560,i*52230,735+i*597%439);
            i=i+1;
        }
    }
    if !hu_put(p,12,HUMAN_HEAD,hu_hair,0) {return 0;}
    if style==HUMAN_HAIR_BUN {
        i=0;
        while i<22 {
            let s=1;if i%2 {s= -1;}
            hu_tied_lock(b,s,i/2,1);
            i=i+1;
        }
        return hu_put(p,13,HUMAN_HEAD,hu_highlight,0);
    }
    return hu_hide(p,13);
}

// Flat locks lie along the scalp. A frame built from the radial direction
// and the local tangent follows a lock over the crown without rolling it
// onto its edge. Wisp tips taper into the underlying hair.
fn hu_lock_row(b,x,y,z,dx,dy,dz,w,phase) {
    let radial=en_vec(b+144,x,y-14500,z+680);let dir=en_vec(b+168,dx,dy,dz);
    let lateral=hu_cross(b+192,dir,radial);
    if !fixed3_normalize(lateral) || !fixed3_normalize(dir) {return hu_sweep_row(b,0,x,y,z,dx,dy,dz,w,w/2);}
    fixed3_cross(radial,lateral,dir);
    let row=hu_row(b);let j=0;
    while j<8 {
        let t=j*45000;let u=fixed3_sin(t)*w/700000;
        let v=fixed3_cos(t)*w/1630000+fixed3_sin(phase+t*3)*w/9100000;
        en_vec(row+24*j,x+(game_x(lateral)*u+game_x(radial)*v)/1000000,
            y+(game_y(lateral)*u+game_y(radial)*v)/1000000,
            z+(game_z(lateral)*u+game_z(radial)*v)/1000000);
        j=j+1;
    }
    return row;
}
fn hu_lock(b,a0,a1,el0,el1,phase,curl,size,bulge) {
    return hu_swept_lock(b,a0,a1,el0,el1,phase,curl,size,bulge,0);
}
// Use the axis from the forehead to the tie as the pole. Adjacent locks
// fan out from the part, go over the crown and gather into the same bun.
fn hu_tied_lock(b,s,i,fine) {
    let phase=i*133920+s*13230+fine*63900;
    let a=s*(4370+i*9440+fine*3140)-10860+hu_grain(i,4)*14;
    let root=game_max(11800,game_abs(a)*62/100+500)+hu_grain(i,s)*16;
    let w=763+hu_grain(i,s+1);if fine {w=104+hu_grain(i,14)/2;}
    let last=b+224;
    hu_grid(b,8);
    let j=0;
    while j<=20 {
        let t=j*50;let bow=fixed3_sin(t*180);
        let arc=hu_mix(root,166000,t);
        let turn=fixed3_sin(t*318)*s*(9300-i*331)/1000000+fixed3_sin(phase+t*376)/372;
        let angle=a+turn+fixed3_sin(t*337+42500)*(12300-i*878)/1000000;
        let u=fixed3_sin(arc)*fixed3_sin(angle)/1000000;
        let v=fixed3_cos(arc);
        let h=fixed3_sin(arc)*fixed3_cos(angle)/1000000;
        let raise=140+bow*(114+fine*352)/1000000+fixed3_sin(phase+t*458)/5690;
        raise=raise-hu_bump(t,111)*988/1000-hu_bump(1000-t,231)*410/1000;
        let x=u*(8520+raise)/1000000;
        let y=14500+h*(10290+raise)/1000000+hu_bump(t-1000,339)*2;
        let oval=u*u/game_max(1,(u*u+v*v)/1000);
        let z= -660+v*(10650+raise+oval*149/100)/1000000;
        let radius=w*(65+bow/1070+hu_bump(t-202,202)/3)/1000;
        if !j {en_vec(last,x,y-700,z+400);}
        hu_lock_row(b,x,y,z,x-game_x(last),y-game_y(last),z-game_z(last),radius,phase+t*491);
        en_vec(last,x,y,z);j=j+1;
    }
    return hu_finish(b);
}
fn hu_swept_lock(b,a0,a1,el0,el1,phase,curl,size,bulge,hat) {
    hu_grid(b,8);
    let j=0;
    while j<=15 {
        let t=j*1000/15;let arch=fixed3_sin(t*180);
        let turn=phase+t*413;let kink=fixed3_cos(turn);
        let a=hu_mix(a0,a1,t)+curl*kink/1000000;let u=fixed3_sin(a);let v=fixed3_cos(a);
        let el=hu_mix(el0,el1,t)+fixed3_sin(turn+28000)*curl/1900000;
        let tilt=fixed3_sin(el);let across=fixed3_cos(el);
        let r=bulge*arch/1000000+fixed3_sin(turn)/6880;
        // Embed the roots in the scalp and lay the tip back onto the
        // underlying mass. The fibre width and lift taper independently.
        r=r-hu_bump(t,278)*881/1000-hu_bump(1000-t,234)*515/1000;
        let x=u*across/1000000*(8470+r)/1000000;
        let z= -680+v*across/1000000*(10500+r)/1000000;
        let y=14500+tilt*(10470+r)/1000000;
        let w=size*(49+arch/1050)/1000;
        if hat {
            let t=game_clamp((13800+v/465-y)*1000/3680,0,1000);
            let k=t*t*(3000-2*t)/1000000;
            let scale=hu_mix(732,1000,k);
            x=x*scale/1000;z=z*scale/1000;w=w*(254+746*k/1000)/1000;
        }
        let du=((a1-a0)-fixed3_sin(turn)*curl/138740)*across/1000000;
        let dv=(el1-el0)+fixed3_cos(turn+28000)*curl/263600;
        let dx=v*du/1000000-u*tilt/1000000*dv/1000000;
        let dz= -u*du/1000000-v*tilt/1000000*dv/1000000;
        hu_lock_row(b,x,y,z,dx,dv*across/1000000,dz,w,turn);j=j+1;
    }
    return hu_finish(b);
}
fn hu_crop(b,highlights) {
    let count=27;let w=978;let phase=0;
    if highlights {count=26;w=196;phase=81410;}
    let i=0;
    while i<count {
        let a=80200+i*207600/(count-1);let f=fixed3_cos(a);
        let y= -27000+f/61+fixed3_sin(i*147000)/175;
        let curl=4240+hu_grain(i,22)*19;
        hu_lock(b,a,a-24700,y+59400,y,phase+i*75400,curl,w,506+highlights*287);i=i+1;
    }
    i=0;
    count=15+11*highlights;
    while i<count {
        let a= -67800+i*131600/(count-1);
        let start=9370+fixed3_cos(a)/121+hu_grain(i,4)*31;
        hu_lock(b,a-21600,a+32400,start,start+61400,phase+i*70300,7020,w-52,782+i*157%385+highlights*425);
        i=i+1;
    }
    return 1;
}
fn hu_tendril(b,side,phase,y0,y1,depth,r,spread) {
    hu_grid(b,6);let j=0;
    while j<=32 {
        let t=j*1000/32;let a=phase+t*496;
        let u=fixed3_sin(a);let v=fixed3_cos(a);
        let drift=game_min(1000,t*6);
        let x=side*(hu_quad(5580,10840,7540,t)+u*spread*drift/1000000000);
        let y=hu_mix(y0,y1,t);
        let z=hu_mix(5710,depth,t)+v*spread*drift/1000000000;
        let w=hu_quad(r,r*5/6,24,t);
        hu_sweep_row(b,2,x,y,z,side*(hu_mix(10520,-6600,t)+v*spread/115500),
            y1-y0,depth-5710-u*spread/115500,w,w*55/100);
        j=j+1;
    }
    return hu_finish(b);
}
// Spiral the whole section of the knot around its axis. Grooves in a
// continuous shell keep the ends tucked in from behind and above.
fn hu_knot(b,high,hat) {
    hu_grid(b,88);hu_repeat(b,3,1210);
    let j=0;
    while j<=29 {
        let pitch=j*180000/29-90000;let row=hu_row(b);let i=0;
        let c=fixed3_cos(pitch);let h=fixed3_sin(pitch);
        while i<88 {
            let a=i*360000/88;let t=a+pitch*4/5+fixed3_sin(a*3+pitch)/115;
            let lock=fixed3_sin(a*9+fixed3_sin(a*4)/21+pitch/3)/3860;
            lock=lock+fixed3_cos(a*17-pitch/2)/7090+fixed3_sin(a*3+pitch)/2520;
            let radius=5150+lock+c/2560;
            let x=fixed3_sin(t)*c/1000000*radius/1000000;
            let z=fixed3_cos(t)*c/1000000*(radius-485)/1000000;
            let y=h*(4320+lock*c/1000000)/1000000-hu_bump(c,390000)*h/1390000;
            if hat {
                let size=788+high*160;
                en_vec(row+24*i,x*size/1000-294,13450+z*size/1000-x/8,-14400-y-high*610);
            }else if high {en_vec(row+24*i,x-790-h/1410,24010+y+x/10,-5710+z-y/6);}
            else {en_vec(row+24*i,x-451,16600+z-x/8,-10900-y);}
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_loose_bun(b,highlights) {
    let w=812;let phase=0;if highlights {w=185;phase=22110;}
    let i=0;
    if !highlights {hu_knot(b,1,0);}
    let count=16+14*highlights;
    while i<count {
        let a= -57600+i*115200/(count-1)+hu_grain(3,i)*35;
        let el=3900+hu_grain(i,7)*30+fixed3_cos(a*3)/206;
        let part=1;if a<10500 {part= -1;}
        hu_lock(b,a,a-part*34600,el,67500,phase+i*48100,3180,w+hu_grain(i,23),1070+highlights*392);
        i=i+1;
    }
    let s= -1;
    while s<=1 {
        i=0;
        while i<6 {
            let a=(58000+i*14300)*s;
            hu_lock(b,a,a+s*28800,67200,-16700+hu_grain(i,3)*83,phase+i*91300,6170,w*12/10,912+highlights*416);i=i+1;
        }
        hu_tendril(b,s,phase+113000*s,17600,3450+s*1330,3340,w*36/100,1050);
        hu_tendril(b,s,phase-31900*s,16600,1360+s*1460,1770,w*21/100,1210);
        s=s+2;
    }
    return 1;
}
// A cap compresses the crown. Fit the loose ends around the ear and nape
// and move tied hair through the opening above the adjustment strap.
fn hu_under_cap(b,style,highlights) {
    let up=style==HUMAN_HAIR_KNOT;let tied=up || style==HUMAN_HAIR_BUN;
    let short=style==HUMAN_HAIR_SHORT;let bob=style==HUMAN_HAIR_BOB;
    let curl=style==HUMAN_HAIR_CURLS;
    if bob && !highlights {hu_bob(b,1);}
    let s= -1;
    while s<=1 {
        let count=25;let w=506;let twist=6020;let rise=827;
        if short || tied {count=11;w=530;twist=3200;rise=225;}
        if style==HUMAN_HAIR_WAVES {count=14;twist=5950;rise=640;}
        if curl {count=26;w=625;twist=16800;rise=1960;}
        if bob {count=5;}
        if highlights {w=w*31/100;rise=rise+352;}
        let i=0;
        while i<count {
            let a=62500+i*117000/count+hu_grain(i,s)*44;
            let notch=hu_bump(a-88700,25300);
            let y= -30900+fixed3_cos(a)/59+notch*24+hu_grain(i,7+s)*47;
            if short || tied {y=y+8900;}
            if curl {y=y-6000;}
            let start=a+7920+highlights*2000+hu_grain(i,4)*66;let end=a;
            if a<79300 {start=a+2700;end=a-4530;}
            if tied {start=a;end=a+22500;}
            if bob {end=a-6300;}
            hu_swept_lock(b,start*s,end*s,2000+fixed3_cos(a)/90,y,highlights*53200+i*137500+s*41900,
                twist+hu_grain(i,13)*31,w+hu_grain(i,8)/2,rise+hu_grain(3,i)*4,1);
            i=i+1;
        }
        if tied {
            hu_tendril(b,s,61300*s,15800,7650-up*5460,4020,175-highlights*81,715+up*330);
        }
        s=s+2;
    }
    if tied && !highlights {
        hu_ball(b,-3,136,-110,27,19,20,14);
        hu_knot(b,up,1);
    }
    return 1;
}
fn hu_street_hair(p,b,style,hat) {
    if style==HUMAN_HAIR_NONE {return hu_clear(p,11,13);}
    if hat {hu_cap(b,HUMAN_HAIR_TOUSLED,1);}
    else {hu_cap(b,style,0);}
    if !hu_put(p,11,HUMAN_HEAD,hu_hair,0) {return 0;}
    let i=0;
    while i<2 {
        if hat {hu_under_cap(b,style,i);}
        else if style==HUMAN_HAIR_TOUSLED {
            hu_crop(b,i);
            hu_lock(b,-58400,4600,13600,29000,127600+i*5400,11200,945-i*420,1640);
            hu_lock(b,22400,-2400,29800,10800,20000+i*12400,11200,614-i*180,1240);
        }else {hu_loose_bun(b,i);}
        let dye=hu_hair;if i {dye=hu_highlight;}
        if !hu_put(p,12+i,HUMAN_HEAD,dye,0) {return 0;}
        i=i+1;
    }
    return 1;
}
fn hu_visor(b,edge) {
    hu_grid(b,24);let j=0;
    while j<=34 {
        let u=(j-17)*1000/17;
        let q=u*u/1000;let y=16080-q*11/10;let z=8820-q*65/10;
        let row=hu_row(b);let i=0;
        while i<24 {
            let outer=i<12;let k=i;if !outer {k=23-i;}
            let t=1000-k*1000/11;
            if edge {t=983-k*27/11;}
            let h=y+t*2/10-q*t/870-(1-outer)*528+edge*92;
            en_vec(row+i*24,(u*(7980+t*7/10))/1000,h,z+t*(8020-q*6)/1000);
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_hat(p,b) {
    if !human_get(p,HUMAN_HAT) {return hu_clear(p,150,152);}
    hu_grid(b,72);let j= -2;
    while j<=16 {
        let pitch=game_max(j,0)*90000/16;let row=hu_row(b);let i=0;
        while i<72 {
            let a=i*5000;let u=fixed3_sin(a);let v=fixed3_cos(a);
            let edge=13800+v/465+hu_bump(a-180000,28000)*39/10;
            let r=fixed3_cos(pitch)+fixed3_cos(a*6)/109;
            if j==16 {r=0;}
            let y=edge+(25800-edge)*fixed3_sin(pitch)/1000000;
            if j<0 {
                y=y+1900*(j== -2);r=r*hu_mix(720,957,j*1000+2000)/1000;
            }
            en_vec(row+i*24,9310*u/1000000*r/1000000,y,-390+11800*v/1000000*r/1000000);
            i=i+1;
        }
        j=j+1;
    }
    hu_finish(b);hu_visor(b,0);hu_ball(b,0,259,-4,9,5,9,10);
    hu_curve(b,1,8,8,9,4,0,-53,120,-100,0,118,-143,53,120,-100);
    if !hu_put(p,150,HUMAN_HEAD,hu_capcloth,0) {return 0;}
    hu_visor(b,1);
    j=0;
    while j<6 {
        let a=j*60000;let u=fixed3_sin(a);let v=fixed3_cos(a);
        let i=0;hu_grid(b,6);
        while i<=16 {
            let t=90000*i/16;let q=fixed3_cos(t);let y0=13800+v/465+3900*(j==3);
            hu_sweep_row(b,0,9375*u/1000000*q/1000000,y0+(25900-y0)*fixed3_sin(t)/1000000,
                -390+11880*v/1000000*q/1000000,-u*fixed3_sin(t)/1000000,q,-v*fixed3_sin(t)/1000000,118,118);
            i=i+1;
        }
        hu_finish(b);j=j+1;
    }
    if !hu_put(p,151,HUMAN_HEAD,hu_binding,0) {return 0;}
    hu_case(b,21,119,-121,9,10,3,-17000,0);
    hu_cord(b,2,-15,181,110,-1,205,108,12,181,110);
    hu_cord(b,2,1,183,110,11,196,109,19,183,110);
    return hu_put(p,152,HUMAN_HEAD,hu_metal,0);
}
fn hu_hoops(p,b) {
    if !human_get(p,HUMAN_JEWELLERY) {return hu_hide(p,153);}
    let s= -1;let pivot=7450+hu_ear_shift(p)*13/10;
    while s<=1 {
        hu_grid(b,8);let j=0;
        while j<=26 {
            let a=j*360000/26;let u=fixed3_sin(a);let v=fixed3_cos(a);
            hu_sweep_row(b,2,s*pivot+u/710,5140+v/397,810+u/1290,v,-u,v/2,195,198);
            j=j+1;
        }
        hu_finish(b);s=s+2;
    }
    return hu_put(p,153,HUMAN_HEAD,hu_metal,1);
}
