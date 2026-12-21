import "curves.flex";

// One allocation owns all cuts and key channels. Records contain no host
// pointers, so runtime handles remain local even after file round trips.
// Header: FCINE001, channel count, keys/channel, cut capacity, cut count.
global CINE_MAGIC = 0x313030454e494346;
global CINE_HEADER_BYTES = 40;
global CINE_CUT_BYTES = 48;

fn cine__sequence_bytes(channels,keys,cuts) {
    if channels<1 || channels>16384 || keys<1 || keys>CINE_MAX_KEYS ||
       channels*keys>CINE_MAX_KEYS || cuts<0 || cuts>65536 {return 0;}
    return CINE_HEADER_BYTES+cuts*CINE_CUT_BYTES+channels*cine__track_bytes(keys);
}

fn cine_sequence(channels,key_capacity,cut_capacity) {
    let bytes=cine__sequence_bytes(channels,key_capacity,cut_capacity);
    if !bytes {return 0;}
    let seq=alloc(bytes);
    if seq<=0 {return 0;}
    store64(seq,CINE_MAGIC);
    store64(seq+8,channels);
    store64(seq+16,key_capacity);
    store64(seq+24,cut_capacity);
    let p=seq+CINE_HEADER_BYTES+cut_capacity*CINE_CUT_BYTES;
    let i=0;
    while i<channels {
        store64(p+8,-key_capacity);
        p=p+cine__track_bytes(key_capacity);
        i=i+1;
    }
    return seq;
}

fn cine__edit(seq) {return seq && load64(seq)==CINE_MAGIC;}

fn cine_sequence_free(seq) {
    if !cine__edit(seq) {return 0;}
    let bytes=cine__sequence_bytes(load64(seq+8),load64(seq+16),load64(seq+24));
    return syscall(11,seq,bytes,0,0,0,0)==0;
}

fn cine_channel(seq,index) {
    if !cine__edit(seq) || index<0 || index>=load64(seq+8) {return 0;}
    return seq+CINE_HEADER_BYTES+load64(seq+24)*CINE_CUT_BYTES+index*cine__track_bytes(load64(seq+16));
}

fn cine__channels(seq,base,count) {
    return cine__edit(seq) && base>=0 && base<=load64(seq+8)-count;
}

fn cine__can_key_range(seq,base,count,time_ms) {
    if !cine__channels(seq,base,count) {return 0;}
    let i=0;
    while i<count {
        if !cine__can_key(cine_channel(seq,base+i),time_ms) {return 0;}
        i=i+1;
    }
    return 1;
}

// Vector keying is all-or-nothing even if one of the channels is full.
fn cine_key_xyz(seq,base,time_ms,x,y,z) {
    if !cine__can_key_range(seq,base,3,time_ms) {return 0;}
    cine_key(cine_channel(seq,base),time_ms,x);
    cine_key(cine_channel(seq,base+1),time_ms,y);
    cine_key(cine_channel(seq,base+2),time_ms,z);
    return 1;
}

// 48 bytes: position XYZ followed by the analytic velocity in units/s.
fn cine_motion_us(out,seq,base,time_us) {
    return cine__motion(out,seq,base,time_us,CINE_Q);
}

fn cine__motion(out,seq,base,time_us,speed) {
    if !out || !cine__channels(seq,base,3) {return 0;}
    let i=0;
    while i<3 {
        let t=cine_channel(seq,base+i);
        store64(out+i*8,cine_value_us(t,time_us));
        let v=0;
        if speed {
            v=cine__evaluate(t,time_us,speed);
            if speed!=CINE_Q {v=cine__scale(v,speed,CINE_Q);}
        }
        store64(out+24+i*8,v);
        i=i+1;
    }
    return out;
}

fn cine_cut_count(seq) {if !cine__edit(seq) {return 0;}return load64(seq+32);}

fn cine_cut_at(seq,index) {
    if index<0 || index>=cine_cut_count(seq) {return 0;}
    return seq+CINE_HEADER_BYTES+index*CINE_CUT_BYTES;
}

// First cut whose start is >= time_us.
fn cine__cut_lower(seq,time_us) {
    let lo=0;
    let hi=cine_cut_count(seq);
    while lo<hi {
        let mid=(lo+hi)/2;
        if load64(cine_cut_at(seq,mid))*1000<time_us {lo=mid+1;}
        else {hi=mid;}
    }
    return lo;
}

fn cine__cut_ok(seq,start_ms,end_ms,shot,source_in,source_out,warp) {
    return cine__edit(seq) && cine__time_ok(start_ms) && cine__time_ok(end_ms) && start_ms<end_ms &&
        shot>=0 && cine__time_ok(source_in) && cine__time_ok(source_out) &&
        warp>= -1 && warp<load64(seq+8);
}

// [start,end), shot ID, source endpoints in ms, optional warp channel.
// Source endpoints may descend or coincide. Adjacent cuts and gaps are
// legal. Inserting at an existing start replaces that edit in place.
fn cine_cut(seq,start_ms,end_ms,shot,source_in,source_out,warp) {
    if !cine__cut_ok(seq,start_ms,end_ms,shot,source_in,source_out,warp) {return 0;}
    let index=cine__cut_lower(seq,start_ms*1000);
    let prev=cine_cut_at(seq,index-1);
    if prev && load64(prev+8)>start_ms {return 0;}
    let next=cine_cut_at(seq,index);
    let replace=next && load64(next)==start_ms;
    if replace {next=cine_cut_at(seq,index+1);}
    if next && end_ms>load64(next) {return 0;}
    let p=seq+CINE_HEADER_BYTES+index*CINE_CUT_BYTES;
    if !replace {
        let n=cine_cut_count(seq);
        if n>=load64(seq+24) {return 0;}
        cine__insert(p,seq+CINE_HEADER_BYTES+n*CINE_CUT_BYTES,CINE_CUT_BYTES);
        store64(seq+32,n+1);
    }
    store64(p,start_ms);
    store64(p+8,end_ms);
    store64(p+16,shot);
    store64(p+24,source_in);
    store64(p+32,source_out);
    store64(p+40,warp);
    return 1;
}

fn cine_remove_cut(seq,start_ms) {
    if !cine__time_ok(start_ms) {return 0;}
    let p=cine_cut_at(seq,cine__cut_lower(seq,start_ms*1000));
    if !p || load64(p)!=start_ms {return 0;}
    let n=cine_cut_count(seq);
    cine__remove(p,seq+CINE_HEADER_BYTES+n*CINE_CUT_BYTES,CINE_CUT_BYTES);
    store64(seq+32,n-1);
    return 1;
}

fn cine_find_cut_us(seq,output_us) {
    if !cine__edit(seq) || output_us< -CINE_MAX_MS*1000 || output_us>=CINE_MAX_MS*1000 {return 0;}
    let p=cine_cut_at(seq,cine__cut_lower(seq,output_us+1)-1);
    if !p || output_us>=load64(p+8)*1000 {return 0;}
    return p;
}

fn cine_shot(cut) {if !cut {return -1;}return load64(cut+16);}

// Select the cut once at the frame centre. Clamp all shutter samples to
// this edit before retiming them, so adjacent shots never blur together.
fn cine_source_us(seq,cut,output_us) {
    if !cine__edit(seq) || !cut {return 0;}
    let start=load64(cut)*1000;
    let end=load64(cut+8)*1000;
    if output_us<start {output_us=start;}
    if output_us>=end {output_us=end-1;}
    let a=load64(cut+24)*1000;
    let b=load64(cut+32)*1000;
    let t=cine_channel(seq,load64(cut+40));
    let u=output_us-start;
    let duration=end-start;
    if cine_count(t) {
        u=cine_value_us(t,u);
        if u<0 {u=0;}
        if u>CINE_Q {u=CINE_Q;}
        duration=CINE_Q;
    }
    return a+cine__scale(b-a,u,duration);
}

// Signed Q16 source seconds per output second. A clipped shutter sample
// has no motion outside the edit, and a frozen source has zero speed.
fn cine_source_rate(seq,cut,output_us) {
    if !cine__edit(seq) || !cut {return 0;}
    let start=load64(cut);
    let end=load64(cut+8);
    if output_us<start*1000 || output_us>=end*1000 {return 0;}
    let delta=load64(cut+32)-load64(cut+24);
    let t=cine_channel(seq,load64(cut+40));
    if !cine_count(t) {return cine__scale(delta,CINE_Q,end-start);}
    let local=output_us-start*1000;
    let u=cine_value_us(t,local);
    let rate=cine_velocity_us(t,local);
    if u<0 || u>CINE_Q || (u==0 && rate<0) || (u==CINE_Q && rate>0) {return 0;}
    return cine__scale(rate,delta,1000);
}

// Apply the chain rule to a vector track and its cut-local time map.
fn cine_cut_motion_us(out,seq,base,cut,output_us) {
    if !cut {return 0;}
    return cine__motion(out,seq,base,cine_source_us(seq,cut,output_us),cine_source_rate(seq,cut,output_us));
}
