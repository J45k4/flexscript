// FXPA v1. Header and emitter records are also the on-disk representation.
// No pointers, padding or simulation state in the asset.
global FXPA_MAGIC=0x0000000141505846;
global FXPA_STRIDE=344;
global FXPA_LIMIT=32;

fn fx_asset_count(a) {if !a {return 0;}return load64(a+8);}
fn fxpa_record(a,i) {return a+16+i*FXPA_STRIDE;}
fn fxpa_valid(f,v) {
    if f<0 || f>=43 {return 0;}
    if f==42 {return v==0 || v==1;}
    if f>=40 {return v>=0 && v<=1000;}
    if f==0 || f==8 {return v>=0 && v<=100000;}
    if f==1 {return v>0 && v<=600000;}
    if f==5 || f==16 || f==17 {return v>=0 && v<=0xffffff;}
    if f==6 || f==7 {return v>=0 && v<=86400000;}
    if f==9 {return v>=0 && v<=4;}
    if f==11 || (f>=14 && f<=15) || (f>=18 && f<=20) {return v>=0 && v<=1000;}
    if f==27 {return v>=0 && v<=32;}
    if f==28 {return v>=1 && v<=4096;}
    if f==29 {return v>=0 && v<=2;}
    if f==30 {return v>=0 && v<=3;}
    if f==3 || (f>=21 && f<=26) || f>=31 {return v>=-1000000 && v<=1000000;}
    return v>=0 && v<=1000000;
}
fn fx_asset_get(a,i,f) {
    if i<0 || i>=fx_asset_count(a) || f<0 || f>=43 {return 0;}
    return load64(fxpa_record(a,i)+8*f);
}
fn fx_asset_set(a,i,f,v) {
    if i<0 || i>=fx_asset_count(a) || !fxpa_valid(f,v) {return 0;}
    let p=fxpa_record(a,i);
    // Keep a flat gradient linked to the editor's base color.
    if f==5 && load64(p+128)==load64(p+40) && load64(p+136)==load64(p+40) {
        store64(p+128,v);store64(p+136,v);
    }
    store64(p+8*f,v);return 1;
}
fn fx_asset_add(a) {
    let i=fx_asset_count(a);
    if !a || i>=FXPA_LIMIT {return -1;}
    let p=fxpa_record(a,i);
    let j=0;
    while j<FXPA_STRIDE {store64(p+j,0);j=j+8;}
    store64(a+8,i+1);
    store64(p,80);store64(p+8,1500);store64(p+16,3500);store64(p+24,-4000);
    store64(p+32,80);fx_asset_set(a,i,5,0xffac42);
    store64(p+72,2);store64(p+88,450);store64(p+96,1000);store64(p+104,1000);
    store64(p+112,1000);store64(p+120,1000);store64(p+144,1000);
    store64(p+208,-1000000);store64(p+224,1);
    store64(p+320,1000);store64(p+328,1000);
    return i;
}
fn fx_asset_new() {
    let a=alloc(16+FXPA_LIMIT*FXPA_STRIDE);
    if a<=0 {return 0;}
    store64(a,FXPA_MAGIC);store64(a+8,0);fx_asset_add(a);return a;
}
fn fxpa_io(fd,op,p,n) {
    while n>0 {
        let k=syscall(op,fd,p,n,0,0,0);
        if k!=-4 {
            if k<=0 {return 0;}
            n=n-k;p=p+k;
        }
    }
    return 1;
}
fn fx_asset_save(a,path) {
    if !a || !path {return 0;}
    let fd=syscall(2,path,0x80241,420,0,0,0);
    if fd<0 {return 0;}
    let ok=fxpa_io(fd,1,a,16+fx_asset_count(a)*FXPA_STRIDE);
    return syscall(3,fd,0,0,0,0,0)==0 && ok;
}
fn fxpa_read(fd,a) {
    if !fxpa_io(fd,0,a,16) || load64(a)!=FXPA_MAGIC {return 0;}
    let n=fx_asset_count(a);
    if n<1 || n>FXPA_LIMIT || !fxpa_io(fd,0,a+16,n*FXPA_STRIDE) {return 0;}
    let extra=syscall(0,fd,a,1,0,0,0);
    if extra!=0 {return 0;}
    let i=0;
    while i<n {
        let f=0;
        while f<43 {
            if !fxpa_valid(f,fx_asset_get(a,i,f)) {return 0;}
            f=f+1;
        }
        i=i+1;
    }
    return 1;
}
fn fx_asset_load(path) {
    if !path {return 0;}
    let fd=syscall(2,path,0x80000,0,0,0,0);
    if fd<0 {return 0;}
    let a=fx_asset_new();
    let ok=a && fxpa_read(fd,a);
    syscall(3,fd,0,0,0,0,0);
    if !ok {fx_asset_free(a);return 0;}
    return a;
}

// Equal-spaced linear keys, t in thousandths of lifetime.
fn fx_curve(start,mid,end,t) {
    if t<=0 {return start;}
    if t>=1000 {return end;}
    if t<500 {return start+(mid-start)*t/500;}
    return mid+(end-mid)*(t-500)/500;
}
fn fx_gradient(start,mid,end,t) {
    let shift=0;let rgb=0;
    while shift<24 {
        let c=fx_curve((start>>shift)&255,(mid>>shift)&255,(end>>shift)&255,t);
        rgb=rgb|(c<<shift);shift=shift+8;
    }
    return rgb;
}
fn fx_sim_new(capacity) {
    if capacity<1 || capacity>1000000 {return 0;}
    let s=alloc(24+capacity*112);
    if s<=0 {return 0;}
    store64(s,capacity);store64(s+8,0);store64(s+16,0);return s;
}
fn fx_sim_count(s) {if !s {return 0;}return load64(s+8);}
fn fx_sim_get(s,i,f) {
    if i<0 || i>=fx_sim_count(s) || f<0 || f>=14 {return 0;}
    return load64(s+24+i*112+f*8);
}
fn fxpa_hash(n) {
    n=((n^(n>>16))*73244475)&0xffffffff;
    n=((n^(n>>16))*73244475)&0xffffffff;
    return n^(n>>16);
}
fn fxpa_length(n) {
    let x=2048;
    while x*x>n {x=(x+n/x)/2;}
    if x==0 {return 1;}
    return x;
}
fn fxpa_vertex(p,f,u,v) {
    return (load64(p+f)*(1000-u-v)+load64(p+f+24)*u+load64(p+f+48)*v)/1000;
}
fn fxpa_particle(s,a,i,seed,age,ox,oy,oz) {
    let p=fxpa_record(a,i);
    let life=load64(p+8);
    if age>life {age=life;}
    let t=age*1000/life;
    let shape=load64(p+72);let radius=load64(p+80);
    let h=fxpa_hash(seed);
    let x=h%2001-1000;let y=(h/2001)%2001-1000;let z=fxpa_hash(h)%2001-1000;
    ox=ox+load64(p+184);oy=oy+load64(p+192);oz=oz+load64(p+200);
    if shape==3 {
        ox=ox+x*radius/1000;oy=oy+y*radius/1000;oz=oz+z*radius/1000;
    }
    if shape==4 {
        let u=h%1001;let v=(h/1001)%1001;
        if u+v>1000 {u=1000-u;v=1000-v;}
        ox=ox+fxpa_vertex(p,248,u,v);oy=oy+fxpa_vertex(p,256,u,v);oz=oz+fxpa_vertex(p,264,u,v);
    }
    if shape==2 {x=x*load64(p+88)/1000;y=1000;z=z*load64(p+88)/1000;}
    if shape>=3 {x=0;y=1000;z=0;}
    let norm=fxpa_length(x*x+y*y+z*z);
    if shape==1 {ox=ox+x*radius/norm;oy=oy+y*radius/norm;oz=oz+z*radius/norm;}
    let speed=load64(p+16);
    let vx=x*speed/norm;let vy=y*speed/norm;let vz=z*speed/norm;
    let g=load64(p+24);
    let floor_y=load64(p+208);
    let hit=0;
    if floor_y> -1000000 && oy+vy*age/1000+g*age*age/2000000<=floor_y {
        let lo=0;let hi=age;
        while lo<hi {
            let m=(lo+hi)/2;
            if oy+vy*m/1000+g*m*m/2000000<=floor_y {hi=m;}else {lo=m+1;}
        }
        age=lo;hit=1;
    }
    let travel=age*1000000/(1000000+load64(p+152)*age);
    let phase=h%400;
    let wave=fx_curve(-1000,1000,-1000,((age+phase)%400)*5/2);
    let wobble=load64(p+160)*(wave-fx_curve(-1000,1000,-1000,phase*5/2))/2000;
    x=ox+vx*travel/1000+wobble;
    y=oy+vy*age/1000+g*age*age/2000000;
    z=oz+vz*travel/1000;
    let out=s+24+load64(s+8)*112;
    store64(out,x);store64(out+8,y);store64(out+16,z);
    store64(out+24,load64(p+32)*fx_curve(1000,load64(p+96),load64(p+104),t)/1000);
    store64(out+32,fx_gradient(load64(p+40),load64(p+128),load64(p+136),t));
    store64(out+40,fx_curve(load64(p+112),load64(p+120),load64(p+144),t));
    store64(out+48,load64(p+168)+load64(p+176)*age/1000);
    store64(out+56,age*load64(p+224)/life);store64(out+64,i);
    store64(out+72,vx);store64(out+80,vy+g*age/1000);store64(out+88,vz);
    store64(out+96,load64(p+232));store64(out+104,load64(p+240));
    if hit || age>=life {return age;}
    store64(s+8,load64(s+8)+1);return -1;
}

// Integrate a linear rate multiplier across the finite emission interval.
// Divide before multiplying by rate to keep 24-hour timelines in range.
fn fxpa_births(p,ms) {
    let duration=load64(p+56);let rate=load64(p);
    if duration==0 {return ms*rate/1000;}
    if ms>duration {ms=duration;}
    let start=load64(p+320);let delta=load64(p+328)-start;
    let area=2*start*ms+delta*ms*ms/duration;
    return area*rate/2000000;
}
fn fxpa_birth_time(p,n,stop) {
    let duration=load64(p+56);
    if duration==0 || (load64(p+320)==1000 && load64(p+328)==1000) {
        return (n*1000+load64(p)-1)/load64(p);
    }
    let lo=0;let hi=stop;
    while lo<hi {
        let m=(lo+hi)/2;
        if fxpa_births(p,m)<n {lo=m+1;}else {hi=m;}
    }
    return lo;
}

// Enumerate births in the visible time window. The slot for a dead parent
// holds its impact position until the first child overwrites it.
fn fx_sim_seek(s,a,ms) {
    if !s || !a || ms<0 || ms>2147483647 {return 0;}
    store64(s+8,0);store64(s+16,ms);
    let budget=load64(s)*8+4096;
    let i=0;
    while i<fx_asset_count(a) && load64(s+8)<load64(s) {
        let p=fxpa_record(a,i);
        let now=ms-load64(p+48);let duration=load64(p+56);
        let burst=load64(p+64);
        let sub=load64(p+216)-1;
        let window=load64(p+8)+fx_asset_get(a,sub,1);
        if now>=0 && !load64(p+336) {
            let stop=now;
            if duration>0 && stop>duration {stop=duration;}
            let last=fxpa_births(p,stop);
            let first=1;
            if now>=window {first=fxpa_births(p,now-window)+1;}
            let n=first;
            if now<window {n=1-burst;}
            while n<=last && budget>0 && load64(s+8)<load64(s) {
                budget=budget-1;
                let age=now;
                if n>0 {age=now-fxpa_birth_time(p,n,stop);}
                let seed=(i+1)*10000000000+burst+n;
                let event=fxpa_particle(s,a,i,seed,age,0,0,0);
                if event>=0 && age-event<fx_asset_get(a,sub,1) {
                    let pos=s+24+load64(s+8)*112;
                    let x=load64(pos);let y=load64(pos+8);let z=load64(pos+16);
                    let j=0;let count=fx_asset_get(a,sub,8);
                    while j<count && budget>0 && load64(s+8)<load64(s) {
                        budget=budget-1;
                        fxpa_particle(s,a,sub,fxpa_hash(seed)+j,age-event,x,y,z);
                        j=j+1;
                    }
                }
                n=n+1;
            }
        }
        i=i+1;
    }
    return load64(s+8);
}
fn fx_sim_step(s,a,dt_ms) {
    if !s || dt_ms<0 || dt_ms>2147483647 {return 0;}
    return fx_sim_seek(s,a,load64(s+16)+dt_ms);
}

fn fx_preset_fire() {
    let a=fx_asset_new();
    fx_asset_set(a,0,3,300);fx_asset_set(a,0,1,850);
    fx_asset_set(a,0,4,210);fx_asset_set(a,0,13,0);
    fx_asset_set(a,0,5,0xffef91);fx_asset_set(a,0,16,0xff7010);fx_asset_set(a,0,17,0xab1810);
    fx_asset_set(a,0,18,0);fx_asset_set(a,0,30,1);
    let smoke=fx_asset_add(a);
    fx_asset_set(a,smoke,0,22);fx_asset_set(a,smoke,1,2500);
    fx_asset_set(a,smoke,2,1400);fx_asset_set(a,smoke,3,100);
    fx_asset_set(a,smoke,4,360);fx_asset_set(a,smoke,5,0x625e61);
    fx_asset_set(a,smoke,6,350);fx_asset_set(a,smoke,24,1300);
    fx_asset_set(a,smoke,12,2000);fx_asset_set(a,smoke,13,3100);
    fx_asset_set(a,smoke,14,0);fx_asset_set(a,smoke,15,350);fx_asset_set(a,smoke,18,0);
    return a;
}
fn fx_preset_explosion() {
    let a=fx_preset_fire();
    fx_asset_set(a,0,0,0);fx_asset_set(a,0,8,180);fx_asset_set(a,0,9,0);
    fx_asset_set(a,0,2,8000);fx_asset_set(a,0,3,-9800);fx_asset_set(a,0,19,600);
    fx_asset_set(a,0,29,1);fx_asset_set(a,1,6,80);fx_asset_set(a,1,7,500);
    fx_asset_set(a,1,9,1);fx_asset_set(a,1,10,500);
    return a;
}

// Release only handles returned by this module. The pointer is invalid afterwards.
fn fx_asset_free(a) {if a {syscall(11,a,16+FXPA_LIMIT*FXPA_STRIDE,0,0,0,0);}return 0;}
fn fx_sim_free(s) {if s {syscall(11,s,24+load64(s)*112,0,0,0,0);}return 0;}
