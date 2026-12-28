import "arm64-checked-words.flex";

requires h>=0 && h<=2 && w>=0 && w<=6 && h!=w;
requires next>=1 && next<=4194304 && (((ptr>>40)&0xffffff)!=0 || !base);
requires writable_bytes(69632,60);
modifies output_size,am_failure,bytes(69632,60);
ensures output_size==69692;
ensures result==(((ptr>>40)&0xffffff)<next && base!=0 && width>=0
    && width<=(meta&0xffffffff)-(ptr&0xffffffffff));
fn ac_span(h,w,ptr,width,next,base,meta) {
    let p=ac_begin();am_span(h,w);
    let valid=ac_range(p,h,w);assert valid;
    let id=(ptr>>40)&0xffffff;
    if id>=next {return 0;}
    assert id*16>=0 && id*16+16<=67108864;
    if !base {return 0;}
    assert id>0;
    let off=ptr&0xffffffffff;
    let len=meta&0xffffffff;
    if off>len {return 0;}
    return width>=0 && width<=len-off;
}

fn ac_access(kind) {
    let p=ac_begin();am_access(kind);
    if !ac_range(p+4,0,2) {return 0;}
    let mov=ac_u32(p);
    if kind==1 || kind==3 {
        if mov!=0xd2800022 {return 0;}
    }else if mov!=0xd2800102 {return 0;}
    if kind==1 {return load64(p+64)==0xd65f03c039400000;}
    if kind==2 {return load64(p+64)==0xd65f03c0f9400000;}
    if load64(p+68)!=0xd65f03c0aa0103e0 {return 0;}
    let store=ac_u32(p+64);
    if kind==3 {return store==0x39000001;}
    return store==0xf9000001;
}
requires writable_bytes(69632,72);
modifies output_size,am_failure,bytes(69632,72);
ensures result && output_size==69704;
fn ac_load8() {return ac_access(1);}
requires writable_bytes(69632,72);
modifies output_size,am_failure,bytes(69632,72);
ensures result && output_size==69704;
fn ac_load64() {return ac_access(2);}
requires writable_bytes(69632,76);
modifies output_size,am_failure,bytes(69632,76);
ensures result && output_size==69708;
fn ac_store8() {return ac_access(3);}
requires writable_bytes(69632,76);
modifies output_size,am_failure,bytes(69632,76);
ensures result && output_size==69708;
fn ac_store64() {return ac_access(4);}

requires writable_bytes(69632,48);
requires next>=1 && next<=4194304;
modifies output_size,am_failure,bytes(69632,48);
ensures output_size==69680;
ensures (!result)==(next==4194304);
ensures !result || result==next<<40;
fn ac_publish(next) {
    let p=ac_begin();am_publish();
    let field=ac_u32(p)==0xb9400a69 && ac_wide(p+4,10)==4194304;assert field;
    field=ac_u32(p+12)==0xeb0a013f && ac_cond(p+16,2,65536);assert field;
    field=load64(p+20)==0xf90001808b09126c && load64(p+28)==0xd3585d20f9000581;assert field;
    field=load64(p+36)==0xb9000a6991000529 && ac_u32(p+44)==0xd65f03c0;assert field;
    if next>=ac_wide(p+4,10) {return 0;}
    assert next*16>=16 && next*16+16<=67108864 && next+1<=4194304;
    return next<<40;
}

// For arbitrary request words, the only path to publication is a valid
// u32 length, a free directory slot and a positive mmap result.
requires writable_bytes(69632,108);
requires next>=1 && next<=4194304;
requires publish>=65536 && publish<69632 && !(publish&3);
modifies output_size,am_failure,bytes(69632,108);
ensures output_size==69740;
ensures (n>0 && n<=0xffffffff) || result== -22;
ensures n<1 || n>0xffffffff || next<4194304 || result== -12;
ensures n<1 || n>0xffffffff || next==4194304 || mapped>0 || result==mapped;
ensures (result>0)==(n>=1 && n<=0xffffffff && next<4194304 && mapped>0);
ensures result<=0 || (result>>32==1 && (result&0xffffffff)==n);
fn ac_alloc(n,next,mapped,publish) {
    let p=ac_begin();let entry=am_alloc(publish);assert entry==p+16;
    assert load64(p)==0xd65f03c0928002a0 && load64(p+8)==0xd65f03c092800160;
    let field=ac_u32(p+16)==0xeb1f001f && ac_cond(p+20,0,p);assert field;
    field=load64(p+24)==0xeb1f013fd360fc09 && ac_cond(p+32,1,p);assert field;
    field=ac_u32(p+36)==0xb9400a69 && ac_wide(p+40,10)==4194304;assert field;
    field=ac_u32(p+48)==0xeb0a013f && ac_cond(p+52,2,p+8);assert field;
    field=ac_u32(p+56)==0xaa0003e1 && ac_mmap(p+60);assert field;
    field=ac_u32(p+88)==0xeb1f001f && ac_cond(p+92,11,p+12) && ac_cond(p+96,0,65536);assert field;
    field=ac_u32(p+100)==0xf2c00021 && ac_b(p+104,0,publish);assert field;
    if !n || n>>32 {return -22;}
    if next>=ac_wide(p+40,10) {return -12;}
    if mapped<=0 {return mapped;}
    return n|(1<<32);
}

// The first 60 bytes establish a valid span. Given that predicate and a
// live mapping, equality of both base and tagged size is necessary.
requires writable_bytes(69632,108);
requires n>=1 && n<=0xffffffff && width>=0 && width<=n;
requires base>0 && off>=0 && off<=n-width && base<=0x7fffffffffffffff-n;
requires heap==0 || heap==1;
modifies output_size,am_failure,bytes(69632,108);
ensures output_size==69740;
ensures (result==0)==(off==0 && width==n && heap==1 && status==0);
ensures result==0 || result==base;
fn ac_retire(base,off,n,width,heap,status) {
    let p=ac_begin();am_retire();
    let field=ac_range(p,0,1);assert field;
    field=ac_u32(p+60)==0xeb0d001f && ac_cond(p+64,1,65536);assert field;
    field=load64(p+68)==0xaa0103e9f940058a && load64(p+76)==0xeb0a013ff2c00029;assert field;
    field=ac_cond(p+84,1,65536) && load64(p+88)==0xeb1f001fd4000001 && ac_cond(p+96,1,65536);assert field;
    field=load64(p+100)==0xd65f03c0f900019f;assert field;
    if base+off!=base || (width|(1<<32))!=(n|(heap<<32)) || status!=0 {return base;}
    return 0;
}
