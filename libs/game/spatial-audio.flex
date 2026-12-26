// A device-free, allocation-free (after setup) point-source mixer.
// Millimetres, millidegrees, signed mono PCM16LE. Gains, playback speed,
// transmission loss and room controls use thousandths. Each mixer owns its
// listener, random stream, voice histories and room. No simulation clock.
import "audio.flex";
import "vector.flex";
import "../math/fixed3.flex";

// Listener XYZ, rate, capacity, serial, sin/cos(yaw), near/far, room,
// delay lengths and cursors, damping, random seed and de-click residuals.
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
global SA_HISTORY=192;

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
    sa_zero(m+112,end-m-112);
    store64(m+144,7919);
    return m;
}
fn sa_random(m,limit) {
    if limit<=1 {return 0;}
    let seed=(load64(m+144)*1664525+1013904223)&4294967295;
    store64(m+144,seed);return (seed*as_min(limit,1000000000))>>32;
}
fn sa_listener(m,x,y,z,yaw) {
    game_vector(m,x,y,z);
    store64(m+48,fixed3_sin(yaw%360000));store64(m+56,fixed3_cos(yaw%360000));
    return m;
}
fn sa_range(m,near,far) {
    if near<1 || far<=near || far>1000000000 {return 0;}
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
// Relative emitter velocity in mm/s (subtract the listener velocity).
// For a 343 m/s speed of sound, a receding source shifts down. Bound the
// factor for teleports and fast projectiles crossing the listener.
fn sa_doppler(m,x,y,z,vx,vy,vz) {
    let d=sa_distance(m,x,y,z);
    if !d || d>=load64(m+72) {return 1000;}
    let away=((x-game_x(m))*vx+(y-game_y(m))*vy+(z-game_z(m))*vz)/d;
    return 343000000/(343000+as_clamp(away,-171500,343000));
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
        // Let the filter and the far ear drain after a one-shot.
        if pos>=end+step*(rate/400) {env=0;}
    }
    if env<=0 {store64(v+SA_ID,0);store64(v+SA_CLIP,0);return 0;}
    store64(v+SA_LEFT,left);store64(v+SA_RIGHT,right);
    store64(v+SA_LOW,low);store64(v+SA_FILTER,filter);
    store64(v+SA_DELAY,delay);store64(v+SA_INDEX,index);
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
    while left {
        let count=as_min(left,SA_BLOCK);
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
