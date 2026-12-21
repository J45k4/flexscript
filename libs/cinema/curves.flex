import "math.flex";

// Header: count, capacity (negative for a borrowed channel).
// Keys: ms, value, mode, in/s, out/s.
// A mode selects the outgoing segment. A manual key also supplies the
// incoming slope when the preceding segment is cubic.
global CINE_AUTO = 0;
global CINE_LINEAR = 1;
global CINE_HOLD = 2;
global CINE_HERMITE = 3;
global CINE_KEY_BYTES = 40;
global CINE_MAX_KEYS = 1048576;
global CINE_MAX_MS = 2147483647;

fn cine__track_bytes(capacity) {return 16+capacity*CINE_KEY_BYTES;}

fn cine_track(capacity) {
    if capacity<1 || capacity>CINE_MAX_KEYS {return 0;}
    let t=alloc(cine__track_bytes(capacity));
    if t<=0 {return 0;}
    store64(t+8,capacity);
    return t;
}

fn cine_capacity(t) {
    if !t {return 0;}
    let capacity=cine__abs(load64(t+8));
    if capacity<1 || capacity>CINE_MAX_KEYS || load64(t)<0 || load64(t)>capacity {return 0;}
    return capacity;
}

fn cine_track_free(t) {
    let capacity=cine_capacity(t);
    if !capacity || load64(t+8)<0 {return 0;}
    return syscall(11,t,cine__track_bytes(capacity),0,0,0,0)==0;
}

fn cine_count(t) {if !cine_capacity(t) {return 0;}return load64(t);}

// Copy keys between standalone tracks and sequence channels. The receiver
// keeps its own storage and capacity. No partial copy if it is too small.
fn cine_copy_keys(dst,src) {
    let capacity=cine_capacity(dst);
    if !capacity || !cine_capacity(src) || load64(src)>capacity {return 0;}
    cine__copy_words(dst+16,src+16,load64(src)*CINE_KEY_BYTES);
    store64(dst,load64(src));
    return 1;
}

fn cine_key_at(t,index) {
    if index<0 || index>=cine_count(t) {return 0;}
    return t+16+index*CINE_KEY_BYTES;
}

// First key >= time, or count at the end.
fn cine__lower(t,time_ms) {
    let lo=0;
    let hi=load64(t);
    while lo<hi {
        let mid=(lo+hi)/2;
        if load64(t+16+mid*CINE_KEY_BYTES)<time_ms {lo=mid+1;}
        else {hi=mid;}
    }
    return lo;
}

fn cine__time_ok(ms) {return ms>= -CINE_MAX_MS && ms<=CINE_MAX_MS;}

fn cine__can_key(t,ms) {
    let capacity=cine_capacity(t);
    if !capacity || !cine__time_ok(ms) {return 0;}
    if load64(t)<capacity {return 1;}
    let p=cine_key_at(t,cine__lower(t,ms));
    return p && load64(p)==ms;
}

// Move complete records, taking overlap into account.
fn cine__insert(p,end,stride) {
    while end>p {
        end=end-8;
        store64(end+stride,load64(end));
    }
    return 0;
}

fn cine__remove(p,end,stride) {
    while p+stride<end {
        store64(p,load64(p+stride));
        p=p+8;
    }
    return 0;
}

fn cine_key_curve(t,time_ms,value,mode,in_rate,out_rate) {
    let capacity=cine_capacity(t);
    if !capacity || !cine__time_ok(time_ms) || mode<CINE_AUTO || mode>CINE_HERMITE {return 0;}
    let index=cine__lower(t,time_ms);
    let p=t+16+index*CINE_KEY_BYTES;
    let n=load64(t);
    if index==n || load64(p)!=time_ms {
        if n>=capacity {return 0;}
        cine__insert(p,t+16+n*CINE_KEY_BYTES,CINE_KEY_BYTES);
        store64(t,n+1);
    }
    store64(p,time_ms);
    store64(p+8,value);
    store64(p+16,mode);
    store64(p+24,in_rate);
    store64(p+32,out_rate);
    return 1;
}

fn cine_key(t,time_ms,value) {
    return cine_key_curve(t,time_ms,value,CINE_AUTO,0,0);
}

fn cine_remove_key(t,time_ms) {
    if !cine_capacity(t) {return 0;}
    let p=cine_key_at(t,cine__lower(t,time_ms));
    if !p || load64(p)!=time_ms {return 0;}
    cine__remove(p,t+16+load64(t)*CINE_KEY_BYTES,CINE_KEY_BYTES);
    store64(t,load64(t)-1);
    return 1;
}

// Use the language's portable binary64 arithmetic for wide values that
// cannot carry the ordinary Q30 fractional part alongside the integer.
fn cine__delta(a,b) {
    let d=b-a;
    if (b>a && d<0) || (b<a && d>0) {
        return f64_sub(f64_from_i64(b),f64_from_i64(a));
    }
    return f64_from_i64(d);
}

// Scale each slope by the segment duration. At an automatic key use the
// smaller neighbouring secant, or zero when the direction reverses.
fn cine__wide_tangent(p,neighbor,delta,span,incoming) {
    if load64(p+16)==CINE_HERMITE {
        let rate=load64(p+32);
        if incoming {rate=load64(p+24);}
        return f64_div(f64_mul(f64_from_i64(rate),span),f64_from_i64(1000));
    }
    if !neighbor {return delta;}
    let v=cine__delta(load64(p+8),load64(neighbor+8));
    let dt=f64_from_i64(load64(neighbor)-load64(p));
    let other=f64_div(f64_mul(v,span),dt);
    if f64_sign(delta)!=f64_sign(other) {return 0;}
    if f64_magnitude(other)<f64_magnitude(delta) {return other;}
    return delta;
}

// Split by the actual duration before multiplying. Even the full signed
// value range then fits without quantising the interpolation fraction.
fn cine__mix(a,b,u,span) {
    let v=span-u;
    let base=(a/span)*v+(b/span)*u;
    if span<=3037000499 {return base+cine__round((a%span)*v+(b%span)*u,span);}
    let x=f64_mul(f64_from_i64(a%span),f64_from_i64(v));
    let y=f64_mul(f64_from_i64(b%span),f64_from_i64(u));
    return base+f64_to_i64_round(f64_div(f64_add(x,y),f64_from_i64(span)));
}

// Multiply the tangent by its signed basis coefficient *before* rounding.
// A 10 units/s tangent on a 16 ms interval would otherwise round to zero.
fn cine__weighted_tangent(p,neighbor,delta,span,incoming,weight) {
    if !weight {return 0;}
    let v=0;
    if load64(p+16)==CINE_HERMITE {
        let rate=load64(p+32);
        if incoming {rate=load64(p+24);}
        v=cine__scale(rate,cine__abs(weight)*span,1000);
    }
    else {
        let base=delta*weight;
        if !neighbor || !delta {return base;}
        let a=load64(p+8);
        let b=load64(neighbor+8);
        let dt=load64(neighbor)-load64(p);
        if dt<0 {let tmp=a;a=b;b=tmp;dt= -dt;}
        if (delta>0 && b<=a) || (delta<0 && b>=a) {return 0;}
        let other=b-a;
        if (b>a && other<0) || (b<a && other>0) {return base;}
        v=cine__scale(other,cine__abs(weight)*span,dt);
        if v< -cine__abs(base) || v>cine__abs(base) {return base;}
    }
    if weight<0 {return -v;}
    return v;
}

fn cine__small_curve(t,lo,p,next,a,d,elapsed,span,velocity) {
    let q=1073741824;
    let u=cine__scale(elapsed,q,span*1000);
    let u2=cine__round(u*u,q);
    let u3=cine__round(u2*u,q);
    let h=3*u2-2*u3;
    let left=u-2*u2+u3;
    let right=u2-u3;
    if velocity {
        h=6*(u-u2);
        left=q-4*u+3*u2;
        right=2*u-3*u2;
    }
    let v=d*h+cine__weighted_tangent(p,cine_key_at(t,lo-1),d,span,0,left)
        -cine__weighted_tangent(next,cine_key_at(t,lo+2),d,span,1,right);
    if velocity {return cine__scale(v,1000,q*span);}
    return cine__sum(a,cine__round(v,q));
}

fn cine__evaluate(t,us,velocity) {
    let n=cine_count(t);
    if !n {return 0;}
    let first=t+16;
    let last=first+(n-1)*CINE_KEY_BYTES;
    // A negative derivative request uses the segment to the left of
    // an exact key. This is the outgoing segment during reverse playback.
    let left=velocity<0;
    if us<load64(first)*1000 || (left && us==load64(first)*1000) {
        if velocity {return 0;}
        return load64(first+8);
    }
    if us>load64(last)*1000 || (!left && us==load64(last)*1000) {
        if velocity {return 0;}
        return load64(last+8);
    }
    let lo=0;
    let hi=n-1;
    while hi-lo>1 {
        let mid=(hi+lo)/2;
        let key_us=load64(first+mid*CINE_KEY_BYTES)*1000;
        if key_us<us || (!left && key_us==us) {lo=mid;}
        else {hi=mid;}
    }
    let p=first+lo*CINE_KEY_BYTES;
    let next=p+CINE_KEY_BYTES;
    let a=load64(p+8);
    let b=load64(next+8);
    let mode=load64(p+16);
    let elapsed=us-load64(p)*1000;
    if !elapsed && !velocity {return a;}
    if mode==CINE_HOLD {
        if velocity {return 0;}
        return a;
    }
    let span=load64(next)-load64(p);
    if mode==CINE_LINEAR || (n==2 && mode==CINE_AUTO && load64(next+16)!=CINE_HERMITE) {
        if velocity {
            let d=b-a;
            if (b>a && d<0) || (b<a && d>0) {
                return f64_to_i64_round(f64_div(f64_mul(cine__delta(a,b),f64_from_i64(1000)),f64_from_i64(span)));
            }
            return cine__scale(d,1000,span);
        }
        return cine__mix(a,b,elapsed,span*1000);
    }
    // Keep at least six guard bits below a unit when the Q30 time
    // coefficient is multiplied by a change or an endpoint tangent.
    // Velocity divides by segment length, so shorten that bound too.
    let change=b-a;
    let bound=16777216;
    if velocity && span<1000 {bound=bound*span/1000;}
    let limit=bound*1000/span;
    if change>= -bound && change<=bound &&
       ((b>=a && change>=0) || (b<a && change<0)) &&
       (mode!=CINE_HERMITE || (load64(p+32)>= -limit && load64(p+32)<=limit)) &&
       (load64(next+16)!=CINE_HERMITE || (load64(next+24)>= -limit && load64(next+24)<=limit)) {
        return cine__small_curve(t,lo,p,next,a,change,elapsed,span,velocity);
    }
    let duration=f64_from_i64(span);
    let u=f64_div(f64_from_i64(elapsed),f64_from_i64(span*1000));
    let delta=cine__delta(a,b);
    let m0=cine__wide_tangent(p,cine_key_at(t,lo-1),delta,duration,0);
    let m1=cine__wide_tangent(next,cine_key_at(t,lo+2),delta,duration,1);
    // p(u) = a + m0*u + c*u^2 + d*u^3, evaluated in Horner form.
    let l=f64_sub(delta,m0);
    let r=f64_sub(m1,delta);
    let c=f64_sub(f64_add(l,l),r);
    let d=f64_sub(r,l);
    if velocity {
        let v=f64_add(f64_add(c,c),f64_mul(u,f64_add(d,f64_add(d,d))));
        v=f64_add(m0,f64_mul(u,v));
        return f64_to_i64_round(f64_div(f64_mul(v,f64_from_i64(1000)),duration));
    }
    let offset=f64_mul(u,f64_add(m0,f64_mul(u,f64_add(c,f64_mul(u,d)))));
    // Keep an exact integer origin for large, closely spaced coordinates.
    if (a>9007199254740991 || a< -9007199254740991) && f64_exponent(offset)<1086 {
        return cine__sum(a,f64_to_i64_round(offset));
    }
    return f64_to_i64_round(f64_add(f64_from_i64(a),offset));
}

fn cine_value_us(t,time_us) {return cine__evaluate(t,time_us,0);}
fn cine_velocity_us(t,time_us) {return cine__evaluate(t,time_us,1);}
fn cine_value(t,time_ms) {
    if time_ms< -CINE_MAX_MS {time_ms= -CINE_MAX_MS;}
    if time_ms>CINE_MAX_MS {time_ms=CINE_MAX_MS;}
    return cine_value_us(t,time_ms*1000);
}
