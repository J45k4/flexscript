// Sound design and camera cuts for a recorded flight. A 120 Hz tick is
// exactly 400 PCM frames. Five ticks make one 24 fps display frame.
import "options.flex";
import "take.flex";
import "../../libs/cinema/audio.flex";

// Two free-running oscillators follow the actual thrust and turn rate.
// Interpolate between ticks to avoid stepping the pitch at 120 Hz.
fn trial_motor(track,a) {
    let phase=0;let rotor=0;let i=0;
    while i<load64(a+8) {
        let p=a+32+i*80;let j=0;
        let freq=load64(p+40)*14;let pitch=load64(p+120)*14-freq;
        let pan=load64(p+24)/8;let sweep=load64(p+104)/8-pan;
        let turn=sc_abs(load64(p+24))+sc_abs(load64(p+32));
        while j<400 {
            let hz=freq+pitch*j/400;let angle=pan+sweep*j/400;
            let v=score_sin(track,phase)*1840+score_sin(track,2*phase)*860;
            v=v+score_sin(track,3*phase+score_sin(track,rotor)*4521)*(400+turn/9);
            v=v+score_sin(track,rotor)*460+score_sin(track,rotor*4)*112;
            let index=i*400+j;
            let env=score_env(index,load64(a+8)*400,4200,5800);
            score_stereo(track+index*16,((v>>15)*env)>>16,angle);
            phase=phase+score_step(hz);
            rotor=rotor+score_step(hz*6+1390+turn*6);j=j+1;
        }
        i=i+1;
    }
    return 0;
}
fn trial_note(gate) {
    if gate==1 {return 293665;}if gate==2 {return 440000;}
    if gate==3 {return 554365;}if gate==4 {return 659255;}
    if gate==5 {return 587330;}if gate==6 {return 739989;}
    if gate==7 {return 880000;}return 1174660;
}
fn trial_gate(track,gate,at,pan) {
    let hz=trial_note(gate);
    score_mode(track,at,hz,820,60,2960,pan);
    score_mode(track,at+117,hz*201/100,470,40,1340,-pan);
    score_mode(track,at,73416,610,47,4960,0);
    score_mode(track,at+390,146832,510,184,1790,0);
    score_wind(track,at/48-138,193,142,48,1840,26000,5860,pan-308,pan+308,hz);
    score_wind(track,at/48,517,4,511,11900,460,8170,pan+308,pan-308,hz+1);
    if gate==8 {
        score_mode(track,at+700,293665,1860,344,2880,-186);
        score_mode(track,at+1400,440000,1620,522,1850,416);
        score_mode(track,at+3200,587330,1280,270,1200,121);
    }
    return 0;
}
fn trial_cut(first,after,rig) {
    if after>first {
        h_print(1,h_cat3(h_int(first)," ",h_cat3(h_int(after-first)," ",h_cat(rig,"\n"))));
    }
    return after;
}
// A pair of musical cues for the optional service module. Follow the actual
// distance flown, even in a slow run or one that ends before the fly-by.
fn trial_crossing(a,z) {
    let i=1;let plane=z*120;
    while i<=load64(a+8) {
        let p=a+32+i*80;let before=load64(p-64);let after=load64(p+16);
        if before>plane && after<=plane {return (i-1)*400+(before-plane)*400/(before-after);}
        i=i+1;
    }
    return -1;
}
fn trial_impact(track,a) {
    let strike=trial_crossing(a,PILOT_IGNITION_Z);
    if strike<0 {return 0;}
    let at=strike/48;
    h_print(2,h_cat3("Ignition at ",h_int(at)," ms\n"));
    // A bronze attack opens into a low D. Keep the low end centred.
    score_mode(track,strike,146832,570,18,2620,-240);
    score_mode(track,strike+85,1042730,320,16,1280,-350);
    score_mode(track,strike+200,3651140,172,8,650,-370);
    score_tone(track,at,588,8,525,83600,36708,3720,0,410,573);
    score_wind(track,at,820,5,701,20400,640,9300,-107,-450,779);
    let pass=trial_crossing(a,PILOT_MODULE_Z);
    if pass<0 {return 1;}
    at=pass/48;
    h_print(2,h_cat3("Module passage at ",h_int(at)," ms\n"));
    // A port-side sweep peaks as the camera passes the wreck.
    score_wind(track,at-526,698,488,196,580,16400,7500,-195,-700,784);
    score_wind(track,at-60,760,50,696,16200,460,8600,-680,-360,786);
    score_tone(track,at-340,730,245,466,152300,46820,2360,-180,744,778);
    return 2;
}
fn trial_cues(track,a) {
    let count=load64(a+8);let i=1;let first=1;let rig="chase";
    while i<=count {
        let p=a+32+i*80;let gate=pilot_checkpoints(p);
        if gate>pilot_checkpoints(p-80) {
            trial_gate(track,gate,(i-1)*400,load64(p+24)/7);
            h_print(2,h_cat3("Gate ",h_int(gate),h_cat3(" tick ",h_int(i),"\n")));
            let next=pilot_cut_name(gate);
            if !h_equal(next,rig) {
                // The first picture includes tick 5, and the final one
                // holds the last tick of a partial five-tick interval.
                first=trial_cut(first,(i+4)/5+1,rig);rig=next;
            }
        }
        i=i+1;
    }
    trial_cut(first,(count+4)/5+1,rig);
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let path=b_option(argc,argv,"--flight",0);h_assert(path,"supply a flight recording");
    let a=pilot_take_open(path);h_assert(a,"bad flight or simulation mismatch");
    let hold=orb_arg(argc,argv,"--hold","18");h_assert(hold>=0 && hold<=240,"hold frames");
    let n=((load64(a+8)+4)/5+hold)*2000;
    let track=score_track(n);let wet=score_track(n);h_assert(track && wet,"audio buffers");
    trial_motor(track,a);trial_cues(track,a);
    if orb_flag(argc,argv,"--impact-cues") {trial_impact(track,a);}
    score_wind(track,0,n/48,300,1080,1100,6200,5600,-620,640,255);
    score_wind(track,0,n/48,410,980,840,5600,5570,700,-610,139);
    score_room(track,wet);
    let peak=0;let i=0;
    while i<n*2 {
        let v=load64(track+i*8)+load64(wet+i*8);
        v=score_knee(v)*score_env(i/2,n,540,gas_min(n/3,21800))>>16;
        store64(track+i*8,v);peak=gas_max(peak,sc_abs(v));i=i+1;
    }
    h_assert(score_save(b_option(argc,argv,"--output","build/orbit/Pursuit.wav"),track,
        gas_max(1,peak*108/100)),"write flight score");
    score_drop(track);score_drop(wet);pilot_take_close(a);return 0;
}
