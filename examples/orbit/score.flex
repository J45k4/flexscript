// Periapsis / Return vector. Original score and sound design.
// No audio files or plug-ins. Frequencies are millihertz, cues are ms,
// positions run from -1000 (left) to +1000 (right). The floating clock
// of the simulated accident never changes the playback rate of the music.
import "../../scripts/lib/build.flex";
import "../../libs/cinema/audio.flex";
global SCORE_LENGTH=1200000;

// A pair of independently tuned brass/strings voices. The upper partials
// grow into the note. Bass partials stay near the centre of the field.
fn score_section(track,ms,n,f,amp,pan,bow) {
    let layer=0;
    while layer<3 {
        let side=layer-1;let detune=f*side*(16+bow*4)/10000;
        let target=f+detune;let k=1;
        while k<=11 {
            let at=ms+layer*19+3*k;
            let seed=score_hash(f+at*3+k*1024+layer);
            let power=amp*11/(7+k*k*2);
            if k%2==0 {power=power*(74+bow*9)/100;
            if k>2 {power=power*(126+k*5)/100;}}
            if layer!=1 {power=power*47/100;}
            let attack=score_min(n/2,135+bow*335+k*31+(seed&63));
            let release=score_min(n*3/4,795+bow*307+k*19);
            let pitch=target*k;
            let drift=(seed>>6)&255;
            score_tone(track,at,n-65,attack,release,pitch+pitch*(drift-144)/42000,pitch,power,pan+side*386,31+bow*11,seed);
            k=k+1;
        }
        layer=layer+1;
    }
    return 0;
}
fn score_chord(track,ms,n,bass,third,fifth,high,gain) {
    score_section(track,ms,n,bass*2,gain*12/10,-34,1);
    score_section(track,ms+36,n,third,gain*7/10,312,2);
    score_section(track,ms+86,n,fifth,gain*7/10,-298,2);
    score_section(track,ms+141,n,high,gain*4/10,222,2);
    score_tone(track,ms,n,365,825,bass,bass,gain*14/10,0,0,ms);
    score_tone(track,ms+140,n-140,570,920,bass*3,bass*3,gain*11/10,87,7,ms+983);
    score_tone(track,ms+290,n-290,640,1130,bass*4,bass*4,gain*7/10,-154,12,ms+817);
    return 0;
}
fn score_bell(track,ms,f,gain,pan) {
    gain=gain*183/100;
    score_tone(track,ms,2810,7,2774,f,f,gain,pan,14,ms);
    score_tone(track,ms,1972,6,1940,f*201/100,f*2,gain*3/8,-pan,17,ms+33);
    score_tone(track,ms,1780,2,1776,f*301/100,f*301/100,gain/8,pan,11,ms+443);
    score_tone(track,ms,550,2,548,f*511/100,f*509/100,gain/11,-pan,9,ms+929);return 0;
}
// Resonant shell of a drum. Its attack starts high, settling onto the tonic.
fn score_strike(track,ms,bass,gain,tail) {
    let p=track+ms*48*16;let n=tail*48;let pitch=score_step(bass);
    let sweep=pitch*11;let phase=0;let i=0;
    while i<n && ms*48+i<SCORE_LENGTH {
        phase=phase+pitch+sweep;sweep=sweep*65463>>16;
        let env=score_env(i,n,140,n-550);
        let v=score_sin(track,phase)*5/9+score_sin(track,phase*2)*2/5+score_sin(track,phase*3)/4+score_sin(track,phase*4)/10;
        score_stereo(p,((v*gain>>15)*env>>16)*env>>16,0);
        i=i+1;p=p+16;
    }
    score_wind(track,ms,tail/2,3,tail/2-3,10500,760,gain*2,120,-100,ms);
    return 0;
}
fn score_beat(i) {return i*60000/88;}
fn score_orchestra(track) {
    // Suspended D, dropping a sixth at the breach. A brief vacuum as
    // the camera crosses the ring, followed by the answer in F.
    score_chord(track,0,3480,36708,110000,146832,329628,774);
    score_chord(track,2450,3230,32703,98000,130813,293665,859);
    score_chord(track,5370,3610,29135,87307,146832,220000,1190);
    score_chord(track,8100,3780,36708,110000,174614,293665,1090);
    score_chord(track,12060,2620,43654,130813,174614,261626,671);
    score_chord(track,14160,2770,32703,98000,164814,293665,764);
    score_chord(track,16240,3490,29135,116541,174614,261626,980);
    score_chord(track,18920,3450,32703,98000,164814,329628,1035);
    score_chord(track,21360,3210,36708,110000,146832,329628,971);
    // Bell phrase and its inversion after the camera turn.
    score_bell(track,553,587330,374,-450);
    score_bell(track,2050,880000,260,512);
    score_bell(track,3100,659255,364,-311);
    score_bell(track,3710,523251,286,340);
    score_bell(track,8310,440000,373,-210);
    score_bell(track,9380,392000,338,465);
    score_bell(track,12190,349228,512,310);
    score_bell(track,13284,523251,365,-471);
    score_bell(track,14318,587330,343,213);
    score_bell(track,16420,880000,287,-321);
    score_bell(track,18118,698456,290,451);
    score_bell(track,20455,659255,472,-436);
    score_bell(track,21940,587330,620,183);
    score_bell(track,22285,293665,601,-174);
    // Low ostinato and antiphonal pulse, all on the same 88 BPM grid.
    let i=0;
    while i<64 {
        let ms=score_beat(i)/2;
        if i<15 || (i>=19 && i<34) || (i>=39 && i<63) {
            let f=146832;
            if i>=8 && i<16 {f=130813;}
            if i>=16 && i<24 {f=116541;}
            if i>=36 && i<41 {f=174614;}
            if i>=41 && i<48 {f=130813;}
            if i>=48 && i<56 {f=116541;}
            if i>=56 {f=130813;}
            if i%4==3 {f=f*3/2;}
            let v=455;if i%2==0 {v=800;}if i%4==0 {v=1300;}
            let side=215;if (i/2)%2 {side= -215;}
            score_tone(track,ms,399,17,355,f,f,v,side,18,i*951);
            score_tone(track,ms,266,16,215,f*2,f*2,v/2,-side,10,i*273);
            score_tone(track,ms,140,11,123,f*3,f*3,v/7,side,7,i*355);
        }
        i=i+1;
    }
    score_strike(track,61,40780,3600,1640);
    score_strike(track,score_beat(4),36708,3380,1110);
    score_strike(track,score_beat(7),46708,2230,440);
    score_strike(track,score_beat(12),36708,4780,1280);
    score_strike(track,score_beat(14),36708,2850,960);
    score_strike(track,score_beat(16),36708,3830,1080);
    score_strike(track,score_beat(21),36708,2450,1160);
    score_strike(track,score_beat(24),43654,4580,1370);
    score_strike(track,score_beat(28),39305,4050,1230);
    score_strike(track,score_beat(30),43654,2900,858);
    score_strike(track,score_beat(32),36708,4920,2200);return 0;
}
fn score_pass(track,ms,n,f0,f1,gain,p0,p1) {
    // Broad wash follows each craft. A delayed turbine layer carries the
    // direction even on small speakers without relying on sub-bass.
    score_wind(track,ms,n,n*46/100,n/2,1250,3500,9*gain,p0,p1,ms*1783);
    score_wind(track,ms+n/5,n*7/10,n/3,n/3,24500,3390,gain*36/10,p0,p1,ms*61);
    let i=0;
    while i<5 {
        let q=1000+i*503;
        score_tone(track,ms+i*12,n,n/2,n/2,f0*q/1000,f1*q/1000,gain/(1+i),p0,88,ms+i*141);
        score_tone(track,ms+n/8+i*12,n,n/3,n*2/3,f0*q/1003,f1*q/1005,gain/(2+i),p1,147,ms+i*131);
        i=i+1;
    }
    return 0;
}
fn score_fx(track) {
    score_pass(track,0,2840,108300,74900,1320,610,175);
    score_pass(track,1550,2020,151000,69000,1070,790,-362);
    score_pass(track,1800,1910,171200,74000,680,360,-570);
    // Incoming metal and a short pre-impact intake of air.
    score_wind(track,3130,2280,2160,119,1240,21200,5340,-840,-330,3171);
    score_tone(track,4100,1340,1260,74,85000,248000,1810,-315,61,121);
    score_tone(track,4540,840,785,51,561000,1311000,411,-578,21,24);
    let hit=5450;
    score_strike(track,hit,35150,10400,2450);
    score_strike(track,hit+146,48600,4330,1430);
    score_wind(track,hit,350,2,334,46700,4900,7710,-368,-210,876);
    score_wind(track,hit+14,1700,28,1550,5200,1250,23100,-360,34,671);
    score_wind(track,hit+21,2580,31,2420,2400,480,26310,-202,240,541);
    score_wind(track,hit+105,1980,150,1670,10500,2010,9520,-571,-473,8711);
    score_wind(track,hit+712,1630,240,1280,11700,3630,4370,414,540,374);
    let k=0;
    while k<69 {
        let h=score_hash(k+2041);
        let t=hit+28+((h&4095)*1940>>12);
        let pan=((h>>12)&2047)-1024;
        let f=317000+(h>>14)*13;
        score_wind(track,t,70+h%165,2,67+h%165,37100,3100,561+(h%1340),pan,pan/2,h);
        if k%4==0 {
            score_tone(track,t,285+h%486,3,278+h%486,f,f*841/1000,314+h%279,pan,114,h);
            score_tone(track,t,179,2,172,f*7/5,f*17/13,175,pan,92,h+37);
        }
        k=k+1;
    }
    score_pass(track,6810,2360,135200,67700,1690,519,-408);
    score_pass(track,8680,3580,64100,129000,1320,-153,350);
    score_wind(track,9470,2450,1600,788,1130,28400,5400,-453,563,9983);
    score_wind(track,10020,1760,918,828,8200,510,13210,484,-747,361);
    score_pass(track,11895,2450,221000,55200,1410,-334,448);
    score_pass(track,13990,2800,124000,84600,980,-730,328);
    score_pass(track,15740,2690,174200,96300,1310,347,-471);
    score_pass(track,17510,2550,201000,86200,1140,-939,-436);
    score_pass(track,18170,2250,231000,72300,1220,911,499);
    score_pass(track,19650,2630,61200,154000,1540,51,-13);
    score_wind(track,20100,2000,1670,308,1820,17380,6110,-37,115,228);
    score_wind(track,21840,2890,94,2650,7580,660,3960,338,-390,777);return 0;
}
fn score_master(dry,fx,wet,gain) {
    let l=0;let r=0;let maximum=0;let i=0;
    while i<SCORE_LENGTH {
        let p=dry+16*i;let q=wet+16*i;let f=fx+16*i;
        // A brief pressure drop before the first breach and reverse cut.
        let mod=65536;
        if i>4860*48 && i<5480*48 {mod=mod-((62000*score_env(i-4860*48,620*48,455*48,39*48))>>16);}
        if i>11240*48 && i<12480*48 {mod=mod-((56000*score_env(i-11240*48,1240*48,654*48,391*48))>>16);}
        let close=65536;
        if i>11500*48 && i<12500*48 {close=close-((59500*score_env(i-11500*48,1000*48,337*48,420*48))>>16);}
        let a=(load64(p)*mod>>16)+load64(q)+(load64(f)*close>>16);
        let b=(load64(p+8)*mod>>16)+load64(q+8)+(load64(f+8)*close>>16);
        // DC blocker at 15 Hz.
        l=l+((a*65536-l)*127>>16);r=r+((b*65536-r)*127>>16);
        let fade=score_env(i,SCORE_LENGTH,800,31200);
        a=score_knee(((a-(l>>16))*gain)>>12)*fade;
        b=score_knee(((b-(r>>16))*gain)>>12)*fade;
        store64(p,a);store64(p+8,b);
        if sc_abs(a)>maximum {maximum=sc_abs(a);}
        if sc_abs(b)>maximum {maximum=sc_abs(b);}
        i=i+1;
    }
    return maximum;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let dry=score_track(SCORE_LENGTH);let wet=score_track(SCORE_LENGTH);let fx=score_track(SCORE_LENGTH);
    h_assert(dry>0 && wet>0 && fx>0,"audio allocation");
    score_orchestra(dry);score_fx(fx);score_room(dry,wet);
    score_space(fx,wet,3557,36719,-504);score_space(fx,wet,4793,35661,617);
    let gain=h_number(b_option(argc,argv,"--gain","2960"));
    h_assert(gain>0 && gain<=32768,"score gain");
    let peak=score_master(dry,fx,wet,gain);
    h_assert(peak>0,"silent track");
    h_assert(score_save(b_option(argc,argv,"--output","build/orbit/score.wav"),dry,peak),"save score");
    score_drop(dry);score_drop(wet);score_drop(fx);return 0;
}
