// A rolling history for games with one 64-bit input and simulation check
// per tick. The visible window can start mid-run. Keep enough older input
// to resimulate from reset, so a file never has to trust a saved world.
import "../game/replay.flex";
import "timeline.flex";

// 0 visible capacity, 8 maximum run, 16 total ticks, 24 run cursor,
// 32.. circular slots [run tick, input, check]. Tick zero signals a reset
// and consumes no time. Paused frames do not evict real simulation ticks.
fn cine_history(window,max_run) {
    // A nested FXRP event has a 1 MiB payload limit.
    if window<1 || window>1000000 || max_run<1 || max_run>43688 {return 0;}
    let h=alloc(32+24*(window+max_run));if h<=0 {return 0;}
    store64(h,window);store64(h+8,max_run);return h;
}
fn cine_history_free(h) {
    if !h {return 0;}
    return syscall(11,h,32+24*(load64(h)+load64(h+8)),0,0,0,0)==0;
}
fn cine_history_count(h) {
    if !h {return 0;}
    if load64(h+16)>load64(h) {return load64(h);}
    return load64(h+16);
}
fn cine__history_slot(h,index) {
    return h+32+24*(index%(load64(h)+load64(h+8)));
}
fn cine_history_push(h,tick,input,check) {
    if !h || tick<0 || tick>load64(h+8) {return 0;}
    if !tick {store64(h+24,0);return 1;}
    let count=load64(h+16);
    if tick==load64(h+24) {
        let last=cine__history_slot(h,count-1);
        return input==load64(last+8) && check==load64(last+16);
    }
    if tick!=load64(h+24)+1 {return 0;}
    let slot=cine__history_slot(h,count);
    store64(slot,tick);store64(slot+8,input);store64(slot+16,check);
    store64(h+16,count+1);store64(h+24,tick);return 1;
}
fn cine_record_free(r) {
    if r {
        syscall(11,game_replay_bytes(r),load64(r+8),0,0,0,0);
        syscall(11,r,48,0,0,0,0);
    }
    return 0;
}
fn cine_player_free(player) {
    if player {
        if load64(player+48) {syscall(11,load64(player+48),game_replay_ticks(player)*8,0,0,0,0);}
        syscall(11,load64(player+96),32,0,0,0,0);
        syscall(11,player,112,0,0,0,0);
    }
    return 0;
}
// A single complete or in-progress run uses the game's original FXRP
// protocol unchanged. Across resets, wrap the individual FXRPs in event
// packets. The series header stores the number of hidden preroll ticks.
// Ownership of the returned snapshot is independent of the live history.
fn cine_history_snapshot(h,hz,protocol,series) {
    let visible=cine_history_count(h);
    if !visible || !protocol || !series || protocol==series {return 0;}
    let after=load64(h+16);let first=after-visible;
    let skip=load64(cine__history_slot(h,first))-1;
    first=first-skip;
    let runs=1;let i=first+1;
    while i<after {
        if load64(cine__history_slot(h,i))==1 {runs=runs+1;}
        i=i+1;
    }
    let reel=0;
    if runs>1 || skip {
        // The extra slot is scratch for the header, never live input.
        let header=cine__history_slot(h,after);
        store64(header,skip);
        reel=game_replay_recorder(series,hz,header,8,72+72*runs+24*(after-first));
        if !reel {return 0;}
    }
    i=first;
    while i<after {
        let end=i+1;
        while end<after && load64(cine__history_slot(h,end))!=1 {end=end+1;}
        let r=game_replay_recorder(protocol,hz,0,0,64+24*(end-i));
        if !r {return cine_record_free(reel);}
        while i<end {
            let p=cine__history_slot(h,i);
            if game_replay_write(r,p+8,8,GAME_REPLAY_CHECK,load64(p+16))!=load64(p) {
                cine_record_free(r);return cine_record_free(reel);
            }
            i=i+1;
        }
        if !reel {return r;}
        let ok=game_replay_write(reel,game_replay_bytes(r),game_replay_size(r),GAME_REPLAY_EVENT,0);
        cine_record_free(r);if !ok {return cine_record_free(reel);}
    }
    return reel;
}
