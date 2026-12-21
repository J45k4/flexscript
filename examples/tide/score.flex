// TIDEKEEPER / Escapement. The escapement beats on the playback clock.
// Actual impulses on the sphere set the transients in the slow-motion shot.
import "../../scripts/lib/build.flex";
import "../../libs/cinema/audio.flex";
import "solver.flex";

// Each frame represents four simulated milliseconds and 2,000 PCM frames.
// Listen after every adaptive tick. Magnitude is in micro-newton seconds.
// The two opposing water streams excite different sides of the stereo field.
fn tide_listen(w,seconds,track,water,first) {
    let globe=part_at(w,0);let count=0;
    while seconds>0 {
        let dt=part_tick(w,seconds);h_assert(dt,"impact recording");
        seconds=f64_sub(seconds,dt);
        let hit=part_reaction(globe);let force=part_len(hit);
        let strength=f64_to_i64_nearest(f64_mul(force,part_i(1000000)));
        if strength>55 {
            let at=f64_to_i64_nearest(f64_mul(part_time(w),part_i(500000)));
            let pan= -f64_to_i64_nearest(f64_mul(f64_div(load64(hit),force),part_i(670)));
            let loud=score_min(310,f64_to_i64_nearest(f64_sqrt(part_i(strength))));
            let seed=score_hash(at+strength);
            if !load64(first) {store64(first,at);}
            if water {
                // A short upward glide models a contracting air cavity.
                let f=245000+seed%1370000;
                let n=26+seed%61;
                score_tone(track,at/48,n,1,n-1,f,f*13/10,loud*3/4,pan,45,seed);
                score_wind(track,at/48,n,1,n-1,24800,4900,loud*9,pan,pan/2,seed);
            }else {
                // Two brief inharmonic modes of the brass grains and a
                // longer, shared azimuthal mode of the enamel sphere.
                let f=1790000+seed%1950000;
                score_mode(track,at,f,58,8,2*loud,pan);
                score_mode(track,at,f*163/100,36,7,loud,pan);
                score_mode(track,at,1864650+pan*3,207,24,loud/2,pan/2);
            }
            count=count+1;
        }
        part_clear_reaction(globe);
    }
    return count;
}
fn tide_impulses(track,water) {
    let mark=h_mark();let first=h_take(8);store64(first,0);let events=0;
    let w=0;
    if water {
        w=tide_water(0);let ms=0;
        while ms<500 {
            if ms {tide_emit(w,ms,0);tide_emit(w,ms,1);}
            events=events+tide_listen(w,tide_m(score_min(8,500-ms)),track,1,first);
            ms=ms+8;
        }
    }else {
        w=tide_sand(0);events=tide_listen(w,tide_m(500),track,0,first);
    }
    let at=load64(first);
    h_assert(part_check(w) && events && at>0 && at<250000,"empty impact track");
    let name="Grains";if water {name="Water";}
    h_print(2,h_cat3(name," impulses ",h_cat3(h_int(events)," first sample ",h_cat(h_int(at),"\n"))));
    part_close(w);h_reset(mark);return at;
}
// Slightly split pairs of modes on the edge of a struck bowl.
fn tide_chime(t,ms,f,gain,pan) {
    let at=ms*48;
    score_mode(t,at,f,4640,193,gain,pan);
    score_mode(t,at+23,f+890,4320,332,gain*5/9,-pan);
    score_mode(t,at,f*202/100,2460,149,gain*3/10,pan/2);
    score_mode(t,at+11,f*379/100,1450,55,gain/7,-pan);
    score_mode(t,at,f*612/100,720,32,gain/12,pan);return 1;
}
fn tide_music(t,hit) {
    // Suspended B flat, rising through the two nozzles, resolving on
    // impact. Low partials stay near the centre as the camera moves in.
    score_tone(t,0,4930,1150,2010,58270,58270,1410,0,5,8);
    score_tone(t,0,2910,520,1040,116552,116542,1020,-92,13,9);
    score_tone(t,0,2960,1160,990,174614,174121,885,193,21,6);
    score_tone(t,285,2640,880,1220,261630,261733,685,-195,19,44);
    score_tone(t,812,1930,889,941,349850,349227,404,411,36,47);
    score_tone(t,hit,2860,202,1630,87307,87307,1760,12,8,24);
    score_tone(t,hit,3010,331,1460,232620,233082,1440,-103,6,3);
    score_tone(t,hit+140,2510,435,1520,293665,293719,720,210,22,17);
    score_tone(t,hit+270,2510,743,1400,349290,349228,871,-362,27,682);
    score_tone(t,hit+322,2340,835,1060,465652,466163,426,342,17,76);
    tide_chime(t,97,698456,1890,-298);
    tide_chime(t,609,932328,1490,428);
    tide_chime(t,1126,1046502,1060,-420);
    tide_chime(t,1646,698456,1340,308);
    tide_chime(t,hit,466164,2240,102);
    tide_chime(t,hit+282,587330,1560,-365);
    tide_chime(t,hit+791,698456,1580,413);
    tide_chime(t,hit+1298,932328,1410,245);
    tide_chime(t,hit+1803,466164,2030,-223);
    score_mode(t,(hit+2240)*48,116541,2920,1260,2530,-37);
    score_mode(t,(hit+2240)*48,233082,2680,1766,1530,91);
    score_mode(t,hit*48,58400,2560,500,6600,0);
    score_mode(t,hit*48,117250,1410,918,3450,38);
    return 1;
}
fn tide_foley(t,hit) {
    let i=0;
    while i<9 {
        let at=91+521*i;let pan= -283;if i%2 {pan=280;}
        let f=1350000;if i%2 {f=1719000;}
        score_mode(t,at*48,f,56,17,1940,pan);
        score_mode(t,(at+13)*48,f*21/10,28,12,1040,pan/2);
        score_wind(t,at,21,1,19,48000,13040,1430,pan,pan,i*101);
        i=i+1;
    }
    score_wind(t,0,hit+310,640,583,710,7980,8410,-692,-168,11);
    score_wind(t,41,hit+540,813,689,1230,9690,7990,765,175,29);
    score_wind(t,hit-510,536,503,31,3400,21000,2080,-190,16,27);
    score_wind(t,hit,683,7,643,19800,4760,3860,275,-183,311);
    score_wind(t,hit+21,3210,192,1590,1250,4520,14300,45,-391,555);
    score_wind(t,hit+93,3020,480,1520,10320,3870,4150,-101,680,51);
    return 1;
}
fn tide_mix(t,fx,room,gain) {
    let n=score_frames(t);let peak=0;let ch=0;
    while ch<2 {
        let i=0;let dc=0;
        while i<n {
            let offset=16*i+8*ch;
            let v=load64(t+offset)+load64(fx+offset)+load64(room+offset);
            dc=dc+((v*65536-dc)*127>>16);
            v=score_knee((v-(dc>>16))*gain>>12)*score_env(i,n,820,19680);
            if sc_abs(v)>peak {peak=sc_abs(v);}
            store64(t+offset,v);i=i+1;
        }
        ch=ch+1;
    }
    return peak;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let music=score_track(250000);let fx=score_track(250000);let room=score_track(250000);
    h_assert(music && fx && room,"audio allocation");
    tide_impulses(fx,0);let hit=tide_impulses(fx,1)/48;
    tide_music(music,hit);tide_foley(fx,hit);
    score_room(music,room);
    score_space(fx,room,1531,34122,-514);score_space(fx,room,2251,35009,661);
    let gain=h_number(b_option(argc,argv,"--gain","2410"));
    h_assert(gain>0 && gain<=32768,"score gain");
    // Reserve another 0.67 dB for intersample peaks after AAC conversion.
    let peak=tide_mix(music,fx,room,gain)*108/100;
    h_assert(score_save(b_option(argc,argv,"--output","build/orbit/Escapement.wav"),music,peak),"save score");
    score_drop(music);score_drop(fx);score_drop(room);return 0;
}
