// A device-free, allocation-free (after setup) point-source mixer.
// Millimetres, millidegrees, signed mono PCM16LE. Gains, playback speed,
// transmission loss and room controls use thousandths. Each mixer owns its
// listener, random stream, voice histories and room. No simulation clock.
import "audio.flex";
import "vector.flex";
import "../math/fixed3.flex";

// Listener XYZ, rate, capacity, serial, sin/cos(yaw), near/far, room,
// delay lengths and cursors, damping, random seed, de-click residuals,
// ducking and an optional propagation queue.
// Then 128 stereo accumulator frames, the voice pool and two delay lines.
global SA_BLOCK=128;
global SA_POOL=2240;
global SA_STRIDE=704;
global SA_ID=24;
global SA_CLIP=32;
global SA_POS=40;
global SA_STEP=48;
global SA_GAIN=56;
global SA_PRIORITY=64;
global SA_WALL=72;
global SA_LEFT=80;
global SA_RIGHT=88;
global SA_FILTER=96;
global SA_LOW=104;
global SA_DELAY=112;
global SA_INDEX=120;
global SA_ENV=128;
global SA_RELEASE=136;
global SA_LAST_L=144;
global SA_LAST_R=152;
global SA_RADIUS=160;
global SA_HOLD=168;
global SA_FADE=176;
global SA_HISTORY=192;
global SA_FIELD=184;
global SA_WAVE=104;

// Clips borrow the sample memory. A nonnegative loop point plays the
// attack once and repeats [loop,frames). No guard sample is required.
fn sa_clip_init(c,pcm,frames,rate,loop) {
    if !c || !pcm || frames<1 || frames>2147483647 || rate<8000 || rate>192000 ||
        loop< -1 || loop>=frames {return 0;}
    store64(c,pcm);store64(c+8,frames);store64(c+16,rate);store64(c+24,loop);
    return c;
}
fn sa_clip(pcm,frames,rate,loop) {return sa_clip_init(alloc(32),pcm,frames,rate,loop);}
fn sa_s16(p) {return ((load8(p)|(load8(p+1)<<8))^32768)-32768;}
fn sa_u32(p) {return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);}

// Read PCM WAVE without assuming a 44-byte header. Skip metadata and
// padding. Check every chunk against the supplied byte count before use.
fn sa_wav(data,bytes,loop) {
    if !data || bytes<12 || sa_u32(data)!=0x46464952 || sa_u32(data+8)!=0x45564157 {return 0;}
    let end=sa_u32(data+4)+8;
    if end>bytes {return 0;}
    let i=12;let rate=0;let pcm=0;let frames=0;
    while i+8<=end {
        let kind=sa_u32(data+i);let n=sa_u32(data+i+4);
        i=i+8;if n>end-i {return 0;}
        if kind==0x20746d66 {
            if n<16 || sa_u32(data+i)!=65537 || sa_u32(data+i+12)!=1048578 {return 0;}
            rate=sa_u32(data+i+4);
        }
        if kind==0x61746164 {
            if n%2 {return 0;}
            pcm=data+i;frames=n/2;
        }
        i=i+n+(n&1);
    }
    if i!=end {return 0;}
    return sa_clip(pcm,frames,rate,loop);
}

fn sa_capacity(m) {return load64(m+32);}
fn sa_slot(m,i) {return m+SA_POOL+i*SA_STRIDE;}
fn sa_handle(m,i) {
    if i<0 || i>=sa_capacity(m) {return 0;}
    return load64(sa_slot(m,i)+SA_ID);
}
// A stale handle must never stop or move the new owner of a slot.
fn sa_voice(m,id) {
    if !id || (id&255)>=sa_capacity(m) {return 0;}
    let v=sa_slot(m,id&255);
    if load64(v+SA_ID)!=id {return 0;}
    return v;
}
fn sa_active(m) {
    let n=0;let i=0;
    while i<sa_capacity(m) {if sa_handle(m,i) {n=n+1;}i=i+1;}
    return n;
}
fn sa_zero(p,n) {
    let end=p+n;
    while p<end {store64(p,0);p=p+8;}
}
fn sa_reset(m) {
    let end=sa_slot(m,sa_capacity(m))+8*(load64(m+96)+load64(m+104));
    let field=load64(m+SA_FIELD);
    sa_zero(m+112,end-m-112);
    if field {sa_zero(field+16,32);store64(m+SA_FIELD,field);}
    store64(m+144,7919);
    return m;
}
fn sa_random(m,limit) {
    if limit<=1 {return 0;}
    let seed=(load64(m+144)*1664525+1013904223)&4294967295;
    store64(m+144,seed);return (seed*as_min(limit,1000000000))>>32;
}
fn sa_listener(m,x,y,z,yaw) {
    let field=load64(m+SA_FIELD);
    if field && (x!=game_x(m) || y!=game_y(m) || z!=game_z(m)) {store64(field+40,1);}
    game_vector(m,x,y,z);
    store64(m+48,fixed3_sin(yaw%360000));store64(m+56,fixed3_cos(yaw%360000));
    return m;
}
fn sa_range(m,near,far) {
    if near<1 || far<=near || far>1000000000 {return 0;}
    let field=load64(m+SA_FIELD);
    if field {store64(field+40,1);}
    store64(m+64,near);store64(m+72,far);return m;
}
fn sa_room(m,wet,feedback) {
    store64(m+80,as_clamp(wet,0,1000));store64(m+88,as_clamp(feedback,0,900));return m;
}
// Temporarily lower active background voices for a hit, warning or
// announcement. Gain changes use the same ramp as moving sources.
fn sa_duck(m,below,gain) {
    store64(m+168,as_clamp(below,0,256));store64(m+176,as_clamp(gain,0,1000));return m;
}
fn sa_create(rate,capacity) {
    if rate<8000 || rate>96000 || capacity<1 || capacity>128 {return 0;}
    let l=rate*317/10000;let r=rate*437/10000;
    let m=alloc(SA_POOL+SA_STRIDE*capacity+8*(l+r));
    if !m {return 0;}
    store64(m+24,rate);store64(m+32,capacity);store64(m+40,0);
    store64(m+SA_FIELD,0);
    store64(m+96,l);store64(m+104,r);
    sa_listener(m,0,0,0,0);sa_range(m,2000,40000);sa_room(m,0,0);
    return sa_reset(m);
}
fn sa_distance(m,x,y,z) {
    let far=load64(m+72);
    let dx=as_clamp(x-game_x(m),-far,far);
    let dy=as_clamp(y-game_y(m),-far,far);
    let dz=as_clamp(z-game_z(m),-far,far);
    return fixed3_root(dx*dx+dy*dy+dz*dz);
}
fn sa_sound_speed(m) {
    let f=load64(m+SA_FIELD);if f {return load64(f);}
    return 343000;
}
// Relative emitter velocity in mm/s (subtract the listener velocity).
// Use the propagation speed and bound the shift for fast projectiles.
fn sa_doppler(m,x,y,z,vx,vy,vz) {
    let d=sa_distance(m,x,y,z);
    if !d || d>=load64(m+72) {return 1000;}
    let away=((x-game_x(m))*vx+(y-game_y(m))*vy+(z-game_z(m))*vz)/d;
    let speed=sa_sound_speed(m);
    return speed*1000/(speed+as_clamp(away,-speed/2,speed));
}
fn sa_level(m,d,gain,wall,radius) {
    let far=load64(m+72);let near=as_min(far-1,load64(m+64)+radius);
    if d>=far {return 0;}
    if d>near {
        gain=gain*2*near/(d+near);
        let fade=as_max(near,far*3/4);
        if d>fade {gain=gain*(far-d)/(far-fade);}
    }
    return gain*(1000-wall*62/100)/1000;
}
fn sa_controls(m,v,x,y,z,gain,speed) {
    game_vector(v,x,y,z);store64(v+SA_GAIN,as_clamp(gain,0,4000));
    let rate=load64(load64(v+SA_CLIP)+16);
    store64(v+SA_STEP,rate*as_clamp(speed,125,4000)*65536/(1000*load64(m+24)));
}
fn sa_update(m,id,x,y,z,gain,speed) {
    let v=sa_voice(m,id);if !v {return 0;}
    sa_controls(m,v,x,y,z,gain,speed);return id;
}
fn sa_radius(m,id,mm) {
    let v=sa_voice(m,id);if !v {return 0;}
    store64(v+SA_RADIUS,as_clamp(mm,0,load64(m+72)/2));return id;
}
fn sa_occlude(m,id,wall) {
    let v=sa_voice(m,id);if !v {return 0;}
    store64(v+SA_WALL,as_clamp(wall,0,1000));return id;
}
fn sa_retire(m,v) {
    // Bleed off the most recent contribution, even when a stronger sound
    // needs this slot immediately. Never leave a dangling clip reference.
    store64(m+152,load64(m+152)+load64(v+SA_LAST_L));
    store64(m+160,load64(m+160)+load64(v+SA_LAST_R));
    store64(v+SA_ID,0);store64(v+SA_CLIP,0);
}
fn sa_stop(m,id,ms) {
    let v=sa_voice(m,id);if !v {return 0;}
    store64(v+SA_HOLD,0);
    if ms<=0 {sa_retire(m,v);}
    else {
        let n=as_min(ms,60000)*load64(m+24)/1000;
        store64(v+SA_RELEASE,(load64(v+SA_ENV)+n-1)/n);
    }
    return 1;
}
fn sa_choose(m,priority,level) {
    // Prefer a free slot, then the least important, quietest sound.
    // Equal offers replace the oldest. Releasing voices yield first.
    let chosen=0;let best=priority*4096+level;let i=0;
    while i<sa_capacity(m) {
        let v=sa_slot(m,i);let id=load64(v+SA_ID);
        if !id {return v;}
        let d=sa_distance(m,game_x(v),game_y(v),game_z(v));
        let score=load64(v+SA_PRIORITY)*4096+sa_level(m,d,load64(v+SA_GAIN),load64(v+SA_WALL),load64(v+SA_RADIUS));
        if load64(v+SA_RELEASE) || d>=load64(m+72) {score=0;}
        if score<best || (score==best && (!chosen || id<load64(chosen+SA_ID))) {
            chosen=v;best=score;
        }
        i=i+1;
    }
    return chosen;
}
fn sa_play(m,clip,x,y,z,gain,speed,priority) {
    if !clip || gain<=0 {return 0;}
    let level=sa_level(m,sa_distance(m,x,y,z),as_min(gain,4000),0,0);
    if !level {return 0;}
    priority=as_clamp(priority,0,255);
    let chosen=sa_choose(m,priority,level);
    if !chosen {return 0;}
    if load64(chosen+SA_ID) {sa_retire(m,chosen);}
    sa_zero(chosen,SA_STRIDE);
    let serial=load64(m+40)+256;store64(m+40,serial);
    let handle=serial+(chosen-m-SA_POOL)/SA_STRIDE;
    store64(chosen+SA_ID,handle);store64(chosen+SA_CLIP,clip);
    store64(chosen+SA_PRIORITY,priority);store64(chosen+SA_ENV,16777216);
    sa_controls(m,chosen,x,y,z,gain,speed);
    return handle;
}

// Time of flight for world emitters. Set up once before emitting. The
// propagation clock advances only in sa_mix / sa_mix_over. In-flight sounds
// do not reserve voices, and the original sa_play path stays immediate.
// Field: mm/s, capacity, count, audio frame, next arrival, listener moved.
// Waves: XYZ, emitted frame, arrival frame, clip, gain, rate, priority,
// optional emitter, hold and release in ms, loop command serial.
fn sa_propagation(m,speed,capacity) {
    if !m || speed<1 || speed>1000000000 || capacity<1 || capacity>65536 {return 0;}
    let f=load64(m+SA_FIELD);
    if f {
        if load64(f+16) || capacity!=load64(f+8) {return 0;}
    }else{
        f=alloc(48+capacity*SA_WAVE);if !f {return 0;}
        sa_zero(f,48);store64(m+SA_FIELD,f);
    }
    store64(f,speed);store64(f+8,capacity);
    return m;
}
fn sa_pending(m) {
    let f=load64(m+SA_FIELD);if !f {return 0;}
    return load64(f+16);
}
// Bind a game_vector (or the position at the start of an entity). The
// emitter borrows the position and clip. Each emission freezes its origin.
fn sa_emitter(m,clip,at,gain,speed,priority) {
    if !m || !clip || !at || gain<=0 {return 0;}
    if !load64(m+SA_FIELD) && !sa_propagation(m,343000,128) {return 0;}
    let e=alloc(72);if !e {return 0;}
    store64(e,m);store64(e+8,clip);store64(e+16,at);store64(e+24,gain);
    store64(e+32,speed);store64(e+40,priority);sa_zero(e+48,24);
    return e;
}
fn sa_emitter_voice(e) {
    if !e {return 0;}
    let id=load64(e+48);if sa_voice(load64(e),id) {return id;}
    return 0;
}
fn sa_arrival(m,f,w) {
    let d=as_min(load64(m+72),sa_distance(m,game_x(w),game_y(w),game_z(w)));
    let speed=load64(f);
    return load64(w+24)+(d*load64(m+24)+speed-1)/speed;
}
fn sa_enqueue(m,clip,at,gain,speed,priority,e,hold,fade) {
    let f=load64(m+SA_FIELD);
    if !f || load64(f+16)>=load64(f+8) {return 0;}
    let n=load64(f+16);let w=f+48+n*SA_WAVE;
    game_vector(w,game_x(at),game_y(at),game_z(at));
    store64(w+24,load64(f+24));
    let due=sa_arrival(m,f,w);
    store64(w+32,due);store64(w+40,clip);store64(w+48,gain);store64(w+56,speed);
    store64(w+64,priority);store64(w+72,e);store64(w+80,hold);store64(w+88,fade);
    // A close stop can overtake a distant start if the source teleports.
    // Only loop controls supersede older arrivals. One-shots are independent.
    let serial=0;
    if e && load64(load64(e+8)+24)>=0 {
        serial=load64(e+56)+1;store64(e+56,serial);
    }
    store64(w+96,serial);
    if !n || due<load64(f+32) {store64(f+32,due);}
    store64(f+16,n+1);
    return 1;
}
// Reuse a looping voice across pulses. An optional hold counts down from
// the most recent arrival, so a held sound can end while the source is gone.
fn sa_emit_for(e,hold,fade) {
    if !e || hold<0 || hold>60000 || fade<0 || fade>60000 {return 0;}
    return sa_enqueue(load64(e),load64(e+8),load64(e+16),load64(e+24),
        load64(e+32),load64(e+40),e,hold,fade);
}
fn sa_emit(e) {return sa_emit_for(e,0,0);}
fn sa_emit_stop(e,fade) {
    if !e || fade<0 || fade>60000 {return 0;}
    return sa_enqueue(load64(e),0,load64(e+16),0,0,0,e,0,fade);
}
// One-shot from a temporary point, e.g. a collision contact. No allocation.
fn sa_emit_at(m,clip,at,gain,speed,priority) {
    if !m || !clip || !at || gain<=0 || load64(clip+24)>=0 {return 0;}
    return sa_enqueue(m,clip,at,gain,speed,priority,0,0,0);
}
fn sa_receive(m,w) {
    let clip=load64(w+40);let gain=load64(w+48);let speed=load64(w+56);
    let e=load64(w+72);let hold=load64(w+80);let fade=load64(w+88);
    let serial=load64(w+96);
    if serial {
        if serial<=load64(e+64) {return 0;}
        store64(e+64,serial);
    }
    if !clip {return sa_stop(m,load64(e+48),fade);}
    let x=game_x(w);let y=game_y(w);let z=game_z(w);
    let id=0;
    if e && load64(clip+24)>=0 {
        let v=sa_voice(m,load64(e+48));
        if v && !load64(v+SA_RELEASE) {id=sa_update(m,load64(e+48),x,y,z,gain,speed);}
    }
    if !id {id=sa_play(m,clip,x,y,z,gain,speed,load64(w+64));}
    if !id {return 0;}
    if e {store64(e+48,id);}
    let voice=sa_voice(m,id);let rate=load64(m+24);
    store64(voice+SA_HOLD,hold*rate/1000);
    let n=fade*rate/1000;
    if n {store64(voice+SA_FADE,(16777216+n-1)/n);}
    else {store64(voice+SA_FADE,0);}
    return id;
}
// Split at the exact first audible sample. A moved listener changes travel
// distance from the *original* point. Preserve emission order for ties.
fn sa_wave_block(m,f,count) {
    let now=load64(f+24);let n=load64(f+16);let moved=load64(f+40);
    if n && (moved || load64(f+32)<=now) {
        let i=0;let keep=0;let next=0;
        while i<n {
            let w=f+48+i*SA_WAVE;let due=load64(w+32);
            if moved {due=sa_arrival(m,f,w);store64(w+32,due);}
            if due<=now {sa_receive(m,w);}
            else {
                if !keep || due<next {next=due;}
                if keep!=i {
                    let dst=f+48+keep*SA_WAVE;let k=0;
                    while k<SA_WAVE {store64(dst+k,load64(w+k));k=k+8;}
                }
                keep=keep+1;
            }
            i=i+1;
        }
        n=keep;store64(f+16,n);store64(f+32,next);store64(f+40,0);
    }
    if n {count=as_min(count,load64(f+32)-now);}
    store64(f+24,now+count);
    return count;
}

// The opposite ear hears the wave up to about 0.6 ms later. A fractional
// tap and slewed position avoid a zipper noise when an emitter crosses us.
fn sa_tap(history,index,delay) {
    let n=index-(delay>>8);let a=load64(history+(n&63)*8);
    return a+((load64(history+((n-1)&63)*8)-a)*(delay&255)>>8);
}
fn sa_render_voice(m,v,bus,count) {
    let rate=load64(m+24);let wall=load64(v+SA_WALL);
    let distance=sa_distance(m,game_x(v),game_y(v),game_z(v));
    let radius=load64(v+SA_RADIUS);
    let gain=sa_level(m,distance,load64(v+SA_GAIN),wall,radius);
    if load64(v+SA_PRIORITY)<load64(m+168) {gain=gain*load64(m+176)/1000;}
    let pan=0;let rear=0;
    if distance && gain {
        let x=game_x(v)-game_x(m);let z=game_z(v)-game_z(m);
        let sin=load64(m+48);let cos=load64(m+56);
        // Soften the direction of sources passing through the listener.
        let scale=as_max(distance+radius/2,500)*1000;
        pan=as_clamp((x*cos+z*sin)/scale,-1000,1000);
        rear=as_clamp((z*cos-x*sin)/scale,0,1000);
    }
    // Constant-power stereo with some cross-feed even at 90 degrees.
    let target_l=gain*fixed3_root(1000000-pan*900);
    let target_r=gain*fixed3_root(1000000+pan*900);
    let target_delay=pan*rate*256/1600000;
    // One-pole damping. A wall also reduces the direct level; an emitter
    // directly behind the player primarily loses high frequencies.
    let loss=wall*35+rear*4+as_min(distance/12,4500);
    let target_filter=32768*24000/(24000+loss*rate/4000);
    let left=load64(v+SA_LEFT);let right=load64(v+SA_RIGHT);
    let low=load64(v+SA_LOW);let filter=load64(v+SA_FILTER);
    let delay=load64(v+SA_DELAY);let index=load64(v+SA_INDEX);
    let c=load64(v+SA_CLIP);let samples=load64(c);
    let frames=load64(c+8);let loop=load64(c+24);
    let pos=load64(v+SA_POS);let step=load64(v+SA_STEP);
    let env=load64(v+SA_ENV);let release=load64(v+SA_RELEASE);
    let hold=load64(v+SA_HOLD);
    let slew=rate/600;let hist=v+SA_HISTORY;let end=frames*65536;
    if !filter {filter=target_filter;delay=target_delay;}
    let last_l=0;let last_r=0;let i=0;
    while i<count && env>0 {
        let value=0;
        if pos<end {
            let frame=pos>>16;let next=frame+1;
            if next==frames {next=loop;}
            let a=sa_s16(samples+frame*2);let b=0;
            if next>=0 {b=sa_s16(samples+next*2);}
            value=a+((b-a)*(pos&65535)>>16);
        }
        pos=pos+step;
        if pos>=end && loop>=0 {
            pos=loop*65536+(pos-end)%((frames-loop)*65536);
        }
        if left!=target_l {left=as_approach(left,target_l,slew);}
        if right!=target_r {right=as_approach(right,target_r,slew);}
        if filter!=target_filter {filter=as_approach(filter,target_filter,slew);}
        if delay!=target_delay {delay=as_approach(delay,target_delay,slew);}
        low=(low*(32768-filter)+value*filter)/32768;
        store64(hist+index*8,low);
        let l=low;let r=low;
        if delay>0 {l=sa_tap(hist,index,delay);}
        if delay<0 {r=sa_tap(hist,index,-delay);}
        index=(index+1)&63;
        last_l=l*left*env/16777216000000;
        last_r=r*right*env/16777216000000;
        store64(bus,load64(bus)+last_l);store64(bus+8,load64(bus+8)+last_r);
        bus=bus+16;i=i+1;
        env=env-release;
        if hold {
            hold=hold-1;
            if !hold {release=load64(v+SA_FADE);if !release {env=0;}}
        }
        // Let the filter and the far ear drain after a one-shot.
        if pos>=end+step*(rate/400) {env=0;}
    }
    if env<=0 {store64(v+SA_ID,0);store64(v+SA_CLIP,0);return 0;}
    store64(v+SA_LEFT,left);store64(v+SA_RIGHT,right);
    store64(v+SA_LOW,low);store64(v+SA_FILTER,filter);
    store64(v+SA_DELAY,delay);store64(v+SA_INDEX,index);
    store64(v+SA_HOLD,hold);store64(v+SA_RELEASE,release);
    store64(v+SA_POS,pos);store64(v+SA_ENV,env);
    store64(v+SA_LAST_L,last_l);store64(v+SA_LAST_R,last_r);
    return 1;
}

// Unequal, damped delays with a rotating feedback matrix. Feedback is
// bounded below unity even with a fully correlated stereo input.
fn sa_output(m,bus,out,count,overlay) {
    let wet=load64(m+80);let feedback=load64(m+88);
    let nl=load64(m+96);let nr=load64(m+104);
    let il=load64(m+112);let ir=load64(m+120);
    let hl=load64(m+128);let hr=load64(m+136);
    let dl=sa_slot(m,sa_capacity(m));let dr=dl+nl*8;
    let tail_l=load64(m+152);let tail_r=load64(m+160);
    let fade=load64(m+24)/1000;
    let i=0;
    while i<count {
        let l=load64(bus)+tail_l;let r=load64(bus+8)+tail_r;
        tail_l=tail_l*(fade-1)/fade;tail_r=tail_r*(fade-1)/fade;
        hl=(hl+load64(dl+il*8))/2;hr=(hr+load64(dr+ir*8))/2;
        store64(dl+il*8,(l*3+r)/4+(hl+hr)*feedback/1415);
        store64(dr+ir*8,(r*3+l)/4+(hr-hl)*feedback/1415);
        il=il+1;ir=ir+1;if il==nl {il=0;}if ir==nr {ir=0;}
        l=l+hl*wet/1000;r=r+hr*wet/1000;
        // Non-spatial UI and synth beds may be mixed in dry.
        if overlay {l=l+sa_s16(out);r=r+sa_s16(out+2);}
        out=as_stereo_s16(out,as_limit(l),as_limit(r));
        bus=bus+16;i=i+1;
    }
    store64(m+112,il);store64(m+120,ir);store64(m+128,hl);store64(m+136,hr);
    store64(m+152,tail_l);store64(m+160,tail_r);
    return out;
}
fn sa_render(m,out,frames,overlay) {
    if !out || frames<0 {return 0;}
    let left=frames;let bus=m+192;
    let field=load64(m+SA_FIELD);
    while left {
        let count=as_min(left,SA_BLOCK);
        if field {count=sa_wave_block(m,field,count);}
        sa_zero(bus,count*16);
        let i=0;
        while i<sa_capacity(m) {
            let v=sa_slot(m,i);
            if load64(v+SA_ID) {sa_render_voice(m,v,bus,count);}
            i=i+1;
        }
        out=sa_output(m,bus,out,count,overlay);
        left=left-count;
    }
    return frames;
}
fn sa_mix(m,out,frames) {return sa_render(m,out,frames,0);}
fn sa_mix_over(m,out,frames) {return sa_render(m,out,frames,1);}

// Query the nearest intervening box in a game_solids list or a game_region
// result. Leave a small margin at both ends for impacts on the near face
// of a wall. Return its one-based index so the game can select a material
// response. The query never mutates physics contact or broad-phase state.
fn sa_blocker(m,id,solids,margin) {
    let v=sa_voice(m,id);
    if !v || !solids {return 0;}
    let d=sa_distance(m,game_x(v),game_y(v),game_z(v));
    if d<=as_max(0,margin)*2 || d>=load64(m+72) {return 0;}
    let skip=as_max(0,margin)*1000000/d;
    let best=1000000-skip;let hit=0;let i=0;
    while i<load64(solids) {
        let b=solids+16+i*48;
        let lo=skip;let hi=best;let axis=0;
        while axis<24 && lo<hi {
            let from=load64(m+axis);let delta=load64(v+axis)-from;
            let a=load64(b+axis)-from;let z=load64(b+axis+24)-from;
            if !delta {
                if a>0 || z<0 {hi=0;}
            }else {
                if delta<0 {let tmp=a;a=z;z=tmp;}
                lo=as_max(lo,a*1000000/delta);hi=as_min(hi,z*1000000/delta);
            }
            axis=axis+8;
        }
        if lo<hi {best=lo;hit=i+1;}
        i=i+1;
    }
    return hit;
}
