// Fixed 120 Hz flight through checkpoint planes in the station's frame.
// Positions keep their sub-millimetre remainder in 1/120 mm. Controls
// command a lateral velocity, approached with a damped response.
import "world.flex";
import "impact.flex";
global PILOT_GATES=8;
global PILOT_HULL_MM=259;
fn pilot_gate(s,i) {return s+384+32*i;}
fn pilot_place(s,i,x,y,z,r) {
    let g=pilot_gate(s,i);sc_v(g,x,y,z);store64(g+24,r);return g;
}
fn pilot_reset(s) {
    h_zero(s,128);store64(s+16,11600*120);store64(s+40,3550);return s;
}
fn pilot_create() {
    let s=alloc(672);h_assert(s>0,"flight allocation");
    pilot_place(s,0,-1170,860,5800,1830);
    pilot_place(s,1,0,0,0,2600);
    pilot_place(s,2,1720,-1010,-6200,1760);
    pilot_place(s,3,-170,-2070,-13300,1620);
    pilot_place(s,4,-2020,-290,-20800,1510);
    pilot_place(s,5,-660,1420,-27600,1430);
    pilot_place(s,6,1370,320,-34900,1360);
    pilot_place(s,7,0,-1350,-42000,1300);
    orb_station_pose(s+128,ORB_STATION_X,ORB_STATION_Y,ORB_STATION_Z);
    return pilot_reset(s);
}
fn pilot_close(s) {
    if !s {return 0;}
    breach_drop(load64(s+640));return syscall(11,s,672,0,0,0,0);
}
fn pilot_state(s) {return load64(s+64);}
fn pilot_checkpoints(s) {return load64(s+56);}
fn pilot_lateral(s,k,goal) {
    let speed=load64(s+24+k);
    let delta=goal-speed;
    speed=speed+delta/14;if sc_abs(delta)<14 {speed=goal;}
    let x=load64(s+k)+speed;
    if sc_abs(x)>120*5500 {
        speed=0;x=5500*120;if load64(s+k)<0 {x= -x;}
    }
    store64(s+k,x);store64(s+24+k,speed);return 0;
}
fn pilot_tick(s,dx,dy,boost) {
    if pilot_state(s) {return pilot_state(s);}
    store64(s+80,(dx&65535)|((dy&65535)<<16)|(boost<<32));
    pilot_lateral(s,0,dx);pilot_lateral(s,8,dy);
    let speed=load64(s+40);let target=3550+boost*2530;
    speed=speed+(target-speed)/36;store64(s+40,speed);
    let z=load64(s+16);store64(s+16,z-speed);store64(s+48,load64(s+48)+1);
    let gate=pilot_gate(s,pilot_checkpoints(s));
    if z-speed<=load64(gate+16)*120 {
        // Interpolate at the actual crossing, independent of presentation.
        let over=load64(gate+16)*120-(z-speed);
        let x=(load64(s)-load64(s+24)*over/speed)/120-load64(gate);
        let y=(load64(s+8)-load64(s+32)*over/speed)/120-load64(gate+8);
        let radius=load64(gate+24)-505;
        if x*x+y*y>radius*radius {store64(s+64,-1);}
        else {
            store64(s+56,pilot_checkpoints(s)+1);store64(s+72,load64(s+48));
            if pilot_checkpoints(s)==PILOT_GATES {store64(s+64,1);}
        }
    }
    return pilot_state(s);
}
fn pilot_auto(s) {
    if pilot_state(s) {return pilot_state(s);}
    let g=pilot_gate(s,pilot_checkpoints(s));
    let x=gas_min(3270,gas_max(-3270,(load64(g)-load64(s)/120)*4));
    let y=gas_min(3270,gas_max(-3270,(load64(g+8)-load64(s+8)/120)*4));
    return pilot_tick(s,x,y,1);
}
fn pilot_ring(w,root,gate,active,t,old,index) {
    let begin=load64(w+512);
    let mark=h_mark();let pivot=h_zero(h_take(256),256);let frame=h_zero(h_take(256),256);
    sc_v(pivot+40,mm(load64(gate)),mm(load64(gate+8)),mm(load64(gate+16)));
    sc_words(pivot+208,pivot+40,24);sc_identity(pivot+64);scene_attach(pivot,root);
    let r=load64(gate+24);let i=0;
    while i<40 {
        orb_frame(frame,pivot,i*6283185/40+t*315,r,0);
        orb_part(w,frame,2,0,0,0,67,r*79/1000,85);
        let m=3;if active {m=6;}
        orb_part(w,frame,m,-47,0,87,26,r*67/1000,14);
        if i%5==0 {
            orb_part(w,frame,11,101,0,0,79,111,135);
            orb_part(w,frame,7,167,0,137,19,65,21);
        }
        i=i+1;
    }
    let end=load64(w+512);let j=begin;
    while j<end {scene_id(load64(w+560)+j*256,327680+index);j=j+1;}
    orb_spin(w,pivot,begin,(old-t)*315);
    h_reset(mark);return 0;
}
fn pilot_ease(value,span) {
    let u=gas_min(65536,gas_max(0,value)*65536/span);
    return (u*u>>16)*(196608-2*u)>>16;
}
// Protect the whole view segment as it crosses a ring. Work in the
// station's local frame, before the rigid transform. A soft radial limit
// and an axial smoothstep keep the rig seekable even for shutter samples
// evaluated out of order. Units here are Q16 metres.
fn pilot_clear_view(w,s,ex,ey,ez,tx,ty,tz,roll,lens,reference,fstop) {
    let k=0;
    while k<PILOT_GATES {
        let g=pilot_gate(s,k);let z=mm(load64(g+16));
        let gap=gas_max(gas_min(ez,tz)-z,z-gas_max(ez,tz))-mm(235);
        if k==1 {gap=gap-mm(280);} // The station gate is deeper than a course marker.
        if gap<mm(2175) {
            let dx=ex-mm(load64(g));let dy=ey-mm(load64(g+8));
            let d=sc_length(dx,dy,0);let excess=d-mm(load64(g+24)-212);
            let edge=mm(190);
            if excess> -edge {
                if excess<edge {excess=(excess+edge)*(excess+edge)/(4*edge);}
                let slide=excess*(65536-pilot_ease(gap,mm(2175)))>>16;
                ex=ex-dx*slide/d;ey=ey-dy*slide/d;
            }
        }
        k=k+1;
    }
    // Let the lens follow a dolly move without pulsing the ship's size.
    let focus=sc_length(tx-ex,ty-ey,tz-ez);
    if reference {lens=gas_max(12000,lens*focus/mm(reference));}
    return cine_look(w,ex,ey,ez,tx,ty,tz,roll,lens,focus,fstop);
}
fn pilot_fstop(rig) {
    if rig==1 {return 183501;}
    if rig==2 {return 229376;}
    return 0;
}
fn pilot_local_view(w,s,rig,t) {
    let x=load64(s)/120;let y=load64(s+8)/120;let z=load64(s+16)/120;
    let vx=load64(s+24);let boost=load64(s+40)-3550;
    if rig==1 {
        // A tracking camera just ahead of the port wing.
        return pilot_clear_view(w,s,mm(x-1370),mm(y+290),mm(z-1320),mm(x),mm(y+40),mm(z+135),
                                73000-vx*7,34200,2014,pilot_fstop(rig));
    }else if rig==2 {
        // Move from the starboard quarter towards the hull as gates narrow.
        let a=550000+gas_min(t,10800)*155;
        let r=mm(2440)-(mm(1320)*pilot_ease(t-800,5650)>>16);
        let dx=sc_sin(a)*r>>16;let dz=sc_cos(a)*r>>16;
        return pilot_clear_view(w,s,mm(x)+dx,mm(y)+r*21/100,mm(z)+dz,mm(x),mm(y),mm(z-175),
                                -155000,38600,2570,pilot_fstop(rig));
    }else if rig==3 {
        // A high, banked tracking shot. Lower the crane towards the
        // narrow end of the course, keeping both wingtips in frame.
        let lift=2125-(1125*pilot_ease(t-850,5500)>>16);
        return pilot_clear_view(w,s,mm(x+150),mm(y+lift),mm(z+1100),mm(x),mm(y),mm(z+15),
                                -69000-vx*9,34300,2320,262144);
    }else if rig==4 {
        // Reverse tracking on the nose, below the plane of the wings.
        return pilot_clear_view(w,s,mm(x+415),mm(y-255),mm(z-1820),mm(x),mm(y+55),mm(z-55),
                                24000-vx*15,43100,1850,229376);
    }
    return pilot_clear_view(w,s,mm(x-vx/16),mm(y+405),mm(z+1900+boost/8),mm(x),mm(y+112),mm(z-930),
                            -vx*22,24700-boost,0,pilot_fstop(rig));
}
// A camera change never alters steering, time or the craft's attitude.
fn pilot_view(w,s,rig,t) {
    let root=s+128;
    h_assert(pilot_local_view(w,s,rig,t),"flight camera");
    sc_apply(w,root+64,load64(w),load64(w+8),load64(w+16));
    let k=0;
    while k<24 {
        store64(w+k,load64(w+k)+load64(root+40+k));
        let p=w+24+3*k;sc_apply(p,root+64,load64(p),load64(p+8),load64(p+16));k=k+8;
    }
    return 0;
}
fn pilot_pose(o,s) {
    sc_v(o+40,mm(load64(s)/120),mm(load64(s+8)/120),mm(load64(s+16)/120));
    sc_words(o+208,o+40,24);
    sc_euler(o+64,load64(s+32)*41,1570796-load64(s+24)*35,-load64(s+24)*176);
    return scene_attach(o,s+128);
}
fn pilot_scene_at(s,show,w,quality,prev,t,old,rig) {
    let root=s+128;let z=load64(s+16)/120;
    orbital_at(w,t,quality,old);
    if load64(s+640) {
        h_assert(pilot_impact(s,w,quality),"flight impact sample");
    }else if z>0 {
        // The real service truss, still intact at race time.
        orb_module(w,orbit_damage(show,0),quality);
    }
    let i=gas_max(0,pilot_checkpoints(s)-1);
    while i<gas_min(PILOT_GATES,pilot_checkpoints(s)+4) {
        let gate=pilot_gate(s,i);
        if i!=1 && load64(gate+16)<z+2500 {pilot_ring(w,root,gate,i==pilot_checkpoints(s),t,old,i);}
        i=i+1;
    }
    let ship=scene_instance(w,load64(show+8),0,0,0,0,mm(PILOT_HULL_MM));
    h_assert(scene_id(ship,65536) && scene_names(w,show+224,1) && pilot_pose(ship,s),"pilot pose");
    ship_exhaust(w,ship,1360+load64(s+40)-3550);
    pilot_view(w,s,rig,t);
    if prev && prev!=s {
        let mark=h_mark();let pose=h_zero(h_take(256),256);
        pilot_pose(pose,prev);
        h_assert(scene_previous(w,ship,pose+40),"flight motion");
        pilot_view(w+128,prev,rig,old);h_reset(mark);
    }else {sc_words(w+128,w,120);}
    return ship;
}
fn pilot_scene(s,show,w,quality) {
    let t=load64(s+48)*1000/120;
    return pilot_scene_at(s,show,w,quality,s,t,t,0);
}
