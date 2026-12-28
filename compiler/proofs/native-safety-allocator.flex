import "native-safety-writer.flex";

// The stores at offsets 0 and 8 precede advancing the monotone cursor.
// An exhausted directory cannot publish another ID.
requires data>=12288 && data<=268435456-32;
requires next>=1 && next<=4194304;
requires writable_bytes(8192,52);
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,52);
ensures output_size==8192+52;
ensures (result==0)==(next==4194304);
ensures !result || result==next<<40;
fn sf_publish(data,next) {
    let p=8192;sf_begin(data);nm_publish_code();
    let field=sf_3(p)==0x058b48 && sf_target(p+3)==data+16;assert field;
    field=load8(p+7)==72 && load8(p+8)==61 && sf_4(p+9)==4194304 && sf_failure(p+13,131);assert field;
    field=sf_3(p+19)==0xc18948 && sf_4(p+22)==0x04e1c148;assert field;
    field=sf_3(p+26)==0x0d0348 && sf_target(p+29)==data+8;assert field;
    field=sf_3(p+33)==0x398948 && sf_4(p+36)==0x08718948;assert field;
    field=sf_3(p+40)==0x05ff48 && sf_target(p+43)==data+16;assert field;
    field=sf_4(p+47)==0x28e0c148 && load8(p+51)==195;assert field;
    if next>=sf_4(p+9) {return 0;}
    let limit=nm_limit();
    assert next*16+16<=limit*16 && next+1<=limit;
    return next<<load8(p+50);
}

// Successful allocation tail-calls the publisher with the tagged length.
// The zero result here represents the failure exit for a null mapping.
// A negative result represents an errno returned without changing a slot.
requires data>=12288 && data<=268435456-32;
requires next>=1 && next<=4194304;
requires writable_bytes(8192,112);
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,112);
ensures output_size==8192+112;
ensures (n>=1 && n<=0xffffffff) || result== -22;
ensures n<1 || n>0xffffffff || next<4194304 || result== -12;
ensures n<1 || n>0xffffffff || next==4194304 || mapped>0 || result==mapped;
ensures (result>0)==(n>=1 && n<=0xffffffff && next<4194304 && mapped>0);
ensures result<=0 || ((result&0xffffffff)==n && result>>32==1);
fn sf_allocate(data,n,next,mapped) {
    let p=8192;sf_begin(data);
    let entry=nm_alloc_code(5120);
    assert entry==p+16;
    assert load64(p)==0xc3ffffffeac0c748 && load64(p+8)==0xc3fffffff4c0c748;
    let field=sf_4(p+16)==0xc085f089;assert field;
    field=load8(p+20)==15 && load8(p+21)==132 && sf_target(p+22)==p;assert field;
    field=sf_3(p+26)==0xf03948 && load8(p+29)==15 && load8(p+30)==133 && sf_target(p+31)==p;assert field;
    field=sf_3(p+35)==0x058b48 && sf_target(p+38)==data+16;assert field;
    field=load8(p+42)==72 && load8(p+43)==61 && sf_4(p+44)==4194304;assert field;
    field=load8(p+48)==15 && load8(p+49)==131 && sf_target(p+50)==p+8;assert field;
    // mmap(0, n, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0)
    field=sf_3(p+54)==0xbaff31 && sf_4(p+57)==3;assert field;
    field=load8(p+61)==65 && load8(p+62)==186 && sf_4(p+63)==34;assert field;
    field=sf_3(p+67)==0xc0c749 && sf_4(p+70)==0xffffffff;assert field;
    field=sf_4(p+74)==0xb8c93145 && sf_4(p+78)==9;assert field;
    field=load8(p+82)==15 && load8(p+83)==5 && sf_3(p+84)==0xc08548;assert field;
    field=load8(p+87)==15 && load8(p+88)==136 && sf_target(p+89)==p+15;assert field;
    field=sf_failure(p+93,132) && sf_3(p+99)==0xc78948;assert field;
    field=sf_4(p+102)==0xeeba0f48 && load8(p+106)==32;assert field;
    field=load8(p+107)==233 && sf_target(p+108)==5120;assert field;
    let low=n&0xffffffff;
    if !low || low!=n {return (sf_4(p+3)<<32)>>32;}
    if next>=sf_4(p+44) {return (sf_4(p+11)<<32)>>32;}
    if mapped<=0 {return mapped;}
    return n|(1<<load8(p+106));
}

// RSI, RCX and RDX are the successful outputs of the range check. The
// original heap bit is outside the 32-bit length. No static object passes.
requires writable_bytes(8192,56);
requires n>=1 && n<=0xffffffff && width>=0 && width<=n;
requires base>0 && off>=0 && off<=n-width && base<=0x7fffffffffffffff-n;
requires heap==0 || heap==1;
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,56);
ensures output_size==8192+56;
ensures (result==0)==(off==0 && width==n && heap==1 && status==0);
ensures result==0 || result==base;
fn sf_retire(base,off,n,width,heap,status) {
    let p=8192;sf_begin(16384);nm_retire_code();
    let field=sf_3(p)==0x313b48 && sf_failure(p+3,133);assert field;
    field=sf_3(p+9)==0x08513b && sf_failure(p+12,133);assert field;
    field=sf_4(p+18)==0x010c7983 && sf_failure(p+22,133);assert field;
    field=sf_3(p+28)==0xf78948 && sf_3(p+31)==0xd68948;assert field;
    field=load8(p+34)==81 && load8(p+35)==184 && sf_4(p+36)==11;assert field;
    field=sf_3(p+40)==0x59050f && sf_3(p+43)==0xc08548 && sf_failure(p+46,133);assert field;
    field=sf_4(p+52)==0xc3018948;assert field;
    if base+off!=base || (width&0xffffffff)!=n || heap!=load8(p+21) {return base;}
    if status!=0 {return base;}
    // At RET the stored base is RAX, the successful munmap result.
    return status;
}
