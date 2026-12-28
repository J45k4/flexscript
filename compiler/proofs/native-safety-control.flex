import "native-safety-writer.flex";

// Check the common prefix of both shadow operations down to each ModRM
// field. The callers separately check both resolved RIP-relative slots.
fn sf_frame_prefix(p,leaving) {
    let c=p+7;
    if leaving {
        if sf_4(c)!=0x01e98348 {return 0;}
        c=c+4;
    }
    return sf_3(p)==0x0d8b48 && sf_3(c)==0xf98148 && sf_4(c+3)==65536 && sf_failure(c+7,131)
        && sf_4(c+13)==0x05e1c148 && sf_3(c+17)==0x0d0348
        && sf_3(c+24)==0xc18148 && sf_4(c+27)==67108864;
}

// Only a valid frame index can select a record. Underflow from zero on
// return wraps to UINT64_MAX, rejected by the unsigned comparison.
ensures (result!=0)==(depth>=0 && depth<65536);
ensures !result || result==67108864+(depth<<5);
ensures !result || (result>=67108864 && result+32<=69206016 && !(result&31));
fn sf_frame_offset(depth) {
    let n=nm_frames();let base=nm_limit()*16;
    if depth<0 || depth>=n {return 0;}
    return base+(depth<<5);
}
requires writable_bytes(8192,65);
requires data>=12288 && data<=268435456-32;
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,65);
ensures output_size==8192+65;
ensures (result==0)==(depth<0 || depth>=65536);
ensures !result || (result==depth+1 && result>=1 && result<=65536);
fn sf_enter(data,depth) {
    let p=8192;sf_begin(data);nm_shadow_code(0);
    let header=sf_frame_prefix(p,0);assert header;
    let depth_slot=sf_target(p+3);assert depth_slot==data+24;
    let directory=sf_target(p+27);assert directory==data+8;
    let s=p+38;
    let field=sf_3(s)==0x298948;assert field;
    field=sf_4(s+3)==0x00558b48 && sf_4(s+7)==0x08518948;assert field;
    field=sf_4(s+11)==0x08558b48 && sf_4(s+15)==0x10518948;assert field;
    field=sf_3(s+19)==0x05ff48 && sf_target(s+22)==data+24 && load8(s+26)==195;assert field;
    if !sf_frame_offset(depth) {return 0;}
    return depth+1;
}

requires writable_bytes(8192,87);
requires data>=12288 && data<=268435456-32;
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,87);
ensures output_size==8192+87;
ensures (result!=0)==(depth>=1 && depth<=65536 && frame==f && parent==b && pc==r);
ensures !result || result==67108864+((depth-1)<<5);
fn sf_leave(data,depth,frame,parent,pc,f,b,r) {
    let p=8192;sf_begin(data);nm_shadow_code(1);
    let header=sf_frame_prefix(p,1);assert header;
    let depth_slot=sf_target(p+3);assert depth_slot==data+24;
    let directory=sf_target(p+31);assert directory==data+8;
    let s=p+42;
    let field=sf_3(s)==0x293b48 && sf_failure(s+3,133);assert field;
    field=sf_4(s+9)==0x00558b48 && sf_4(s+13)==0x08513b48 && sf_failure(s+17,133);assert field;
    field=sf_4(s+23)==0x08558b48 && sf_4(s+27)==0x10513b48 && sf_failure(s+31,133);assert field;
    field=sf_3(s+37)==0x0dff48 && sf_target(s+40)==data+24 && load8(s+44)==195;assert field;
    let at=sf_frame_offset(depth-1);
    if !at || frame!=f || parent!=b || pc!=r {return 0;}
    return at;
}

// Dispatch compares all 64 bits. CMP rax,imm32 sign-extends the immediate,
// which must be positive. The only other successor is the next comparison.
requires i>=0 && i<131072;
requires target>=4096 && target<=67108864;
requires writable_bytes(8192,12);
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,12);
ensures output_size==8204;
ensures result==8204 || result==target;
ensures token!=0x40000000+i || result==target;
ensures token==0x40000000+i || result==8204;
fn sf_dispatch(i,target,token) {
    let p=8192;sf_begin(16384);nm_callback_case(i,target);
    assert load8(p)==72 && load8(p+1)==61;
    let field=load8(p+6)==15 && load8(p+7)==132 && sf_target(p+8)==target;assert field;
    let compare=(sf_4(p+2)<<32)>>32;
    assert compare==0x40000000+i && compare>=0 && compare<0x80000000;
    if token==compare {return sf_target(p+8);}
    return p+12;
}
