import "replica.flex";

// Reusable top-down multiplayer view policy. No module-level state.
// Maps world X/Z millimetres onto a 1200 x 640 logical arena at 10 mm/px
// (600 + x/10, 320 + z/10), keeping 0.1 px precision for smooth display.
// Remote players interpolate between snapshots; non-player objects stay
// authoritative so teleports and pickups never slide across the arena.
//
// Handle layout (80 bytes):
//   0: item_count, 8: player_count, 16: local_id, 24: local_score,
//   32: local_color, 40: items_ptr, 48: track_ptr, 56: frame_seq,
//   64: last_now, 72: reserved
//
// Display item layout (10 signed 64-bit words = 80 bytes):
//   0: role (1=remote player, 2=local player, 3=target star, 4=other object)
//   1: id, 2: kind, 3: sx10 (screen x * 10), 4: sy10 (screen y * 10),
//   5: heading (millidegrees, 0=north, 90000=east), 6: color (0xRRGGBB),
//   7: value (game_entity_value), 8: speed (0..1000), 9: pulse (0..1000)

fn game_online_view_width() {return 1200;}
fn game_online_view_height() {return 640;}
fn game_online_view_stride() {return 10;}

fn game_online_color(id) {
    let i=(id-1)%8;
    if i<0 {i=i+8;}
    if i==0 {return 0x4ce8ff;}
    if i==1 {return 0xff6b9d;}
    if i==2 {return 0x7cf57a;}
    if i==3 {return 0xb58cff;}
    if i==4 {return 0xff9457;}
    if i==5 {return 0x3ef0c5;}
    if i==6 {return 0x7aa8ff;}
    return 0xffe67a;
}

fn gview_object_color(kind) {
    if kind==2 {return 0xffc947;}
    let i=(kind-3)%4;
    if i<0 {i=i+4;}
    if i==0 {return 0x64d2ff;}
    if i==1 {return 0xc792ff;}
    if i==2 {return 0x5cf2c7;}
    return 0xff8a7a;
}

fn gview_abs(v) {if v<0 {return -v;}return v;}
fn gview_clamp(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}

fn gview_wrap_angle(a) {
    a=a%360000;
    if a<0 {a=a+360000;}
    return a;
}

// Integer atan2(dx, -dy) in millidegrees (0=north, 90000=east).
fn gview_heading(dx,dy) {
    let ux=dx;let uy= -dy;
    let ax=gview_abs(ux);let ay=gview_abs(uy);
    if !ax && !ay {return 0;}
    let mn=ax;let mx=ay;
    if ax>ay {mn=ay;mx=ax;}
    let t=mn*1000/mx;
    let a=t*45+t*(1000-t)*16/1000;
    let q=a;
    if ax>ay {q=90000-a;}
    if uy>=0 && ux>=0 {return q;}
    if uy<0 && ux>=0 {return 180000-q;}
    if uy<0 && ux<0 {return 180000+q;}
    return gview_wrap_angle(360000-q);
}

fn gview_turn(cur,target,alpha) {
    let d=(target-cur)%360000;
    if d>180000 {d=d-360000;}
    if d< -180000 {d=d+360000;}
    return gview_wrap_angle(cur+d*alpha/1000);
}

// Cosmetic per-entity tracker: 64 slots x 72 bytes.
//   0: id, 8: kind, 16: prev_sx10, 24: prev_sy10, 32: prev_value,
//   40: heading, 48: speed, 56: pulse_end, 64: last_frame
fn game_online_view() {
    let v=gnet_zero(alloc(80+64*72+256*80),80+64*72);
    store64(v+32,game_online_color(1));
    store64(v+40,v+80+64*72);
    store64(v+48,v+80);
    return v;
}

fn game_online_view_reset(v) {
    if !v {return 0;}
    store64(v,0);store64(v+8,0);store64(v+16,0);store64(v+24,0);
    store64(v+32,game_online_color(1));
    store64(v+56,0);store64(v+64,0);
    gnet_zero(load64(v+48),64*72);
    return 1;
}

fn game_online_view_items(v) {if !v {return 0;}return load64(v+40);}
fn game_online_view_players(v) {if !v {return 0;}return load64(v+8);}
fn game_online_view_score(v) {if !v {return 0;}return load64(v+24);}
fn game_online_view_color(v) {if !v {return 0;}return load64(v+32);}

fn gview_fraction(last_snapshot,now) {
    if last_snapshot<=0 {return 1000000;}
    let hz=game_online_hz();let period=game_online_period();
    if hz<=0 || period<=0 {return 1000000;}
    let span=period*1000000/hz;
    if span<=0 {return 1000000;}
    let elapsed=now-last_snapshot;
    if elapsed<=0 {return 0;}
    if elapsed>=span {return 1000000;}
    return elapsed*1000000/span;
}

fn gview_find_slot(v,id,kind,prev_frame) {
    let base=load64(v+48);
    let i=0;let free=0;
    while i<64 {
        let s=base+i*72;
        let sid=load64(s);
        if sid==id && load64(s+8)==kind {return s;}
        if !free && (!sid || load64(s+64)<prev_frame) {free=s;}
        i=i+1;
    }
    return free;
}

fn gview_emit(v,role,id,kind,sx10,sy10,yaw,color,value,now,dt) {
    let n=load64(v);
    if n>=256 {return 0;}
    let frame=load64(v+56);
    let slot=gview_find_slot(v,id,kind,frame-1);
    let heading=gview_wrap_angle(yaw);
    let speed=0;
    let pulse=0;
    if slot {
        let existing=load64(slot)==id && load64(slot+8)==kind && load64(slot+64)==frame-1;
        if !existing {
            store64(slot,id);store64(slot+8,kind);
            store64(slot+16,sx10);store64(slot+24,sy10);
            store64(slot+32,value);store64(slot+40,heading);
            store64(slot+48,0);
            if kind>=2 && frame>1 {store64(slot+56,now+420000);}
            else {store64(slot+56,0);}
            store64(slot+64,frame);
        } else {
            let dx=sx10-load64(slot+16);let dy=sy10-load64(slot+24);
            let dist=gview_abs(dx)+gview_abs(dy);
            let prev_val=load64(slot+32);
            if kind==1 {
                if value!=prev_val {store64(slot+56,now+480000);}
            } else if value!=prev_val || dist>120 {
                store64(slot+56,now+420000);
            }
            speed=load64(slot+48);
            heading=load64(slot+40);
            if yaw!=0 {
                heading=gview_wrap_angle(yaw);
            } else if dist>4 && dist<2500 {
                let target_h=gview_heading(dx,dy);
                if speed<80 {heading=target_h;}
                else {heading=gview_turn(heading,target_h,gview_clamp(dt/35,180,1000));}
            }
            if dist>4 && dist<2500 {
                speed=gview_clamp(speed+gview_clamp(dt/45,120,1000),0,1000);
            } else {
                speed=gview_clamp(speed-gview_clamp(dt/150,1,1000),0,1000);
            }
            store64(slot+16,sx10);store64(slot+24,sy10);
            store64(slot+32,value);store64(slot+40,heading);
            store64(slot+48,speed);store64(slot+64,frame);
        }
        let pend=load64(slot+56);
        if pend>now {pulse=gview_clamp((pend-now)*1000/480000,0,1000);}
    }
    let p=load64(v+40)+n*80;
    store64(p,role);store64(p+8,id);store64(p+16,kind);
    store64(p+24,sx10);store64(p+32,sy10);store64(p+40,heading);
    store64(p+48,color);store64(p+56,value);
    store64(p+64,speed);store64(p+72,pulse);
    store64(v,n+1);
    return 1;
}

fn game_online_view_update(v,c,last_snapshot,now) {
    if !v || !c || !game_client_self(c) {
        if v {store64(v,0);store64(v+8,0);store64(v+16,0);store64(v+24,0);}
        return 0;
    }
    let last_now=load64(v+64);
    let dt=16667;
    if last_now>0 && now>last_now {dt=gview_clamp(now-last_now,1000,100000);}
    store64(v+64,now);
    store64(v+56,load64(v+56)+1);
    store64(v,0);

    let count=game_client_count(c);
    let frac=gview_fraction(last_snapshot,now);
    let players=0;

    // Pass 1: generic non-player objects (kind > 2), authoritative.
    let i=0;
    while i<count {
        let e=game_client_entity(c,i);
        let kind=game_entity_kind(e);
        if kind>2 {
            gview_emit(v,4,game_entity_id(e),kind,6000+game_entity_x(e),3200+game_entity_z(e),
                game_entity_yaw(e),gview_object_color(kind),game_entity_value(e),now,dt);
        }
        i=i+1;
    }

    // Pass 2: target gold stars (kind == 2), authoritative.
    i=0;
    while i<count {
        let e=game_client_entity(c,i);
        if game_entity_kind(e)==2 {
            gview_emit(v,3,game_entity_id(e),2,6000+game_entity_x(e),3200+game_entity_z(e),
                game_entity_yaw(e),0xffc947,game_entity_value(e),now,dt);
        }
        i=i+1;
    }

    // Pass 3: remote players (i > 0, kind == 1), interpolated between snapshots.
    i=count;
    while i>1 {
        i=i-1;
        let e=game_client_entity(c,i);
        if game_entity_kind(e)==1 {
            players=players+1;
            let id=game_entity_id(e);
            gview_emit(v,1,id,1,
                6000+game_client_lerp(c,i,0,frac),3200+game_client_lerp(c,i,2,frac),
                game_client_lerp(c,i,3,frac),game_online_color(id),game_entity_value(e),now,dt);
        }
    }

    // Pass 4: local predicted player on top.
    let local=game_client_local(c);
    if local && game_entity_kind(local)==1 {
        players=players+1;
        let id=game_entity_id(local);
        let color=game_online_color(id);
        let score=game_entity_value(local);
        store64(v+16,id);store64(v+24,score);store64(v+32,color);
        gview_emit(v,2,id,1,6000+game_entity_x(local),3200+game_entity_z(local),
            game_entity_yaw(local),color,score,now,dt);
    } else {
        store64(v+16,0);store64(v+24,0);
    }

    store64(v+8,players);
    return load64(v);
}
