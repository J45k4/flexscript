// The same stereo engine and gate effects for offline edits and live flight.
// All voices run at 48 kHz. A flight owns its oscillator and filter state.
import "flight.flex";
import "../../libs/cinema/audio.flex";

// The longest impact rings for 805 ms. Reserve a further block after it
// for steady engine sound, so one track lasts for the whole connection.
global PILOT_EFFECT_TAIL=38640;

fn pilot_pass(track,i,pan,miss) {
    let ms=i/48;let start=gas_max(0,ms-122);
    score_wind(track,start,410,gas_max(3,ms-start),284,12600,710,10500,pan-420,pan+420,i+1581);
    if miss {
        score_mode(track,i,51600,805,30,9500,pan);
        score_wind(track,ms,570,3,565,17600,1120,18100,pan,0,i+239);
    }else {
        score_mode(track,i,83000,355,85,4630,pan);
        score_mode(track,i,893600,208,15,1250,-pan);
    }
    return 0;
}
fn pilot_voice(gain) {
    let v=h_zero(h_take(40),40);store64(v+16,17);store64(v+32,gain);return v;
}
fn pilot_engine(v,track,i,end,s,rate,running) {
    let phase=load64(v);let rotor=load64(v+8);let seed=load64(v+16);
    let low=load64(v+24);let gain=load64(v+32);let pan=load64(s+24)/8;
    let step=score_step(load64(s+40)*14*(32768+rate/2)>>16);
    let fan=6*step+score_step(1290);let air=865+sc_abs(load64(s+32))/3;
    while i<end {
        seed=(seed*1664525+1013904223)&4294967295;
        low=low+(((seed>>16)-32768-low)*8250>>16);
        let sample=score_sin(track,phase)*2310+score_sin(track,phase*2)*1260;
        sample=sample+score_sin(track,rotor)*545+low*air;
        if running {gain=gas_min(65536,gain+64);}
        else {gain=gas_max(0,gain-8);}
        score_stereo(track+i*16,sample*gain>>31,pan);
        phase=phase+step;rotor=rotor+fan;i=i+1;
    }
    store64(v,phase);store64(v+8,rotor);store64(v+16,seed);
    store64(v+24,low);store64(v+32,gain);return end;
}

fn pilot_live_voice() {
    let d=h_zero(h_take(32),32);
    store64(d,pilot_voice(0));store64(d+8,PILOT_EFFECT_TAIL);return d;
}
fn pilot_live_pcm(track,d,s,started,count,out) {
    if count<1 || count>score_frames(track)-PILOT_EFFECT_TAIL {return 0;}
    let at=load64(d+8);let gates=pilot_checkpoints(s);let state=pilot_state(s);
    if !load64(s+48) {at=PILOT_EFFECT_TAIL;}
    if gates>load64(d+16) || (state<0 && !load64(d+24)) {
        bytes_fill(track,0,score_frames(track)*16);
        pilot_pass(track,0,load64(s+24)/8,state<0);at=0;
    }
    if at==PILOT_EFFECT_TAIL {bytes_fill(track+at*16,0,count*16);}
    pilot_engine(load64(d),track,at,at+count,s,65536,started && !state);
    // Narrow to stereo S16LE. The consumer may reuse the beginning of
    // the track for output. No future samples of the effect are touched.
    let i=0;
    while i<count {
        let p=track+(at+i)*16;
        bytes_store32(out+4*i,(score_knee(load64(p))&65535)|(score_knee(load64(p+8))<<16));
        i=i+1;
    }
    store64(d+8,gas_min(PILOT_EFFECT_TAIL,at+count));store64(d+16,gates);store64(d+24,state);
    return 1;
}
