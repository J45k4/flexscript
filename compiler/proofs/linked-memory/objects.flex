// One live object is exposed to the compiled leaf. The eight-byte window
// at 20481 represents its starting offset, with one sentinel on either side.
// The source executes against its own copy at 24577. For a byte access the
// other seven bytes are arbitrary and must survive the operation unchanged.
global lm_value=0;
global lm_count=0;
global lm_expected=0;

fn lm_seed(initial,left,right) {
    store8(20480,left);store64(20481,initial);store8(20489,right);
    store8(24576,left);store64(24577,initial);store8(24585,right);
    lm_count=0;
    return 0;
}

// Model both unsigned branches of the decoded helper. The first rejects an
// unissued ID before consulting a directory entry. A zero base is retired.
fn lm_allowed(pointer,width,next,base,tag) {
    let index=(pointer>>40)&0xffffff;
    if index>=next || !base {return 0;}
    let length=tag&0xffffffff;
    let delta=pointer&0xffffffffff;
    if delta>length || width>length-delta {return 0;}
    return 1;
}

// For the success theorem the entry is live. A different ID or displacement
// would access a different window and fails the correspondence check.
fn lm_translate(pointer,width,id,next,offset,length) {
    if !lm_allowed(pointer,width,next,1,length) {return 0;}
    if ((pointer>>40)&0xffffff)!=id || (pointer&0xffffffffff)!=offset {return 0;}
    return 20481;
}

// Interpret the operation in the local window. The caller must separately
// establish that the address resolves to this window before accepting the step.
fn lm_access(op,width,value) {
    let addr=20481;
    if lm_count {return 0;}
    if op==1 && width==1 {lm_value=load8(addr);}
    else if op==2 && width==8 {lm_value=load64(addr);}
    else if op==3 && width==1 {store8(addr,value);lm_value=value;}
    else if op==4 && width==8 {store64(addr,value);lm_value=value;}
    else {return 0;}
    lm_count=1;
    return 1;
}
