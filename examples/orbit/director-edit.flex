// Offline edit decisions use only the verified 120 Hz flight, never the
// display rate, input polling cadence or previous camera position.
import "director-replay.flex";

fn director_rig(name) {
    if h_equal(name,"chase") {return 0;}
    if h_equal(name,"wing") {return 1;}
    if h_equal(name,"orbit") {return 2;}
    if h_equal(name,"crane") {return 3;}
    if h_equal(name,"lead") {return 4;}
    return -1;
}
fn director_angle(rig) {
    if rig==1 {return "wing";}
    if rig==2 {return "orbit";}
    if rig==3 {return "crane";}
    if rig==4 {return "lead";}
    return "chase";
}
fn director_end(q) {
    let c=cine_cut_at(q,cine_cut_count(q)-1);
    if !c {return 0;}return load64(c+8);
}
fn director_last_angle(q) {return cine_shot(cine_cut_at(q,cine_cut_count(q)-1));}

// Up to eight gates, the strongest turn and an optional module rupture.
// Each candidate holds source ms, priority and preferred camera. A scrape
// at the actual crossing plane outranks an easy pass. Terminal events,
// the station gate and a hard bank get their own weight.
fn director_events(run,events,impact) {
    let take=load64(run+24);let s=load64(take+16);let n=0;
    let first=load64(run+16);let i=first+1;let turn=0;let bank=0;
    while i<=load64(take+8) {
        let p=take+32+80*i;let before=p-80;
        let ms=director_ms(load64(run)+i-first);
        let lateral=sc_length(load64(p+24),load64(p+32),0);
        if lateral>bank {bank=lateral;turn=ms;}
        if pilot_checkpoints(p)>pilot_checkpoints(before) || pilot_state(p)<0 {
            let gate=pilot_checkpoints(before);let g=pilot_gate(s,gate);
            let speed=load64(p+40);let over=load64(g+16)*120-load64(p+16);
            let x=(load64(p)-load64(p+24)*over/speed)/120-load64(g);
            let y=(load64(p+8)-load64(p+32)*over/speed)/120-load64(g+8);
            let radial=sc_length(x,y,0)*1000/(load64(g+24)-505);
            let score=400+gas_min(1200,radial)+lateral/17+(speed-3550)/18+gate*16;
            let rig=1;if x<0 {rig=2;}
            if gate==1 {score=score+368;rig=3;}
            if pilot_state(p)>0 {score=score+1120;rig=4;}
            if pilot_state(p)<0 {score=score+900;rig=0;}
            sc_v(events+n*24,ms,score,rig);n=n+1;
        }
        if impact && load64(before+16)>PILOT_IGNITION_Z*120 && load64(p+16)<=PILOT_IGNITION_Z*120 {
            sc_v(events+n*24,ms,1180,0);n=n+1;
        }
        i=i+1;
    }
    if bank>1800 {sc_v(events+n*24,turn,bank/6,2);n=n+1;}
    return n;
}
fn director_best(events,n,exclude) {
    let best=0;let i=0;
    while i<n {
        let e=events+24*i;
        if (!exclude || sc_abs(load64(exclude)-load64(e))>=2450) &&
           (!best || load64(e+8)>load64(best+8)) {best=e;}
        i=i+1;
    }
    return best;
}

// Hermite slopes are fractions of this shot per second. Match real time
// at both ends, ease down to 40% through the event and recover on exit.
// At the finish line settle into a short hold of the exact last game tick.
fn director_speed_key(track,ms,position,length,percent) {
    let slope=cine__round(percent*10*CINE_Q,length);
    return cine_key_curve(track,ms,cine__round(position*CINE_Q,length),CINE_HERMITE,slope,slope);
}
fn director_hero(q,first,last,e,finish) {
    let start=director_end(q);let length=last-first;
    let rig=load64(e+16);if director_last_angle(q)==rig {rig=(rig+2)%5;}
    let index=cine_cut_count(q);let t=cine_channel(q,index);
    let a=gas_max(0,load64(e)-first-190);let b=gas_min(length,load64(e)-first+145);
    let enter=(a*10+3)/7;let exit=enter+((b-a)*5+1)/2;
    let duration=exit+((length-b)*10+3)/7;
    if !t || !director_speed_key(t,0,0,length,100) ||
       !director_speed_key(t,enter,a,length,40) || !director_speed_key(t,exit,b,length,40) {return 0;}
    if finish {
        if !director_speed_key(t,duration,length,length,0) {return 0;}
        duration=duration+320;
    }else if b<length && !director_speed_key(t,duration,length,length,100) {return 0;}
    return cine_cut(q,start,start+duration,rig,first,last,index);
}
// Cut on the turn between gates, away from the crossing itself. Divide
// from absolute endpoints so an odd number of ms is never lost.
fn director_track(q,first,last,events,n) {
    if last<=first {return 1;}
    let shots=(last-first+1050)/2100;if !shots {shots=1;}
    let i=0;let a=first;
    while i<shots {
        let b=first+(last-first)*(i+1)/shots;
        if i+1<shots {
            let j=0;
            while j<n {
                let at=load64(events+j*24);
                if sc_abs(at-b)<210 {b=at+240;}
                j=j+1;
            }
            b=gas_min(b,last-780);
        }
        let rig=0;let prev=director_last_angle(q);
        if prev==0 || prev==3 {rig=1;}
        else if prev==1 {rig=2;}
        let start=director_end(q);
        if !cine_cut(q,start,start+b-a,rig,a,b,-1) {return 0;}
        i=i+1;a=b;
    }
    return 1;
}
fn director_run_edit(q,run,events,highlights,impact) {
    let first=director_ms(load64(run));let last=director_ms(load64(run+8));
    let n=director_events(run,events,impact);
    let e=director_best(events,n,0);let second=0;
    if !e || last-first<340 {
        if highlights {return 1;}
        return director_track(q,first,last,events,n);
    }
    if last-first>=5200 {second=director_best(events,n,e);}
    if second && load64(second)<load64(e) {let temp=e;e=second;second=temp;}
    while e {
        let a=gas_max(first,load64(e)-940);let b=gas_min(last,load64(e)+620);
        // Avoid switching viewpoints just as the previous gate goes by.
        let j=0;
        while j<n {
            let at=load64(events+j*24);
            if sc_abs(at-a)<210 && at+450<load64(e) {a=at+240;}
            j=j+1;
        }
        if !highlights {
            if a-first<850 {a=first;}
            if last-b<850 {b=last;}
            if !director_track(q,first,a,events,n) {return 0;}
        }
        let take=load64(run+24);let end=take+32+80*load64(take+8);
        if !director_hero(q,a,b,e,b==last && pilot_state(end)) {return 0;}
        first=b;e=second;second=0;
    }
    return highlights || director_track(q,first,last,events,n);
}
fn director_plan(src,highlights,impact) {
    // Reserve one shot per run plus room for tracking cuts and slow
    // passes. Keep the original allocation for default-length edits.
    let capacity=load64(src)+gas_max(64,(load64(src+8)+59)/60);
    let q=cine_sequence(capacity,8,capacity);
    if !q {return 0;}
    let mark=h_mark();let events=h_take(10*24);let i=0;let ok=1;
    while i<load64(src) && ok {
        ok=director_run_edit(q,director_run(src,i),events,highlights,impact);i=i+1;
    }
    // A very early F10 may precede the first bank or crossing.
    if !cine_cut_count(q) && ok {ok=director_run_edit(q,director_run(src,i-1),events,0,impact);}
    h_reset(mark);if !ok {cine_sequence_free(q);return 0;}return q;
}
fn director_cut_run(src,c) {return director_run_at(src,gas_min(load64(c+24),load64(c+32)));}
fn director_valid(src,q) {
    // Allow a longer history to play through at the slowest speed (20%).
    if !src || !cine_cut_count(q) || director_end(q)>gas_max(180000,5*director_ms(load64(src+8))) {return 0;}
    let i=0;let next=0;
    while i<cine_cut_count(q) {
        let c=cine_cut_at(q,i);let r=director_cut_run(src,c);
        if !r || load64(c)!=next || cine_shot(c)>4 ||
           gas_max(load64(c+24),load64(c+32))>director_ms(load64(r+8)) {return 0;}
        next=load64(c+8);i=i+1;
    }
    return 1;
}
// One-based cut numbers, zero applies to the whole edit. A speed override
// replaces only the selected automatic ramps with constant-speed playback.
fn director_recut(q,number,rig,speed) {
    if number<0 || number>cine_cut_count(q) || rig< -1 || rig>4 ||
       (speed && (speed<20 || speed>400)) {return 0;}
    let out=cine_sequence(load64(q+8),load64(q+16),load64(q+24));
    if !out {return 0;}
    let i=0;
    while i<load64(q+8) {
        cine_copy_keys(cine_channel(out,i),cine_channel(q,i));i=i+1;
    }
    let start=0;i=0;
    while i<cine_cut_count(q) {
        let c=cine_cut_at(q,i);let length=load64(c+8)-load64(c);
        let a=load64(c+24);let b=load64(c+32);let warp=load64(c+40);let angle=cine_shot(c);
        if !number || number==i+1 {
            if rig>=0 {angle=rig;}
            if speed && a!=b {length=gas_max(1,cine__round(sc_abs(b-a)*100,speed));warp= -1;}
        }
        if !cine_cut(out,start,start+length,angle,a,b,warp) {cine_sequence_free(out);return 0;}
        start=start+length;i=i+1;
    }
    return out;
}
fn director_list(src,q,fd) {
    h_print(fd,h_cat3("simulation ticks ",h_int(load64(src+8)),h_cat3("  runs ",h_int(load64(src)),"\n")));
    h_print(fd,"cut  camera  output-ms  source-ms  timing\n");
    let i=0;
    while i<cine_cut_count(q) {
        let c=cine_cut_at(q,i);let timing="linear";if load64(c+40)>=0 {timing="highlight";}
        h_print(fd,h_cat3(h_int(i+1),"  ",h_cat(director_angle(cine_shot(c)),"  ")));
        h_print(fd,h_cat3(h_int(load64(c)),"..",h_cat(h_int(load64(c+8)),"  ")));
        h_print(fd,h_cat3(h_int(load64(c+24)),"..",h_cat3(h_int(load64(c+32)),"  ",h_cat(timing,"\n"))));
        i=i+1;
    }
    h_print(fd,h_cat3("duration ms ",h_int(director_end(q)),"\n"));return 1;
}
