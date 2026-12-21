import "../../scripts/lib/host.flex";
import "../../libs/cinema/audio.flex";

fn main() {
    h_assert(!score_track(0) && !score_track(-1) && !score_track(48000*3600+1),"invalid frame count");
    let a=score_track(96023);let b=score_track(90);
    h_assert(a && b && score_frames(a)==96023 && score_frames(b)==90,"track sizes");
    score_tone(b,2,900,0,1,100000,500000,1200,0,0,0);
    score_wind(b,-1,100,0,1,1000,7000,500,0,0,0);
    score_wind(b,0,0,0,1,1000,7000,500,0,0,0);
    h_assert(!score_mode(b,90,200000,200,0,3400,0) && !score_mode(b,0,24000000,200,0,3400,0),"invalid mode");
    let i=0;
    while i<180 {h_assert(!load64(b+i*8),"out-of-bounds cue changed track");i=i+1;}
    // 1 kHz gives the same positive peak every 48 samples. A 60 dB
    // decay time of two seconds gives 30 dB of decay after one second.
    h_assert(score_mode(a,0,1000000,2000,0,30000,-1024)==96000,"mode duration");
    let peak=load64(a+12*16);let half=load64(a+48012*16);
    h_assert(peak>=59000 && peak<=60000 && half>1850 && half<1950 && !load64(a+12*16+8),"stereo and decay");
    score_space(a,b,13,39000,341);
    h_assert(!load64(b+12*16) && load64(b+25*16)>0 && load64(b+25*16+8)>load64(b+25*16),"cross-track delay");
    h_assert(score_mode(b,46,124000,600,0,300,0)==44,"mode clipped at end");
    score_tone(b,1,1500,0,0,100000,100000,1000,512,0,25);
    score_wind(b,1,110,0,1,1000,7000,500,0,0,0);
    h_assert(score_frames(a)==96023 && score_frames(b)==90 && !load64(a+96001*16),"buffer bounds");
    score_drop(b);score_drop(a);h_print(1,"Stereo timing, modal decay and short tracks passed.\n");return 0;
}
