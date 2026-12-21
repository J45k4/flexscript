// Stereo additive synthesis and a 24-bit PCM writer. 48 kHz, cue times
// in milliseconds, oscillator frequencies in millihertz, pan in ±1024.
// A track is an interleaved array of signed 64-bit samples. Its private
// header holds the frame count and sine table, so tracks can be independent.
import "../scene/world.flex";
import "../io/atomic.flex";

fn score_track(frames) {
    if frames<=0 || frames>48000*3600 {return 0;}
    let p=alloc(131080+frames*16);if p<=0 {return 0;}
    let i=0;
    while i<16384 {store64(p+8*i,sc_sin(i*6283185/16384)/2);i=i+1;}
    store64(p+131072,frames);return p+131080;
}
fn score_frames(track) {return load64(track-8);}
fn score_drop(track) {
    if track>0 {syscall(11,track-131080,131080+score_frames(track)*16,0,0,0,0);}
    return 0;
}
fn score_min(a,b) {if a<b {return a;}return b;}
fn score_hash(i) {
    let v=(i*747796405+2891336453)&4294967295;
    v=((v^(v>>16))*277803737)&4294967295;
    return (v^(v>>15))&4294967295;
}
fn score_sin(track,p) {return load64(track-131080+((p>>18)&16383)*8);}
fn score_step(mhz) {return mhz*4294967296/48000000;}
fn score_stereo(p,v,pan) {
    store64(p,load64(p)+v-(v*pan>>10));
    store64(p+8,load64(p+8)+v+(v*pan>>10));return 0;
}
fn score_shape(i,n) {
    if i>=n {return 65536;}
    if i<=0 {return 0;}
    let v=i*65536/n;return ((v*v>>16)*(196608-2*v))>>16;
}
fn score_env(i,n,a,r) {
    let f=65536;
    if i<a {f=score_shape(i,a);}
    if n-i<r {f=f*score_shape(n-i,r)>>16;}
    return f;
}
// A damped resonant mode struck at a particular sample. After decay_ms
// the amplitude is approximately 1/1000 of its initial value (-60 dB).
// Use a short attack to model a soft contact instead of an ideal impulse.
fn score_mode(track,start,mhz,decay_ms,attack,amp,pan) {
    let size=score_frames(track);
    if start<0 || start>=size || mhz<=0 || mhz>=24000000 || decay_ms<1 || decay_ms>60000 ||
        attack<0 || attack>48000 || !amp {return 0;}
    let n=score_min(size-start,decay_ms*48);
    let drop=7417145750/(decay_ms*48);let envelope=1073741824;
    let phase=0;let step=score_step(mhz);let p=track+start*16;let i=0;
    while i<n {
        let v=(score_sin(track,phase)*amp>>15)*envelope>>30;
        if i<attack {v=v*score_shape(i,attack)>>16;}
        score_stereo(p,v,pan);
        phase=phase+step;envelope=envelope-((envelope*drop+536870912)>>30);
        i=i+1;p=p+16;
    }
    return n;
}
// Additive oscillator with a smooth pitch ramp and independent vibrato.
fn score_tone(track,ms,duration,a,r,f,g,amp,pan,vibrato,seed) {
    let size=score_frames(track);
    if ms<0 || ms>(size-1)/48 || duration<=0 || !amp {return 0;}
    let start=ms*48;let n=score_min(size-start,score_min(size,duration)*48);
    let p=track+start*16;let phase=score_hash(seed);
    let inc=score_step(f)<<16;let slide=((score_step(g)-score_step(f))<<16)/n;
    let wobble=score_hash(seed+217);let rate=score_step(4310+(seed&1023));
    let i=0;
    while i<n {
        let v=score_sin(track,phase)*amp>>15;
        let env=score_env(i,n,a*48,r*48);
        score_stereo(p,v*env>>16,pan);
        let speed=inc>>16;
        phase=phase+speed+((speed*vibrato*score_sin(track,wobble))>>30);
        wobble=wobble+rate;inc=inc+slide;i=i+1;p=p+16;
    }
    return 0;
}
// Two-pole band-limited turbulence, with a swept centre and stereo motion.
fn score_wind(track,ms,duration,a,r,lo,hi,amp,p0,p1,seed) {
    let size=score_frames(track);
    if ms<0 || ms>(size-1)/48 || duration<=0 || !amp {return 0;}
    let start=ms*48;let n=score_min(size-start,score_min(size,duration)*48);
    let p=track+start*16;let low=0;let body=0;let slow=0;
    let i=0;
    while i<n {
        seed=(seed*1664525+1013904223)&4294967295;
        let noise=(seed>>16)-32768;
        let freq=lo+(hi-lo)*i/n;
        low=low+((noise-low)*freq>>16);
        body=body+((low-body)*freq>>16);
        slow=slow+((body-slow)*freq>>19);
        let env=score_env(i,n,a*48,r*48);
        let v=(body-slow)*amp>>15;
        score_stereo(p,v*env>>16,p0+(p1-p0)*i/n);
        i=i+1;p=p+16;
    }
    return 0;
}
// Parallel damped combs with prime-length delays and alternate stereo
// feedback. Each branch reads dry input, never another branch's output.
fn score_space(dry,wet,delay,feedback,pan) {
    let size=score_min(score_frames(dry),score_frames(wet));
    if delay<1 || delay>=size || dry==wet {return 0;}
    let ring=alloc(delay*8);h_assert(ring>0,"audio delay");
    let j=0;let i=0;let last=0;
    while i<size {
        let a=dry+16*i;let t=ring+8*j;let v=load64(t);
        last=last+((v-last)*19360>>16);
        let mid=(load64(a)+load64(a+8))>>1;
        let side=(load64(a)-load64(a+8))>>1;
        store64(t,mid+((side*pan)>>10)+(last*feedback>>16));
        score_stereo(wet+i*16,last/15,pan);
        j=j+1;if j==delay {j=0;}i=i+1;
    }
    syscall(11,ring,delay*8,0,0,0,0);return 0;
}
fn score_room(dry,wet) {
    score_space(dry,wet,1511,47691,-772);score_space(dry,wet,1787,47872,843);
    score_space(dry,wet,2407,-46380,-521);score_space(dry,wet,2633,45873,511);
    score_space(dry,wet,3389,44577,-945);score_space(dry,wet,3671,-43930,905);
    score_space(dry,wet,4261,-40811,-271);score_space(dry,wet,4787,38932,265);
    return 0;
}
// Soft knee, followed by peak normalization in the 24-bit master.
fn score_knee(v) {
    let sign=1;if v<0 {v= -v;sign= -1;}
    if v>7830 {v=7830+(v-7830)*7300/(v-530);}
    return sign*v;
}
fn score_save(path,p,peak) {
    if !path || p<=0 || peak<=0 || peak>1250000000000 {return 0;}
    let frames=score_frames(p);let bytes=frames*6;
    let data=alloc(44+bytes);if data<=0 {return 0;}let q=data+44;
    bytes_copy(data,"RIFF",4);bytes_store32(data+4,36+bytes);bytes_copy(data+8,"WAVEfmt ",8);
    bytes_store32(data+16,16);bytes_store32(data+20,0x00020001);bytes_store32(data+24,48000);
    bytes_store32(data+28,288000);bytes_store32(data+32,0x00180006);bytes_copy(data+36,"data",4);
    bytes_store32(data+40,bytes);let j=0;
    while j<frames*2 {
        let sample=load64(p+j*8);
        if sample>peak || sample< -peak {syscall(11,data,44+bytes,0,0,0,0);return 0;}
        let v=sample*7350000/peak;
        store8(q,v);store8(q+1,v>>8);store8(q+2,v>>16);q=q+3;j=j+1;
    }
    let ok=file_atomic_save(path,data,44+bytes);
    syscall(11,data,44+bytes,0,0,0,0);return ok;
}
