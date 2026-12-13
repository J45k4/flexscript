// Deterministic Q15 oscillators, filters, envelopes and signed PCM limiter.
global as_rng=88172645463325252;
global as_table=0;
global as_rate=22050;
fn as_min(a,b) {if a<b {return a;}return b;}
fn as_max(a,b) {if a>b {return a;}return b;}
fn as_clamp(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}
fn as_abs(v) {if v<0 {return -v;}return v;}
// Glide toward a target by 1/den per step, always arriving.
fn as_approach(cur,target,den) {let next=cur+(target-cur)/den;if next==cur && target!=cur {if target>cur {return cur+1;}return cur-1;}return next;}
fn as_noise() {as_rng=as_rng*6364136223846793005+1442695040888963407;return as_rng>>48;}
fn as_random(n) {as_rng=as_rng*6364136223846793005+1442695040888963407;if n<=0 {return 0;}return ((as_rng>>33)&2147483647)%n;}
// Sine of a 32-bit phase, Q15.
fn as_sin(phase) {return load64(as_table+((phase>>22)&1023)*8);}
fn as_step(frequency) {return frequency*4294967296/as_rate;}
// Phase step for a frequency in millihertz.
fn as_mstep(millihertz) {return millihertz*4294967/as_rate;}
// One-pole low-pass coefficient (Q16) for a cutoff in Hz.
fn as_lpk(cutoff) {let c=as_clamp(cutoff,10,as_rate/2);return 65536*6283*c/(1000*as_rate+6283*c);}
// State-variable filter tuning (Q16): 2 sin(pi f / rate), held below 1.2.
fn as_svf(cutoff) {let c=as_clamp(cutoff,10,as_rate/5);let x=c*205887/as_rate;return as_min(x*2-x*x*x/12884901888,78000);}
fn as_decay(t,length) {if t>=length {return 0;}let e=1000-t*1000/length;return e*e/1000;}
fn as_bell(p,slot,frequency,t,length) {let phase=load64(p+slot*8)+as_step(frequency);store64(p+slot*8,phase);return as_sin(phase)*as_decay(t,length)/1000;}
fn as_lp(p,slot,x,cutoff) {let y=load64(p+slot*8);y=y+(x-y)*as_lpk(cutoff)/65536;store64(p+slot*8,y);return y;}
fn as_ms(t) {return t*1000/as_rate;}
fn as_limit(x) {
    let a=as_abs(x);if a<=20000 {return x;}
    let y=20000+(a-20000)*12000/(a-20000+12000);if x<0 {return -y;}return y;
}
// Three independent buses, gains and master are in thousandths.
// Process left and right independently before interleaving the output.
fn as_mix_channel(a,b,c,ga,gb,gc,master) {
    return as_limit((a*ga/1000+b*gb/1000+c*gc/1000)*master/1000*7/10);
}
fn as_stereo_s16(p,l,r) {
    store8(p,l);store8(p+1,l>>8);store8(p+2,r);store8(p+3,r>>8);return p+4;
}
fn as_audio_init(rate) {
    as_rate=as_clamp(rate,8000,96000);
    if !as_table {
        as_table=alloc(1024*8);
        // Sine table by rotation in Q30 (cos and sin of 2 pi / 1024).
        let c=1073721611;let s=6588356;let x=1073741824;let y=0;let i=0;
        while i<1024 {store64(as_table+i*8,(y+16384)>>15);let nx=(x*c-y*s)>>30;let ny=(x*s+y*c)>>30;x=nx;y=ny;i=i+1;}
    }
    return as_rate;
}
