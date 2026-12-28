import "native-safety-writer.flex";

// Decode all four callers of the range check. The stack address must go
// to RSI, never to the addressing mode of an unchecked memory operation.
fn sf_access(kind,span) {
    let p=8192;output_size=p;
    nm_access_code(kind,span);
    if kind==3 || kind==4 {
        if load8(p)!=88 {return 0;}
        p=p+1;
    }
    if load8(p)!=94 || load8(p+1)!=186 {return 0;}
    let n=sf_4(p+2);
    if load8(p+6)!=232 || sf_target(p+7)!=span {return 0;}
    if kind==1 {return n==1 && sf_3(p+11)==0x06b60f;}
    if kind==2 {return n==8 && sf_3(p+11)==0x068b48;}
    if kind==3 {return n==1 && load8(p+11)==136 && load8(p+12)==6;}
    return n==8 && sf_3(p+11)==0x068948;
}
requires writable_bytes(8192,14);
requires span>=4096 && span<8192;
modifies output_size,bytes(8192,14);
ensures result && output_size==8206;
fn sf_load8(span) {return sf_access(1,span);}
requires writable_bytes(8192,14);
requires span>=4096 && span<8192;
modifies output_size,bytes(8192,14);
ensures result && output_size==8206;
fn sf_load64(span) {return sf_access(2,span);}
requires writable_bytes(8192,14);
requires span>=4096 && span<8192;
modifies output_size,bytes(8192,14);
ensures result && output_size==8206;
fn sf_store8(span) {return sf_access(3,span);}
requires writable_bytes(8192,15);
requires span>=4096 && span<8192;
modifies output_size,bytes(8192,15);
ensures result && output_size==8207;
fn sf_store64(span) {return sf_access(4,span);}

// Directory construction. The final ID and a full byte offset still
// precede the shadow area in their respective address spaces.
requires id>0 && id<4194304;
requires n>=1 && n<=0xffffffff;
ensures result>0 && result+0xffffffff>result && result+0xffffffff<0x4000000000000000;
ensures (result>>40)==id && !(result&0xffffffffff);
ensures ((result+n)>>40)==id && ((result+n)&0xffffffffff)==n;
fn sf_handle(id,n) {
    let limit=nm_limit();let frames=nm_frames();let bytes=nm_metadata_size();
    assert limit==4194304 && frames==65536;
    assert 16*id>=16 && 16*id+16<=limit*16;
    assert bytes==69206016;
    return nm_handle(id);
}

// Even if Linux returns the same machine address, a later object has a
// different directory slot. This includes all possible interior pointers.
requires retired>0 && retired<fresh && fresh<4194304;
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
ensures result!=(fresh<<40)+y;
fn sf_nonreuse(retired,fresh,x,y) {
    let a=nm_handle(retired)+x;let b=nm_handle(fresh)+y;
    assert (a>>40)==retired && (b>>40)==fresh;
    assert (a>>40)!=(b>>40);
    return a;
}

// Width and address are arbitrary 64-bit words. The machine uses unsigned
// JAE/JB. In the last comparison R11 holds a nonnegative 32-bit remainder,
// so the unsigned test rejects every width with its sign bit set.
requires data>=12288 && data<=268435456-32;
requires next>=1 && next<=4194304;
requires ((pointer>>40)&0xffffff)!=0 || base==0;
requires writable_bytes(8192,75);
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,75);
ensures output_size==8192+75;
ensures result==(((pointer>>40)&0xffffff)<next && base!=0 && width>=0
    && width<=(meta&0xffffffff)-(pointer&0xffffffffff));
fn sf_span(data,pointer,width,next,base,meta) {
    let p=8192;sf_begin(data);nm_span_code();
    let field=sf_3(p)==0xf18948 && sf_4(p+3)==0x28e9c148;assert field;
    field=sf_3(p+7)==0x0d3b48 && sf_target(p+10)==data+16 && sf_failure(p+14,131);assert field;
    field=sf_4(p+20)==0x04e1c148 && sf_3(p+24)==0x0d0348 && sf_target(p+27)==data+8;assert field;
    field=sf_4(p+31)==0x00398348 && sf_failure(p+35,132);assert field;
    field=sf_4(p+41)==0x08598b44;assert field;
    field=sf_4(p+45)==0x18e6c148 && sf_4(p+49)==0x18eec148;assert field;
    field=sf_3(p+53)==0xf32949 && sf_failure(p+56,130);assert field;
    field=sf_3(p+62)==0xd33949 && sf_failure(p+65,130);assert field;
    field=sf_4(p+71)==0xc3310348;assert field;
    let index=(pointer>>40)&0xffffff;
    if index>=next {return 0;}
    let limit=nm_limit();
    assert index*16>=0 && index*16+16<=limit*16;
    if !base {return 0;}
    assert index>0;
    let left=meta&0xffffffff;
    let off=pointer&0xffffffffff;
    if left<off {return 0;}
    left=left-off;
    if width<0 || left<width {return 0;}
    return 1;
}

// Isolate the signed no-wrap argument from register decoding.
requires 0<=p && p<=e;
requires 0<=n && n<=e-p;
ensures p<=p+n && p+n<=e;
lemma fn sf_end_bound(p,e,n) {
    assert n<=0x7fffffffffffffff-p;
    assert p+n>=p;
    assert p+n-p==n;
    assert e-p>=p+n-p;
}
// The caller supplies an actual mapping of exactly n usable bytes. The
// decoded ADD rsi,[rcx] cannot wrap the translated address or its end.
requires base>0 && n>0 && n<=0xffffffff && base<=0x7fffffffffffffff-n;
requires width>=0 && width<=n-(pointer&0xffffffffff);
ensures result>=base && result<=base+n;
ensures result+width>=result && result+width<=base+n;
fn sf_translation(base,n,pointer,width) {
    let off=pointer&0xffffffffff;
    let end=base+n;
    let addr=base+off;
    assert off<=n;
    assert end>=base && addr>=base;
    assert end-addr==n-off;
    assert end>=addr && width<=end-addr;
    proof {sf_end_bound(addr,end,width);}
    return addr;
}
