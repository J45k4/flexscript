// The same portable FXRP event stream used by the game library. Each
// 120 Hz tick records signed steering and boost, plus a simulation check.
// Validate all inputs and resimulate once, then seek shutter samples in O(1).
import "flight.flex";
import "../../libs/game/replay.flex";
import "../../libs/io/atomic.flex";

global PILOT_PROTOCOL=0x31544c465442524f;
fn pilot_checksum(s) {
    let x=0x4f52424954;let i=0;
    while i<88 {x=(x^load64(s+i))*1099511628211;i=i+8;}
    return x;
}
fn pilot_recorder() {
    // At minimum forward speed the final gate is reached in 1,812 ticks.
    return game_replay_recorder(PILOT_PROTOCOL,120,0,0,64+24*2048);
}
fn pilot_record_close(r) {
    if !r {return 0;}
    syscall(11,game_replay_bytes(r),load64(r+8),0,0,0,0);
    return syscall(11,r,48,0,0,0,0);
}
fn pilot_record_step(r,s) {
    if !r {return 0;}
    let tick=load64(s+48);
    if tick==game_replay_recorded(r) {return 1;}
    if !tick {
        // Restart the take whenever the pilot restarts the trial.
        store64(r+16,64);store64(r+24,0);store64(r+40,0);
        h_zero(game_replay_bytes(r)+32,32);return 1;
    }
    if tick!=game_replay_recorded(r)+1 || tick>2048 {return 0;}
    return game_replay_write(r,s+80,8,GAME_REPLAY_CHECK,pilot_checksum(s))==tick;
}
fn pilot_record_save(r,path) {
    return game_replay_ok(r) && game_replay_recorded(r) && file_atomic_save(path,game_replay_bytes(r),game_replay_size(r));
}
fn pilot_take_close(a) {
    if !a {return 0;}
    pilot_close(load64(a+16));pilot_close(load64(a+24));
    syscall(11,a,load64(a),0,0,0,0);return 0;
}
fn pilot_take_decode(p,n) {
    if !p || n<88 || n>64+24*2048 || load64(p+24)!=0 ||
       load64(p+32)<1 || load64(p+32)>2048 || n!=64+24*load64(p+32) {return 0;}
    let count=load64(p+32);let i=0;
    // Fixed-size packets must be checked before invoking the variable
    // length replay reader, including for a file cut short while copying.
    while i<count {
        if load64(p+64+24*i)!=(8|(GAME_REPLAY_CHECK<<32)) {return 0;}
        i=i+1;
    }
    let player=game_replay_open(p,n,PILOT_PROTOCOL);if !player {return 0;}
    let size=32+80*(count+1);let a=alloc(size);
    let ok=game_replay_hz(player)==120 && a>0;
    if a>0 {
        let s=pilot_create();store64(a,size);store64(a+8,count);store64(a+16,s);store64(a+24,pilot_create());
        bytes_copy(a+32,s,80);i=0;
        while i<count && ok {
            let input=load64(game_replay_tick_data(player,i));
            let x=(input<<48)>>48;let y=(input<<32)>>48;let boost=input>>32;
            if sc_abs(x)>3270 || sc_abs(y)>3270 || boost<0 || boost>1 || pilot_state(s) {ok=0;}
            else {
                pilot_tick(s,x,y,boost);ok=pilot_checksum(s)==game_replay_tick_checksum(player,i);
                bytes_copy(a+32+(i+1)*80,s,80);
            }
            i=i+1;
        }
        if pilot_checksum(s)!=game_replay_final_checksum(player) {ok=0;}
    }
    syscall(11,load64(player+48),count*8,0,0,0,0);
    syscall(11,load64(player+96),32,0,0,0,0);syscall(11,player,112,0,0,0,0);
    if !ok {if a>0 {pilot_take_close(a);}return 0;}return a;
}
fn pilot_take_open(path) {
    let mark=h_mark();let p=h_read(path);
    let a=pilot_take_decode(p,h_file_size);h_reset(mark);return a;
}
fn pilot_take_sample(s,a,us) {
    let count=load64(a+8);let t=gas_min(gas_max(0,us)*120,count*1000000);
    // 1/120 s is not an integer number of microseconds. The nearest
    // representable instant belongs to that tick, even when rounded down.
    // Snap only within half a microsecond, keeping all other shutter times.
    let rem=t%1000000;
    if rem<=60 {t=t-rem;rem=0;}
    else if rem>=999940 {t=t+1000000-rem;rem=0;}
    let index=t/1000000;let p=a+32+index*80;
    bytes_copy(s,p,80);
    // Interpolate continuous position and velocity only. Gate decisions
    // remain on the exact game tick even at a fractional shutter time.
    if rem {
        let i=0;
        while i<48 {
            store64(s+i,load64(p+i)+(load64(p+80+i)-load64(p+i))*rem/1000000);i=i+8;
        }
    }
    return t/120000;
}
fn pilot_take_scene(a,show,w,quality,us,old,rig) {
    let s=load64(a+16);let prev=load64(a+24);
    let t=pilot_take_sample(s,a,us);let last=pilot_take_sample(prev,a,old);
    return pilot_scene_at(s,show,w,quality,prev,t,last,rig);
}
fn pilot_rig(name) {
    if h_equal(name,"chase") {return 0;}
    if h_equal(name,"wing") {return 1;}
    if h_equal(name,"orbit") {return 2;}
    h_die("choose chase, wing or orbit for --rig");return 0;
}
// A gate crossed during a picture changes the rig on the following
// picture. Both the score's cut list and the USD export use these rules.
fn pilot_cut_name(gates) {
    if gates>=1 && gates<3 {return "orbit";}
    if gates>=3 && gates<5 {return "wing";}
    return "chase";
}
fn pilot_cut_rig(a,frame) {
    let tick=gas_min(load64(a+8),gas_max(0,frame-1)*5);
    return pilot_rig(pilot_cut_name(pilot_checkpoints(a+32+tick*80)));
}
