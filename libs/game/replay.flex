import "vector.flex";
import "loop.flex";
import "../math/fixed3.flex";

// Portable deterministic replay container ("FXRP" v1), playback transport,
// and detached spectator free-fly camera. Zero OS, GUI, or syscall imports.
global GAME_REPLAY_MAGIC=0x0000000150525846;
global GAME_REPLAY_CHECK=1;
global GAME_REPLAY_EVENT=2;

fn gr_align8(n) {return (n+7)/8*8;}
fn gr_zero(dst,bytes) {
    let i=0;
    while i+8<=bytes {store64(dst+i,0);i=i+8;}
    while i<bytes {store8(dst+i,0);i=i+1;}
    return dst;
}
fn gr_copy(dst,src,bytes) {
    let i=0;
    while i+8<=bytes {store64(dst+i,load64(src+i));i=i+8;}
    while i<bytes {store8(dst+i,load8(src+i));i=i+1;}
    return dst;
}

// Recorder layout (48 bytes):
//   0 buf, 8 cap, 16 size, 24 ticks, 32 header_end, 40 failed
fn game_replay_recorder(protocol,hz,header,header_bytes,capacity) {
    if hz<1 || hz>1000000 || header_bytes<0 || header_bytes>1048576 {return 0;}
    if header_bytes>0 && !header {return 0;}
    let header_end=64+gr_align8(header_bytes);
    let cap=capacity;
    if cap<header_end+1024 {cap=header_end+1024;}
    if cap>268435456 {
        cap=268435456;
        if cap<header_end {return 0;}
    }
    let r=alloc(48);
    let buf=alloc(cap);
    if r<=0 || buf<=0 {return 0;}
    gr_zero(buf,header_end);
    if header_bytes>0 {gr_copy(buf+64,header,header_bytes);}
    store64(buf,GAME_REPLAY_MAGIC);
    store64(buf+8,protocol);
    store64(buf+16,hz);
    store64(buf+24,header_bytes);
    store64(buf+32,0);
    store64(buf+40,0);
    store64(buf+48,0);
    store64(buf+56,0);
    store64(r,buf);
    store64(r+8,cap);
    store64(r+16,header_end);
    store64(r+24,0);
    store64(r+32,header_end);
    store64(r+40,0);
    return r;
}
fn game_replay_write(r,payload,payload_bytes,flags,checksum) {
    if !r || load64(r+40) {return 0;}
    if payload_bytes<0 || payload_bytes>1048576 || flags<0 || flags>2147483647 {
        store64(r+40,1);return 0;
    }
    if payload_bytes>0 && !payload {store64(r+40,1);return 0;}
    let rec_head=8;
    if flags&GAME_REPLAY_CHECK {rec_head=16;}
    let padded=gr_align8(payload_bytes);
    let step=rec_head+padded;
    let size=load64(r+16);
    let cap=load64(r+8);
    if size+step>cap {
        if size+step>268435456 {store64(r+40,1);return 0;}
        let next=cap;
        while next<size+step {
            if next>=134217728 {next=268435456;}
            else {next=next*2;}
        }
        let nbuf=alloc(next);
        if nbuf<=0 {store64(r+40,1);return 0;}
        gr_copy(nbuf,load64(r),size);
        store64(r,nbuf);
        store64(r+8,next);
    }
    let buf=load64(r);
    let at=buf+size;
    store64(at,payload_bytes|(flags<<32));
    let body=at+8;
    if flags&GAME_REPLAY_CHECK {
        store64(at+8,checksum);
        store64(buf+48,checksum);
        body=at+16;
    }
    if payload_bytes>0 {gr_copy(body,payload,payload_bytes);}
    if padded>payload_bytes {gr_zero(body+payload_bytes,padded-payload_bytes);}
    size=size+step;
    let ticks=load64(r+24)+1;
    store64(r+16,size);
    store64(r+24,ticks);
    store64(buf+32,ticks);
    store64(buf+56,size-load64(r+32));
    return ticks;
}
fn game_replay_bytes(r) {if !r {return 0;}return load64(r);}
fn game_replay_size(r) {if !r {return 0;}return load64(r+16);}
fn game_replay_recorded(r) {if !r {return 0;}return load64(r+24);}
fn game_replay_ok(r) {if !r {return 0;}return !load64(r+40);}

// Player layout (112 bytes):
//   0 buf, 8 size, 16 protocol, 24 hz, 32 header_bytes, 40 ticks,
//   48 offsets, 56 final_checksum, 64 cursor, 72 paused, 80 speed_index,
//   88 step_queued, 96 clock, 104 error
fn game_replay_open(buf,size,expected_protocol) {
    if !buf || size<64 {return 0;}
    if load64(buf)!=GAME_REPLAY_MAGIC {return 0;}
    let protocol=load64(buf+8);
    if expected_protocol && protocol!=expected_protocol {return 0;}
    let hz=load64(buf+16);
    let header_bytes=load64(buf+24);
    let ticks=load64(buf+32);
    let final_checksum=load64(buf+48);
    let body_bytes=load64(buf+56);
    if hz<1 || hz>1000000 || header_bytes<0 || header_bytes>1048576 ||
        ticks<0 || ticks>10000000 || body_bytes<0 {return 0;}
    let header_end=64+gr_align8(header_bytes);
    if header_end>size || body_bytes!=size-header_end {return 0;}
    let offsets=0;
    if ticks>0 {
        offsets=alloc(ticks*8);
        if offsets<=0 {return 0;}
    }
    let at=header_end;
    let i=0;
    while i<ticks {
        if at+8>size {return 0;}
        let meta=load64(buf+at);
        if meta<0 {return 0;}
        let bytes=meta&4294967295;
        let flags=(meta>>32)&4294967295;
        if bytes>1048576 {return 0;}
        let rec_head=8;
        if flags&GAME_REPLAY_CHECK {rec_head=16;}
        let step=rec_head+gr_align8(bytes);
        if at+step>size {return 0;}
        store64(offsets+i*8,at);
        at=at+step;
        i=i+1;
    }
    if at!=size {return 0;}
    let p=alloc(112);
    let clock=game_clock(hz,16);
    if p<=0 || !clock {return 0;}
    store64(p,buf);
    store64(p+8,size);
    store64(p+16,protocol);
    store64(p+24,hz);
    store64(p+32,header_bytes);
    store64(p+40,ticks);
    store64(p+48,offsets);
    store64(p+56,final_checksum);
    store64(p+64,0);
    store64(p+72,0);
    store64(p+80,3);
    store64(p+88,0);
    store64(p+96,clock);
    store64(p+104,0);
    return p;
}
fn game_replay_protocol(p) {if !p {return 0;}return load64(p+16);}
fn game_replay_hz(p) {if !p {return 0;}return load64(p+24);}
fn game_replay_header(p) {if !p {return 0;}return load64(p)+64;}
fn game_replay_header_bytes(p) {if !p {return 0;}return load64(p+32);}
fn game_replay_ticks(p) {if !p {return 0;}return load64(p+40);}
fn game_replay_final_checksum(p) {if !p {return 0;}return load64(p+56);}

fn gr_tick_record(p,index) {
    if !p || index<0 || index>=load64(p+40) {return 0;}
    return load64(p)+load64(load64(p+48)+index*8);
}
fn game_replay_tick_bytes(p,index) {
    let rec=gr_tick_record(p,index);
    if !rec {return -1;}
    return load64(rec)&4294967295;
}
fn game_replay_tick_flags(p,index) {
    let rec=gr_tick_record(p,index);
    if !rec {return 0;}
    return (load64(rec)>>32)&4294967295;
}
fn game_replay_tick_has_check(p,index) {
    return (game_replay_tick_flags(p,index)&GAME_REPLAY_CHECK)!=0;
}
fn game_replay_tick_checksum(p,index) {
    let rec=gr_tick_record(p,index);
    if !rec || !((load64(rec)>>32)&GAME_REPLAY_CHECK) {return 0;}
    return load64(rec+8);
}
fn game_replay_tick_data(p,index) {
    let rec=gr_tick_record(p,index);
    if !rec {return 0;}
    let meta=load64(rec);
    if !(meta&4294967295) {return 0;}
    if (meta>>32)&GAME_REPLAY_CHECK {return rec+16;}
    return rec+8;
}

fn game_replay_speed_value(index) {
    index=game_clamp(index,0,6);
    if index==0 {return 100;}
    if index==1 {return 250;}
    if index==2 {return 500;}
    if index==3 {return 1000;}
    if index==4 {return 2000;}
    if index==5 {return 4000;}
    return 8000;
}
fn game_replay_cursor(p) {if !p {return 0;}return load64(p+64);}
fn game_replay_set_cursor(p,tick) {
    if !p {return 0;}
    tick=game_clamp(tick,0,load64(p+40));
    store64(p+64,tick);
    store64(p+88,0);
    game_clock_reset(load64(p+96));
    return tick;
}
fn game_replay_paused(p) {if !p {return 0;}return load64(p+72);}
fn game_replay_set_paused(p,paused) {
    if !p {return 0;}
    let next=paused!=0;
    store64(p+72,next);
    return next;
}
fn game_replay_toggle_pause(p) {
    if !p {return 0;}
    return game_replay_set_paused(p,!load64(p+72));
}
fn game_replay_speed_index(p) {if !p {return 3;}return load64(p+80);}
fn game_replay_speed_milli(p) {return game_replay_speed_value(game_replay_speed_index(p));}
fn game_replay_set_speed(p,index) {
    if !p {return 3;}
    index=game_clamp(index,0,6);
    store64(p+80,index);
    return index;
}
fn game_replay_step(p,count) {
    if !p || count<=0 {return 0;}
    store64(p+72,1);
    store64(p+88,load64(p+88)+count);
    game_clock_set_alpha(load64(p+96),0);
    return load64(p+88);
}
fn game_replay_alpha(p) {
    if !p || load64(p+64)>=load64(p+40) {return 0;}
    return game_clock_alpha(load64(p+96));
}
fn game_replay_advance(p,now_us) {
    if !p {return 0;}
    let clock=load64(p+96);
    let left=load64(p+40)-load64(p+64);
    let scale=game_replay_speed_milli(p);
    if load64(p+72) || left<=0 {scale=0;}
    let due=game_advance_scaled(clock,now_us,scale);
    let queued=load64(p+88);
    if queued>0 {
        store64(p+88,0);
        game_clock_set_alpha(clock,0);
        if left<=0 {return 0;}
        return game_min(queued,left);
    }
    if left<=0 {return 0;}
    return game_min(due,left);
}
fn game_replay_commit(p) {
    if !p {return 0;}
    let cur=load64(p+64);
    let total=load64(p+40);
    if cur<total {
        cur=cur+1;
        store64(p+64,cur);
        if cur>=total {game_clock_set_alpha(load64(p+96),0);}
    }
    return cur;
}
fn game_replay_seek_plan(p,target_tick) {
    if !p {return 0;}
    let target=game_clamp(target_tick,0,load64(p+40));
    let cur=load64(p+64);
    if target==cur {return 0;}
    if target<cur {return 1;}
    return 2;
}

// Detached spectator / God-view free-fly camera (80 bytes):
//   0 x, 8 y, 16 z (mm), 24 yaw, 32 pitch (millidegrees),
//   40 speed (mm/s), 48 last_us, 56 fx, 64 fy, 72 fz (millionths)
fn gr_cam_basis(cam) {
    let yaw=load64(cam+24)%360000;
    if yaw<0 {yaw=yaw+360000;}
    let pitch=game_clamp(load64(cam+32),-85000,85000);
    store64(cam+24,yaw);
    store64(cam+32,pitch);
    let cp=fixed3_cos(pitch);
    store64(cam+56,fixed3_sin(yaw)*cp/1000000);
    store64(cam+64,fixed3_sin(pitch));
    store64(cam+72,-fixed3_cos(yaw)*cp/1000000);
    return cam;
}
fn game_freecam(x,y,z,yaw,pitch,speed) {
    let cam=alloc(80);
    if cam<=0 {return 0;}
    if speed<=0 {speed=12000;}
    game_vector(cam,x,y,z);
    store64(cam+24,yaw);
    store64(cam+32,pitch);
    store64(cam+40,speed);
    store64(cam+48,-1);
    return gr_cam_basis(cam);
}
fn game_freecam_set(cam,x,y,z,yaw,pitch) {
    if !cam {return 0;}
    game_vector(cam,x,y,z);
    store64(cam+24,yaw);
    store64(cam+32,pitch);
    return gr_cam_basis(cam);
}
fn game_freecam_look(cam,dyaw,dpitch) {
    if !cam {return 0;}
    store64(cam+24,load64(cam+24)+dyaw);
    store64(cam+32,load64(cam+32)+dpitch);
    return gr_cam_basis(cam);
}
fn game_freecam_reset_time(cam) {
    if !cam {return 0;}
    store64(cam+48,-1);
    return 0;
}
fn game_freecam_move(cam,now_us,move_mask,up_down,speed_scale_milli) {
    if !cam || now_us<0 {return 0;}
    let last=load64(cam+48);
    store64(cam+48,now_us);
    if last<0 || now_us<=last {return 0;}
    let dt=now_us-last;
    if dt>100000 {dt=100000;}
    if speed_scale_milli<0 {speed_scale_milli=0;}
    if speed_scale_milli>16000 {speed_scale_milli=16000;}
    let step=load64(cam+40)*speed_scale_milli/1000*dt/1000000;
    if step<=0 {return 0;}
    let dx=0;let dy=0;let dz=0;
    let fx=load64(cam+56);let fy=load64(cam+64);let fz=load64(cam+72);
    let yaw=load64(cam+24);
    let rx=fixed3_cos(yaw);let rz=fixed3_sin(yaw);
    if move_mask&1 {dx=dx+fx*step/1000000;dy=dy+fy*step/1000000;dz=dz+fz*step/1000000;}
    if move_mask&2 {dx=dx-fx*step/1000000;dy=dy-fy*step/1000000;dz=dz-fz*step/1000000;}
    if move_mask&4 {dx=dx-rx*step/1000000;dz=dz-rz*step/1000000;}
    if move_mask&8 {dx=dx+rx*step/1000000;dz=dz+rz*step/1000000;}
    let ud=game_clamp(up_down,-1,1);
    dy=dy+ud*step;
    game_vector(cam,
        game_clamp(load64(cam)+dx,-1000000000,1000000000),
        game_clamp(load64(cam+8)+dy,-1000000000,1000000000),
        game_clamp(load64(cam+16)+dz,-1000000000,1000000000));
    return 1;
}
fn game_freecam_target(cam,out,dist) {
    if !cam || !out {return 0;}
    return game_vector(out,
        load64(cam)+load64(cam+56)*dist/1000000,
        load64(cam+8)+load64(cam+64)*dist/1000000,
        load64(cam+16)+load64(cam+72)*dist/1000000);
}
fn game_freecam_yaw(cam) {if !cam {return 0;}return load64(cam+24);}
fn game_freecam_pitch(cam) {if !cam {return 0;}return load64(cam+32);}
fn game_freecam_fx(cam) {if !cam {return 0;}return load64(cam+56);}
fn game_freecam_fy(cam) {if !cam {return 0;}return load64(cam+64);}
fn game_freecam_fz(cam) {if !cam {return 0;}return load64(cam+72);}
