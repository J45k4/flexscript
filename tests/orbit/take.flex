import "../../libs/test.flex";
import "../../examples/orbit/take.flex";

fn test_take() {
    let a=pilot_create();let s=pilot_create();let rec=pilot_recorder();
    ft_require(rec,"recorder");
    let i=0;
    while i<58 {pilot_tick(a,-130,2400,i%2);pilot_record_step(rec,a);i=i+1;}
    ft_eq(game_replay_recorded(rec),58,"record inputs");
    pilot_reset(a);ft_ok(pilot_record_step(rec,a),"restart a take");
    ft_eq(game_replay_recorded(rec),0,"clear ticks on restart");
    let ok=1;
    while !pilot_state(a) {
        pilot_auto(a);
        if !pilot_record_step(rec,a) {ok=0;}
    }
    ft_require(ok && pilot_checkpoints(a)==8,"record full winning run");
    let data=game_replay_bytes(rec);let n=game_replay_size(rec);let take=pilot_take_decode(data,n);
    ft_require(take,"verify and resimulate 120 Hz inputs");
    ft_eq(load64(take+8),load64(a+48),"tick count");
    pilot_take_sample(s,take,60000000);ft_bytes_eq(s,a,80,"last tick held");
    pilot_reset(a);pilot_take_sample(s,take,-1);ft_bytes_eq(s,a,80,"preroll holds initial state");
    i=0;
    while i<120 {pilot_auto(a);i=i+1;}
    ft_eq(pilot_take_sample(s,take,1000000),1000,"one second");
    ft_bytes_eq(s,a,80,"random seek agrees with live trial");
    let z=load64(a+16);pilot_auto(a);
    pilot_take_sample(s,take,1004167);
    ft_ok(load64(s+16)<z && load64(s+16)>load64(a+16),"subtick shutter interpolation");
    ft_eq(load64(s+48),120,"discrete gate timing");
    pilot_reset(a);i=0;
    while i<load64(take+8) {
        i=i+1;let us=cine_frame_us(i,120,1);
        pilot_take_sample(s,take,us-1);
        ft_eq(load64(s+48),i-1,"microsecond before tick");
        pilot_auto(a);
        ft_eq(pilot_take_sample(s,take,us),i*1000/120,"game clock");
        ft_bytes_eq(s,a,80,"recorded tick at a rounded microsecond");
    }
    ft_ok(!pilot_take_decode(data,n-1),"truncation");
    ft_eq(pilot_cut_rig(take,26),0,"gate one approach");
    ft_eq(pilot_cut_rig(take,27),2,"orbit after gate one");
    ft_eq(pilot_cut_rig(take,74),2,"gate three approach");
    ft_eq(pilot_cut_rig(take,75),1,"wing after gate three");
    ft_eq(pilot_cut_rig(take,132),1,"gate five approach");
    ft_eq(pilot_cut_rig(take,133),0,"chase after gate five");
    let input=load64(data+80);store64(data+80,input^1);
    ft_ok(!pilot_take_decode(data,n),"steering divergence");store64(data+80,input);
    let sum=load64(data+72);store64(data+72,sum+1);
    ft_ok(!pilot_take_decode(data,n),"invalid checksum");store64(data+72,sum);
    store64(data+16,60);ft_ok(!pilot_take_decode(data,n),"tick rate mismatch");
    pilot_take_close(take);pilot_record_close(rec);pilot_close(s);pilot_close(a);return 0;
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("flight recording, replay and subframe camera sampling") {test_take();ft_end();}
    return ft_summary();
}
