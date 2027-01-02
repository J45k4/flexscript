// Layered equipment sits on the same articulation as the garment carrying
// it. Dimensions are evaluated on a refit, never on a normal walk frame.
// Interpolate the shoulder seam between the same narrowed rings as the
// jacket. Work in hundredths of a millimetre like the fitted cloth panels.
fn hu_shoulder_top(p,x) {
    let w=hu_width(p,1000);let r=hu_neck_r(p)+15;
    let outer=w*100;let y= -3810;let j=0;
    x=game_abs(x);
    if x>=outer {return y;}
    while j<=3 {
        let inner=r*100;let rise=3100;
        if j<3 {
            inner=hu_mix(w,r,229+j*229)*100;
            rise=490+j*860-(2460-860*j);
        }
        if x>=inner {return hu_mix(rise,y,(x-inner)*1000/(outer-inner));}
        outer=inner;y=rise;j=j+1;
    }
    return y;
}
// One closed cross section runs up the front panel, across the shoulder
// and down the back. Both edges climb independently with the collar slope.
fn hu_shoulder_strap(p,b,lo,x,w,rear,rx,rw,centre,half,d,thick) {
    let v=942;
    hu_grid(b,32);
    let i=0;
    while i<14 {
        hu_patch_row(p,b,1,1,lo+(v-lo)*i/14,x+(centre-x)*i/14,w+(half-w)*i/14,d,thick);
        i=i+1;
    }
    i=0;
    while i<=18 {
        let turn=10000*i;let c=fixed3_cos(turn);let s=fixed3_sin(turn);
        let row=hu_row(b);let j=0;
        while j<32 {
            let k=j;if k>=16 {k=31-j;}
            let u=centre+half*(k*2-15)/15;
            let across=hu_width(p,v)*u/10;
            let lift=hu_layer(j,d,thick);
            let y=hu_cloth_y(p,u,v);
            // The broad chest layer ends below the shoulders. Take up
            // its thickness as the webbing comes over the top seam.
            let pad=thick-159+game_max(0,d-3900)*40/100;
            let top=hu_shoulder_top(p,across)+lift-d+pad;
            let front=hu_front_cloth(p,u,v);
            let depth=front+(-hu_cloth_z(p,u,v,-1)-front)*(1000000-c)/2000000;
            en_vec(row+24*j,across,y+(top-y)*s/1000000,c*(depth+lift)/1000000);j=j+1;
        }
        i=i+1;
    }
    i=1;
    while i<=14 {
        hu_patch_row(p,b,-1,1,v+(rear-v)*i/14,centre+(rx-centre)*i/14,half+(rw-half)*i/14,d,thick);
        i=i+1;
    }
    return hu_finish(b);
}
fn hu_band(p,b,lo,hi,depth,pad) {
    hu_grid(b,48);hu_repeat(b,3,750);
    let j=0;
    while j<=10 {
        let v=lo+(hi-lo)*game_clamp(j-1,0,8)/8;
        let w=hu_width(p,v);let row=hu_row(b);let i=0;
        let extra=depth+pad*hu_bump(j-5,6)/1000;
        if !j || j==10 {extra=depth-16;}
        while i<48 {
            let a=i*7500;let u=fixed3_sin(a)/1000;let t=fixed3_cos(a);let side=1;
            if t<0 {side= -1;}
            let z=hu_cloth_z(p,u,v,side)+t*extra/10000;
            en_vec(row+24*i,(w+extra)*u/10,hu_cloth_y(p,u,v),z);i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_vest(p,b) {
    if !human_get(p,HUMAN_VEST) {return hu_clear(p,118,129);}
    hu_band(p,b,274,809,22,10);
    if !hu_put(p,118,HUMAN_CHEST_JOINT,hu_gear,1) {return 0;}
    let s= -1;
    while s<=1 {
        hu_shoulder_strap(p,b,659,474*s,172,678,513*s,168,s*606,137,3740,991);
        s=s+2;
    }
    if !hu_put(p,119,HUMAN_CHEST_JOINT,hu_binding,1) {return 0;}
    // Horizontal webbing and the wide reflective chest bar.
    let j=0;
    while j<4 {
        hu_band(p,b,493+j*47,529+j*47,35,3);j=j+1;
    }
    if !hu_put(p,120,HUMAN_CHEST_JOINT,hu_webbing,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_patch(p,b,1,662,724,425*s,425*s,356,356,4680,365);
        hu_patch(p,b,-1,665,726,425*s,425*s,382,382,4680,365);
        s=s+2;
    }
    if !hu_put(p,121,HUMAN_CHEST_JOINT,hu_marker,1) {return 0;}
    hu_patch(p,b,1,269,816,0,0,55,55,3870,630);
    hu_band(p,b,296,366,35,6);
    if !hu_put(p,122,HUMAN_CHEST_JOINT,hu_binding,1) {return 0;}
    hu_trim(p,b,1,0,292,0,812,261,4572);
    hu_snap(p,b,0,632,4810,496);
    if !hu_put(p,123,HUMAN_CHEST_JOINT,hu_buckle,1) {return 0;}
    let y=hu_cloth_y(p,0,391)/100;
    j=0;
    while j<4 {
        let u=(2*j-3)*232;let x=hu_width(p,391)*u/1000;
        let z=hu_front_cloth(p,u,391)/100+53;
        hu_case(b,x,y,z,hu_width(p,391)*224/1000,74,35,u*46,0);
        j=j+1;
    }
    if !hu_put(p,124,HUMAN_CHEST_JOINT,hu_gear,1) {return 0;}
    j=0;
    while j<4 {
        let u=(2*j-3)*232;let x=hu_width(p,391)*u/1000;
        let z=hu_front_cloth(p,u,391)/100+53;
        hu_case(b,x+u/47,y+35,z+31,hu_width(p,391)*214/1000,33,12,u*46,0);
        hu_case(b,x+u/42,y-23,z+38,12,41,5,u*46,0);
        j=j+1;
    }
    if !hu_put(p,125,HUMAN_CHEST_JOINT,hu_binding,1) {return 0;}
    j=0;
    while j<4 {
        let u=(2*j-3)*232;let x=hu_width(p,391)*u/1000;
        let z=hu_front_cloth(p,u,391)/100+53;
        hu_case(b,x+u/38,y+3,z+43,18,14,7,u*46,0);
        hu_ball(b,x+u/35,y+19,z+43,6,6,6,8);j=j+1;
    }
    s= -1;
    while s<=1 {
        let x=hu_width(p,902)*s*571/1000;let z=hu_front_cloth(p,s*571,902)/100+49;
        hu_case(b,x,hu_cloth_y(p,571,902)/100,z,39,23,12,s*25000,-s*13200);
        s=s+2;
    }
    if !hu_put(p,126,HUMAN_CHEST_JOINT,hu_buckle,1) {return 0;}
    s= -1;
    while s<=1 {
        let x=hu_width(p,902)*s*571/1000;let z=hu_front_cloth(p,s*571,902)/100+61;
        hu_case(b,x+s*5,hu_cloth_y(p,571,902)/100,z,29,12,7,s*25000,-s*13200);s=s+2;
    }
    if !hu_put(p,127,HUMAN_CHEST_JOINT,hu_gear,1) {return 0;}
    j=0;
    while j<4 {
        let u=(2*j-3)*232;let x=hu_width(p,391)*u/1000;
        let z=hu_front_cloth(p,u,391)/100+53;
        hu_bound_edge(b,x+u/38,y+34,z+44,hu_width(p,391)*192/1000,29,u*46,157);
        hu_bound_edge(b,x+u/44,y-32,z+33,hu_width(p,391)*195/1000,32,u*46,143);
        j=j+1;
    }
    return hu_put(p,128,HUMAN_CHEST_JOINT,hu_webbing,1);
}
fn hu_belt(p,b) {
    let kind=human_get(p,HUMAN_BELT);
    if !hu_clear(p,130,138) || !hu_clear(p,158,159) {return 0;}
    if !kind {return 1;}
    let duty=kind==HUMAN_DUTY_BELT;
    let open=human_get(p,HUMAN_TOP)==HUMAN_OVERSHIRT && !duty;
    let v=178;if open {v=310;}
    let x=hu_width(p,v);let y=hu_cloth_y(p,0,v)/100;let z=hu_front_cloth(p,0,v)/100;
    if open {hu_patch(p,b,1,0,v+24,0,0,371,339,1244,206);}
    else {hu_band(p,b,-48,v+61,9,2);}
    if !hu_put(p,130+28*open,HUMAN_CHEST_JOINT,hu_bottom,1) {return 0;}
    let dye=hu_gear;if !duty {dye=hu_leather;}
    if open {hu_patch(p,b,1,v-33,v+35,0,0,337,337,1720,214);}
    else {hu_band(p,b,v-51,v+53,20,2);}
    if !hu_put(p,131+28*open,HUMAN_CHEST_JOINT,dye,1) {return 0;}
    if !open {z=z+5;}
    hu_case(b,0,y,z+22,36,24,7,0,0);
    if !hu_put(p,132,HUMAN_CHEST_JOINT,hu_zip,1) {return 0;}
    hu_case(b,0,y,z+29,28,17,5,0,0);
    if !hu_put(p,133,HUMAN_CHEST_JOINT,dye,1) {return 0;}
    hu_case(b,-13,y,z+35,18,4,3,0,0);
    if !hu_put(p,134,HUMAN_CHEST_JOINT,hu_silver,1) {return 0;}
    if !duty {return 1;}
    let s= -1;
    while s<=1 {
        hu_case(b,s*x*84/100,y-15,hu_front_cloth(p,s*822,v)/100+44,46,74,31,s*42200,s*7610);
        hu_case(b,s*x*49/100,y-8,hu_front_cloth(p,s*460,v)/100+39,30,51,26,s*17600,0);
        hu_case(b,s*x*66/100,y,-hu_side_depth(p,v)*84/100-27,45,46,31,-s*34000,0);
        s=s+2;
    }
    if !hu_put(p,135,HUMAN_CHEST_JOINT,hu_gear,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_case(b,s*(x*84/100+19),y+18,hu_front_cloth(p,s*822,v)/100+63,48,30,13,s*42200,s*7610);
        hu_case(b,s*(x*49/100+9),y+16,hu_front_cloth(p,s*460,v)/100+63,31,20,8,s*17600,0);
        hu_case(b,s*57,y,z+17,10,35,10,s*16000,0);
        s=s+2;
    }
    if !hu_put(p,136,HUMAN_CHEST_JOINT,hu_binding,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_ball(b,s*(x*84/100+27),y+9,hu_front_cloth(p,s*822,v)/100+75,6,6,5,8);
        hu_ball(b,s*(x*49/100+10),y+10,hu_front_cloth(p,s*460,v)/100+72,5,5,4,8);
        s=s+2;
    }
    if !hu_put(p,137,HUMAN_CHEST_JOINT,hu_buckle,1) {return 0;}
    s= -1;
    while s<=1 {
        hu_bound_edge(b,s*(x*84/100+27),y+18,hu_front_cloth(p,s*822,v)/100+73,42,27,s*42200,171);
        hu_bound_edge(b,s*(x*49/100+11),y+16,hu_front_cloth(p,s*460,v)/100+72,26,17,s*17600,154);
        s=s+2;
    }
    return hu_put(p,138,HUMAN_CHEST_JOINT,hu_webbing,1);
}
// A bag's hardware is authored in a single local frame. Only the carrying
// strap and mounting transform need to change with the wearer's build.
fn hu_bag_mount(p,slot,x,y,z,yaw,roll) {
    let e=load64(p);let node=load64(hu_slot(p,slot));
    return engine_position(e,node,x,y,z) && engine_rotation(e,node,0,yaw,roll);
}
fn hu_sling(p,b) {
    let vest=human_get(p,HUMAN_VEST);let pad=1750+vest*6840;
    let v=412;let x= -hu_width(p,v)*352/1000;
    let y=hu_cloth_y(p,0,v)/100;let z=hu_front_cloth(p,-386,v)/100+pad/100+23;
    hu_shoulder_strap(p,b,121,-891,98,173,834,101,627,105,pad,554);
    hu_patch(p,b,-1,91,173,0,0,948,946,pad,434);
    if !hu_put(p,139,HUMAN_CHEST_JOINT,hu_gear,1) {return 0;}
    hu_trim(p,b,1,-819,121,706,942,121,pad+567);
    hu_trim(p,b,1,-961,121,545,942,124,pad+563);
    if !hu_put(p,140,HUMAN_CHEST_JOINT,hu_webbing,1) {return 0;}
    let u=303;let at=799;
    let bx=hu_width(p,at)*u/1000;let by=hu_cloth_y(p,u,at)/100;
    let bz=hu_front_cloth(p,u,at)/100+pad/100;
    hu_case(b,bx,by,bz+8,31,24,7,9000,-38100);
    hu_case(b,bx-31,by-43,bz+12,32,12,7,9000,-38100);
    if !hu_put(p,141,HUMAN_CHEST_JOINT,hu_buckle,1) {return 0;}
    hu_case(b,bx+2,by,bz+15,23,17,5,9000,-38100);
    if !hu_put(p,142,HUMAN_CHEST_JOINT,hu_binding,1) {return 0;}
    hu_case(b,0,0,0,131,72,37,0,0);
    hu_case(b,3,-7,34,118,54,22,0,0);
    if !hu_put(p,143,HUMAN_CHEST_JOINT,hu_gear,0) {return 0;}
    hu_curve(b,1,8,15,7,6,0,-107,25,46,0,35,70,111,24,46);
    hu_curve(b,1,8,15,6,5,0,-117,60,28,0,72,47,118,57,26);
    hu_curve(b,1,8,15,5,5,0,-106,-49,48,0,-65,65,112,-47,43);
    hu_case(b,97,-14,54,14,22,6,0,0);
    if !hu_put(p,144,HUMAN_CHEST_JOINT,hu_binding,0) {return 0;}
    hu_cord(b,2,-109,29,50,0,38,77,112,29,48);
    hu_cord(b,2,-116,64,28,0,78,49,116,62,27);
    hu_case(b,67,13,64,5,17,4,0,-11100);
    hu_case(b,-92,54,40,4,13,3,0,-8400);
    if !hu_put(p,145,HUMAN_CHEST_JOINT,hu_zip,0) {return 0;}
    hu_bound_edge(b,3,-7,54,109,47,0,189);
    hu_bound_edge(b,0,0,35,122,67,0,243);
    if !hu_put(p,156,HUMAN_CHEST_JOINT,hu_webbing,0) || !hu_bag_mount(p,156,x,y,z,-17000,32900) {return 0;}
    let j=143;while j<=145 {
        if !hu_bag_mount(p,j,x,y,z,-17000,32900) {return 0;}
        j=j+1;
    }
    return 1;
}

// Midpoints between successive guides are shared by both adjacent
// quadratics. The width vector turns smoothly along the whole handle.
fn hu_tote_handle(p,b,x,y,z) {
    let sh= -hu_sh(p)+41;let pad=human_get(p,HUMAN_VEST)*29;
    let top=hu_shoulder_top(p,sh*100)/100+8+pad;
    let d=hu_side_depth(p,991)+pad;
    let out= -hu_sh(p)-hu_arm_r(p)-hu_loose(p)-47;
    let q=b+224;
    en_vec(q,x+15,y+126,z+65);
    en_vec(q+24,out-28,y/2-78,6);
    en_vec(q+48,out+8,y/2+53,99);
    en_vec(q+72,out+39,-45,d+16);
    en_vec(q+96,sh,-23,d-1);
    en_vec(q+120,sh+3,top+6,10);
    en_vec(q+144,sh,-9,-d+18);
    en_vec(q+168,sh-23,-45,-d-19);
    en_vec(q+192,sh-90,y/2,-d-41);
    en_vec(q+216,x-32,y+126,z-82);
    hu_grid(b,12);let i=1;
    while i<=8 {
        let c=q+i*24;
        let x1=game_x(c)*100;let y1=game_y(c)*100;let z1=game_z(c)*100;
        let f=500;if i==1 {f=1000;}
        let x0=hu_mix(x1,game_x(c-24)*100,f);let y0=hu_mix(y1,game_y(c-24)*100,f);let z0=hu_mix(z1,game_z(c-24)*100,f);
        f=500;if i==8 {f=1000;}
        let x2=hu_mix(x1,game_x(c+24)*100,f);let y2=hu_mix(y1,game_y(c+24)*100,f);let z2=hu_mix(z1,game_z(c+24)*100,f);
        let k=0;
        while k<8+(i==8) {
            let t=125*k;
            hu_sweep_row(b,0,hu_quad(x0,x1,x2,t),hu_quad(y0,y1,y2,t),hu_quad(z0,z1,z2,t),
                hu_mix(x1-x0,x2-x1,t),hu_mix(y1-y0,y2-y1,t),hu_mix(z1-z0,z2-z1,t),1640,477);
            k=k+1;
        }
        i=i+1;
    }
    return hu_finish(b);
}
fn hu_tote(p,b) {
    let x= -hu_sh(p)-142;let y= -hu_length(p)-26;let z= -138;
    hu_tote_handle(p,b,x,y,z);
    if !hu_put(p,146,HUMAN_CHEST_JOINT,hu_canvas,1) {return 0;}
    hu_grid(b,36);let j=0;
    while j<=23 {
        let w=136-hu_bump(j-22,10)*13/1000;let depth=42+hu_bump(j-6,13)*21/1000;
        if j==0 {w=0;depth=0;}
        let row=hu_section(b,0,(j*14-168)*100,0,w*100,depth*100,954);
        hu_fold(b,row,j,17,4);j=j+1;
    }
    hu_ring(b,151,121,39,0);hu_ring(b,127,116,36,0);hu_ring(b,92,0,0,0);hu_finish(b);
    if !hu_put(p,147,HUMAN_CHEST_JOINT,hu_canvas,0) {return 0;}
    hu_curve(b,1,6,14,3,3,0,-118,134,32,0,132,67,118,134,32);
    hu_curve(b,1,6,14,3,3,0,-117,-132,50,0,-141,88,117,-132,50);
    hu_curve(b,0,6,14,3,3,0,-127,-133,41,-142,0,44,-112,141,33);
    if !hu_put(p,148,HUMAN_CHEST_JOINT,hu_thread,0) {return 0;}
    j=0;
    while j<3 {
        hu_grid(b,8);let k=0;
        while k<=29 {
            let tx=k*8-116;let dy=fixed3_sin(k*18700+j*14000)/138000;
            hu_sweep_row(b,1,tx*100,(-68+j*24+dy)*100,6820-tx*tx/10,1000,0,0,835,361);
            k=k+1;
        }
        hu_finish(b);j=j+1;
    }
    if !hu_put(p,149,HUMAN_CHEST_JOINT,hu_accent,0) {return 0;}
    j=147;
    while j<=149 {
        if !hu_bag_mount(p,j,x,y,z,-43200,-7600) {return 0;}
        j=j+1;
    }
    return 1;
}
fn hu_bag(p,b) {
    if !hu_clear(p,139,149) || !hu_hide(p,156) {return 0;}
    if human_get(p,HUMAN_BAG)==HUMAN_SLING {return hu_sling(p,b);}
    if human_get(p,HUMAN_BAG)==HUMAN_TOTE {return hu_tote(p,b);}
    return 1;
}
fn hu_kit(p,b,bits) {
    if !hu_wristwear(p,b,bits) {return 0;}
    let top=bits&(255|(1<<HUMAN_TOP));
    if (top || bits&(1<<HUMAN_JEWELLERY)) && !hu_pendant(p,b) {return 0;}
    if (top || bits&(1<<HUMAN_VEST)) && !hu_vest(p,b) {return 0;}
    if (top || bits&(1<<HUMAN_BELT)) && !hu_belt(p,b) {return 0;}
    if (top || bits&((1<<HUMAN_BAG)|(1<<HUMAN_VEST))) && !hu_bag(p,b) {return 0;}
    return 1;
}

fn hu_glove(p,b,index,slot,s) {
    if !human_get(p,HUMAN_GLOVES) {return hu_hide(p,slot+21) && hu_hide(p,slot+25);}
    hu_grid(b,16);
    hu_ring(b,-98,21,40,1);hu_ring(b,-94,25,44,2);hu_ring(b,-79,26,47,2);
    hu_ring(b,-52,32,49,1);hu_ring(b,-30,29,44,1);
    hu_ring(b,1,33,41,1);hu_ring(b,14,32,38,0);hu_ring(b,16,23,27,0);hu_finish(b);
    hu_ball(b,-s*11,-46,27,19,30,20,12);
    hu_digits(p,b,s,1);
    if !hu_put(p,slot+21,index+2,hu_gear,0) {return 0;}
    hu_case(b,26*s,-47,0,8,23,32,0,-s*4700);
    hu_case(b,29*s,-1,0,7,12,34,0,0);
    let i=0;
    while i<4 {hu_ball(b,24*s,-76,30-i*19,7,12,9,8);i=i+1;}
    if !hu_put(p,slot+25,index+2,hu_binding,0) {return 0;}
    let scale=hu_hand_scale(p);let e=load64(p);
    return engine_scale(e,load64(hu_slot(p,slot+21)),scale) && engine_scale(e,load64(hu_slot(p,slot+25)),scale);
}
fn hu_watch(p,b,index,slot) {
    if !human_get(p,HUMAN_WATCH) {return hu_clear(p,slot+26,slot+27);}
    let y= -hu_fore(p)+31;
    let r=hu_h(p)*16/1000+hu_bulk(p)/4+10;
    if !hu_short(p) && !hu_rolled(p) && human_get(p,HUMAN_TOP)!=HUMAN_FLIGHT {r=r+hu_loose(p);}
    hu_grid(b,20);hu_ring(b,y-14,r-9,r-9,0);hu_ring(b,y-13,r+1,r+3,0);
    hu_ring(b,y+13,r+1,r+3,0);hu_ring(b,y+14,r-8,r-8,0);hu_finish(b);
    let x=r*53/100;let z=r*84/100;
    hu_oval(b,x*100,y*100,z*100,2220,2410,1480,20);
    if !hu_put(p,slot+26,index+1,hu_binding,1) {return 0;}
    hu_grid(b,8);let j=0;
    while j<=24 {
        let u=fixed3_sin(j*15000);let v=fixed3_cos(j*15000);
        hu_sweep_row(b,2,x*100+530+u/661,y*100+v/537,z*100+860-u/946,v,-u,-v*6/10,233,260);j=j+1;
    }
    hu_finish(b);
    hu_cord(b,1,x-9,y+6,z+20,x+5,y,z+16,x+6,y+11,z+15);
    return hu_put(p,slot+27,index+1,hu_silver,1);
}
// Wrapped sleeve insignia. The bottom edge comes to a shallow point.
fn hu_patch_shield(b,r,s,center,w,h,d) {
    hu_grid(b,24);let j=0;
    while j<=8 {
        let row=hu_row(b);let i=0;
        while i<24 {
            let outer=i<12;let k=i;if !outer {k=23-i;}
            let t=(k*2-11)*1000/11;
            let a=51300*s+t*w;let radius=r+d+3*outer;
            let y=center-h+2*h*j/8+game_abs(t)*(8-j)/450;
            en_vec(row+24*i,fixed3_sin(a)*radius/10000,y*100,fixed3_cos(a)*(radius+7)/10000);
            i=i+1;
        }
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_sleeve_detail(p,b,index,slot,s) {
    let style=human_get(p,HUMAN_TOP);
    let r=hu_arm_r(p)+hu_loose(p);let y= -hu_upper(p)*334/1000;
    if !hu_clear(p,slot+28,slot+31) || (s>0 && !hu_hide(p,154)) {return 0;}
    if style==HUMAN_UNIFORM {
        hu_patch_shield(b,r,s,y,36,49,9);
        if !hu_put(p,slot+28,index,hu_badge,1) {return 0;}
        hu_patch_shield(b,r,s,y,31,43,13);
        if !hu_put(p,slot+29,index,hu_rib,1) {return 0;}
        let x=(r+23)*78/100;let z=(r+31)*62/100;
        hu_case(b,x*s,y+2,z,7,20,5,51300*s,0);
        hu_case(b,x*s,y+21,z+1,12,6,6,51300*s,0);
        hu_curve(b,1,6,8,3,3,0,s*(x-18),y-13,z+19,s*(x+6),y-26,z+6,s*(x+15),y-13,z-19);
        hu_ball(b,s*x,y+32,z,6,6,6,8);
        return hu_put(p,slot+30,index,hu_badge,1);
    }
    if style==HUMAN_FLIGHT && s>0 {
        let x=r*72/100;let z=r*81/100;
        hu_case(b,x,y,z,53,64,14,43800,0);
        hu_case(b,x+7,y+45,z+8,54,23,14,43800,0);
        if !hu_put(p,154,index,hu_rib,1) {return 0;}
        hu_case(b,x+4,y,z+23,4,50,5,43800,0);
        hu_case(b,x+8,y+26,z+27,6,14,5,43800,0);
        return hu_put(p,slot+31,index,hu_zip,1);
    }
    return 1;
}
fn hu_wristwear(p,b,bits) {
    let s= -1;let index=5;let slot=32;
    while s<=1 {
        if bits&(255|(1<<HUMAN_GLOVES)) && !hu_glove(p,b,index,slot,s) {return 0;}
        if bits&(255|(1<<HUMAN_TOP)|(1<<HUMAN_WATCH)) && s>0 && !hu_watch(p,b,index,slot) {return 0;}
        if bits&(255|(1<<HUMAN_TOP)) && !hu_sleeve_detail(p,b,index,slot,s) {return 0;}
        s=s+2;index=index+6;slot=slot+32;
    }
    return 1;
}
