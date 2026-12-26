// A director source is a sequence of verified flight trials. Preserve the
// individual clocks so a restart never sweeps the camera across the course.
import "../../libs/cinema/director.flex";
import "take.flex";

global ORB_DIRECTOR_PROTOCOL=0x315249445442524f; // ORBTDIR1
global ORB_DIRECTOR_WINDOW_PROTOCOL=0x325249445442524f; // ORBTDIR2
global ORB_DIRECTOR_TICKS=3600; // Fixed window in ORBTDIR1 files.
global ORB_DIRECTOR_DEFAULT_SECONDS=30;
// Even one restart per tick must fit the timeline's 16,384 channels.
global ORB_DIRECTOR_MAX_SECONDS=120;

fn director_history_seconds(seconds) {
    if seconds<1 || seconds>ORB_DIRECTOR_MAX_SECONDS {return 0;}
    return cine_history(seconds*120,2048);
}
fn director_history() {return director_history_seconds(ORB_DIRECTOR_DEFAULT_SECONDS);}
fn director_tick(h,s) {
    return cine_history_push(h,load64(s+48),load64(s+80),pilot_checksum(s));
}
// Playback can skip hundreds of ticks between displayed frames. Copy the
// already validated input packets, including every skipped control sample.
fn director_played(h,data,before,after) {
    while before<after {
        let p=data+64+24*before;before=before+1;
        if !cine_history_push(h,before,load64(p+16),load64(p+8)) {return 0;}
    }
    return 1;
}
// Keep ordinary flights and the default series byte-compatible. In a
// custom series, split the eight-byte header into two u32 tick counts.
// The stored window lets the reader check preroll against the exact cut.
fn director_reel(h) {
    if !h {return 0;}
    let series=ORB_DIRECTOR_PROTOCOL;
    if load64(h)!=ORB_DIRECTOR_TICKS {series=ORB_DIRECTOR_WINDOW_PROTOCOL;}
    let r=cine_history_snapshot(h,120,PILOT_PROTOCOL,series);
    if r && load64(game_replay_bytes(r)+8)==ORB_DIRECTOR_WINDOW_PROTOCOL {
        bytes_store32(game_replay_bytes(r)+68,load64(h));
    }
    return r;
}
fn director_snapshot(h,path) {
    let r=director_reel(h);
    if !r {return 0;}
    let ok=pilot_record_save(r,path);cine_record_free(r);return ok;
}

// 0 run count, 8 visible ticks, 16 allocation bytes.
// 24.. runs [first visible tick, exclusive end tick, hidden ticks, take].
fn director_run(src,index) {return src+24+32*index;}
fn director_source_close(src) {
    if src {
        let i=0;
        while i<load64(src) {pilot_take_close(load64(director_run(src,i)+24));i=i+1;}
        syscall(11,src,load64(src+16),0,0,0,0);
    }
    return 0;
}
fn director_source_decode(data,n) {
    if !data || n<88 || n>72+96*120*ORB_DIRECTOR_MAX_SECONDS+24*2048 {return 0;}
    let reader=0;let runs=1;let skip=0;let window=ORB_DIRECTOR_TICKS;
    let protocol=load64(data+8);
    if protocol==ORB_DIRECTOR_PROTOCOL || protocol==ORB_DIRECTOR_WINDOW_PROTOCOL {
        runs=load64(data+32);skip=load64(data+64);
        if protocol==ORB_DIRECTOR_WINDOW_PROTOCOL {
            skip=bytes_load32(data+64);window=bytes_load32(data+68);
            if window<120 || window>120*ORB_DIRECTOR_MAX_SECONDS || window%120 {return 0;}
        }
        if runs<1 || runs>window || load64(data+16)!=120 ||
           load64(data+24)!=8 || skip<0 || skip>=2048 || load64(data+48) {return 0;}
        reader=game_replay_open(data,n,protocol);if !reader {return 0;}
    }
    let preroll=skip;
    let bytes=24+32*runs;let src=alloc(bytes);
    if src<=0 {return cine_player_free(reader);}
    store64(src+16,bytes);let i=0;let ok=1;
    while i<runs && ok {
        let p=data;let len=n;
        if reader {
            if game_replay_tick_flags(reader,i)!=GAME_REPLAY_EVENT {ok=0;}
            p=game_replay_tick_data(reader,i);len=game_replay_tick_bytes(reader,i);
        }
        let a=pilot_take_decode(p,len);
        if !a || load64(a+8)<=skip || load64(src+8)+load64(a+8)-skip>window {
            pilot_take_close(a);ok=0;
        }else {
            let r=director_run(src,i);let first=load64(src+8);let end=first+load64(a+8)-skip;
            sc_v(r,first,end,skip);store64(r+24,a);store64(src+8,end);
            skip=0;i=i+1;store64(src,i);
        }
    }
    cine_player_free(reader);
    if !ok || (preroll && load64(src+8)!=window) {
        return director_source_close(src);
    }
    return src;
}
fn director_source_open(path) {
    let mark=h_mark();let data=h_read(path);
    let src=director_source_decode(data,h_file_size);h_reset(mark);return src;
}
// All edit boundaries use the same rounding of the absolute tick clock.
fn director_ms(tick) {return (tick*1000+60)/120;}
fn director_run_at(src,ms) {
    if !src || ms<0 || ms>director_ms(load64(src+8)) {return 0;}
    let lo=0;let hi=load64(src)-1;
    while lo<hi {
        let mid=(lo+hi)/2;
        if ms<director_ms(load64(director_run(src,mid)+8)) {hi=mid;}
        else {lo=mid+1;}
    }
    return director_run(src,lo);
}
fn director_local_us(run,source_us) {
    let start=director_ms(load64(run))*1000;
    let length=director_ms(load64(run+8))*1000-start;
    let first=cine_frame_us(load64(run+16),120,1);
    let count=load64(load64(run+24)+8);
    let end=cine_frame_us(count,120,1);let last=cine_frame_us(count-1,120,1);
    let t=first+gas_min(length,gas_max(0,source_us-start));
    // Applying a small duration correction to the whole run would move
    // every gate decision. Keep exact 120 Hz time up to the final tick,
    // then absorb the edit's sub-ms rounding error with a smoothstep.
    if t>last {
        let u=pilot_ease(t-last,first+length-last);
        t=t+cine__round((end-first-length)*u,65536);
    }
    return t;
}
