// Check the production SFTP parsers and transfer bounds. The cursor and
// wire prefix use disjoint model addresses. Wire bytes remain symbolic.
import "../sftp-policy.flex";

requires readable_bytes(p,4);
reads bytes(p,4);
spec fn sf_spec_u32(p) {
    return (load8(p)<<24)|(load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3);
}

ensures result==(n>=5 && n+4>=9 && n+4<=262148);
ensures !result || (n-5>=0 && n-5<=262139);
fn sf_prove_packet(n) {return sf_packet_size(n);}

requires id>=0 && id<=0xffffffff;
ensures result>=1 && result<=0xffffffff && result!=id;
ensures id==0xffffffff || result==id+1;
fn sf_prove_id(id) {return sf_next_id(id);}

// VERSION must carry version 3. Other successful replies and all server
// errors must refer to exactly the outstanding request.
requires writable_bytes(4096,32) && readable_bytes(8192,5);
requires expected==2 || (expected>=101 && expected<=105);
requires expected!=2 || id==3;
reads bytes(4096,32),bytes(8192,5);
modifies bytes(4096,32);
ensures load64(4112)==5;
ensures !result || result==load8(8192);
ensures (result!=0)==(sf_spec_u32(8193)==id &&
    (load8(8192)==expected || (expected!=2 && load8(8192)==101)));
fn sf_prove_reply(expected,id) {
    return sf_reply_header(sw_begin(4096,8192,5),expected,id);
}

// Only the four length bytes are needed to decide whether to expose a
// borrowed view. Partition all remaining byte counts after the length,
// up to a complete 256 KiB frame minus the type, ID and length words.
requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires remaining>=0 && remaining<=256;
requires sf_spec_u32(8192)==remaining;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures result==8196;
ensures load64(4120)==remaining;
ensures load64(4112)==remaining+4;
fn sf_prove_handle(remaining) {
    return sf_handle_data(sw_begin(4096,8192,remaining+4));
}

requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires remaining>=0 && remaining<=262135;
requires remaining>256 || sf_spec_u32(8192)!=remaining;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures !result;
fn sf_prove_bad_handle(remaining) {
    return sf_handle_data(sw_begin(4096,8192,remaining+4));
}

requires writable_bytes(4096,32) && writable_bytes(8192,4);
requires n>=0 && n<=256;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32),bytes(8192,4);
ensures result==8196 && load64(4120)==n && load64(4112)==n+4;
fn sf_prove_exact_handle(n) {
    cr_store32be(8192,n);
    assert sf_spec_u32(8192)==n;
    return sf_prove_handle(n);
}

// A successful DATA response must match its exact packet extent,
// contain at least one byte and stay inside the requested range.
requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires size>=4 && size<=262139;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures !result || result==8196;
ensures !result || load64(4120)==sf_spec_u32(8192);
ensures !result || load64(4112)==size;
ensures !result || sf_spec_u32(8192)+4==size;
ensures !result || load64(4120)>0;
ensures !result || load64(4120)<=want;
ensures !result || want<=32768;
fn sf_prove_data(size,want) {
    return sf_read_data(sw_begin(4096,8192,size),want);
}

// A full-size DATA message is consumed only for a full-size request.
requires writable_bytes(4096,32) && writable_bytes(8192,4);
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32),bytes(8192,4);
ensures (result==8196)==(want==32768);
ensures !result || load64(4112)==32772;
fn sf_prove_max_data(want) {
    cr_store32be(8192,32768);
    return sf_read_data(sw_begin(4096,8192,32772),want);
}

requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires n>=0 && n<4;
reads bytes(4096,32);
modifies bytes(4096,32);
ensures !result && load64(4112)== -1;
fn sf_prove_truncated(n,want) {return sf_read_data(sw_begin(4096,8192,n),want);}

// A 12-byte STATUS body can hold only an error code and two empty
// strings. Verify a canonical reply for every possible status value.
requires writable_bytes(4096,32) && writable_bytes(8192,12);
reads bytes(4096,32),bytes(8192,12);
modifies bytes(4096,32),bytes(8196,8);
ensures result==sf_spec_u32(8192) && load64(4112)==12;
fn sf_prove_status() {
    store64(8196,0);
    return sf_status_code(sw_begin(4096,8192,12));
}

requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires n>=0 && n<12;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures result== -1;
fn sf_prove_short_status(n) {return sf_status_code(sw_begin(4096,8192,n));}

ensures result==(flags&1)*8+(flags&2)*4+(flags&4)+(flags&8);
ensures result>=0 && result<=28 && (result&3)==0;
fn sf_prove_fixed_size(flags) {return sf_fixed_size(flags);}

// For *every* combination of optional fields, the exact prefix reserved
// by sf_attrs is sufficient. There is no permission to read past it.
requires n==(flags&1)*8+(flags&2)*4+(flags&4)+(flags&8);
requires readable_bytes(8192,n) && writable_bytes(12288,56);
reads bytes(8192,n),bytes(12288,56);
modifies bytes(12288,56);
ensures result && load64(12288)==flags;
fn sf_prove_attr_masks(flags,n) {
    let size=sf_fixed_size(flags);
    assert size==n;
    return sf_unpack_attrs(8192,12288,flags);
}

// All four standard attribute groups, any combination of payload bits,
// including 64-bit sizes whose upper bit is set.
requires readable_bytes(8192,28) && writable_bytes(12288,56);
reads bytes(8192,28),bytes(12288,56);
modifies bytes(12288,56);
ensures result && load64(12288)==15;
ensures load64(12296)==old((sf_spec_u32(8192)<<32)|sf_spec_u32(8196));
ensures forall i in 0..5: load64(12304+i*8)==old(sf_spec_u32(8200+i*4));
fn sf_prove_attrs() {return sf_unpack_attrs(8192,12288,15);}

ensures (result==0)==(at<0 || at>limit);
ensures !result || (result>0 && result<=32768);
ensures !result || at!=limit || result==1;
ensures !result || at==limit || (at+result>at && at+result<=limit);
ensures !result || at==limit || result==32768 || result==limit-at;
fn sf_prove_request(at,limit) {return sf_request_size(at,limit);}

ensures (result>=0)==(at>=0 && n>=1 && n<=32768 && at+n>at && at+n<=limit);
ensures result== -1 || result==at+n;
ensures result>= -1;
fn sf_prove_advance(at,n,limit) {return sf_advance(at,n,limit);}

// A nonempty reply to the EOF probe cannot advance the output, even
// when adding a single byte would overflow a signed 64-bit offset.
requires limit>=0;
ensures result== -1;
fn sf_prove_probe(limit) {
    let want=sf_request_size(limit,limit);
    assert want==1;
    return sf_advance(limit,want,limit);
}

// Native transfers accept exactly Boolean switches and one through
// sixteen requests. Directory depth is independent of this window.
ensures result==(recursive>=0 && recursive<=1 && resume>=0 && resume<=1 && depth>=1 && depth<=16);
ensures !result || (depth*32>=32 && depth*32<=512);
fn sf_prove_options(recursive,resume,depth) {return sf_options(recursive,resume,depth);}

// Admission of an existing prefix is an explicit opt-in, even for an
// empty file. This decision still requires verification of the bytes.
ensures (result>=0)==(size>=0 && (existing== -1 || (resume==1 && existing>=0 && existing<=size)));
ensures result== -1 || (result>=0 && result<=size && (existing== -1 || result==existing));
ensures existing!= -1 || size<0 || result==0;
fn sf_prove_prefix(resume,existing,size) {return sf_prefix(resume,existing,size);}

// Check the comparator used by VERIFY for every bit of a 64-byte
// fragment. The network and local reads themselves are runtime tests.
requires readable_bytes(4096,64) && readable_bytes(8192,64);
reads bytes(4096,64),bytes(8192,64);
modifies nothing;
ensures result==(forall i in 0..64: load8(4096+i)==load8(8192+i));
fn sf_prove_prefix_block() {return crypto_equal(4096,8192,64);}

// The first WRITE covers only a suffix, even if the prefix does not
// end on a chunk boundary. A completed file has no next WRITE.
requires existing>=0 && size>=existing && size<=1073741824;
ensures (result==0)==(existing==size);
ensures !result || (result>0 && result<=32768 && existing+result>existing && existing+result<=size);
fn sf_prove_suffix(existing,size) {
    let at=sf_prefix(1,existing,size);
    assert at==existing;
    if at==size {return 0;}
    return sf_request_size(existing,size);
}

ensures (result>=0)==(size>=0 && size<=left);
ensures result== -1 || (result>=0 && result<=left && result==left-size);
fn sf_prove_charge(left,size) {return sf_charge(left,size);}

// No symlinks, unknown types, or regular files with missing, negative
// or unsigned-only sizes. Check both the source and destination policy.
ensures (result==0x4000)==((flags&4)!=0 && (mode&0xf000)==0x4000);
ensures (result==0x8000)==((flags&5)==5 && (mode&0xf000)==0x8000 && size>=0);
ensures result== -1 || result==0x4000 || result==0x8000;
fn sf_prove_type(flags,mode,size) {return sf_node_type(flags,mode,size);}

ensures result==((dest==0 || (dest==source && resume==1))
    && (source==0x8000 || (source==0x4000 && recursive==1 && level>=0 && level<32)));
ensures !result || (source!=0xa000 && dest!=0xa000);
fn sf_prove_node(source,dest,recursive,resume,level) {
    return sf_allow_node(source,dest,recursive,resume,level);
}

// One separator and one terminator fit in the 4096-byte path scratch.
// A component fits one 256-byte record, including its terminator.
ensures (result>0)==(parent>=1 && parent<=4093 && n>=1 && n<=255 && parent+n<=4094);
ensures !result || (result==parent+1+n && result+1<=4096 && n+1<=256);
fn sf_prove_child_size(parent,n) {return sf_child_size(parent,n);}

requires b>=0 && b<=255;
ensures result==(b>=32 && b!=47 && b!=92 && b!=127);
ensures !result || (b!=0 && b!=10 && b!=13 && b!=27);
fn sf_prove_name_byte(b) {return sf_name_byte(b);}

// Arbitrary getdents64 prefix. A valid record provides at least one
// byte for the bounded name scan, consumes input, and is never truncated.
requires n>=0 && n<=32768 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>=20 && result<=n && result==load8(p+16)+256*load8(p+17));
ensures n<20 || (result!=0)==(load8(p+16)+256*load8(p+17)>=20
    && load8(p+16)+256*load8(p+17)<=n);
fn sf_prove_dirent(p,n) {return sf_dirent_size(p,n);}

// Verify the ID and type decision on arbitrary header bytes. sf_slot's
// checked loop separately proves a returned slot is in the caller's
// active window and bears the requested ID, for all 16 possible depths.
requires writable_bytes(4096,32) && readable_bytes(8192,5);
reads bytes(4096,32),bytes(8192,5);
modifies bytes(4096,32);
ensures load64(4112)==5;
ensures !result || result==sf_spec_u32(8193);
ensures (result!=0)==(sf_spec_u32(8193)!=0 && (load8(8192)==101 || (!writing && load8(8192)==103)));
fn sf_prove_pipe_id(writing) {
    return sf_pipe_id(sw_begin(4096,8192,5),writing);
}

// Short DATA requests retain the exact right endpoint and advance by
// the number of bytes actually received. A retry cannot overlap them.
ensures (result>=0)==(at>=0 && want>0 && want<=32768 && got>0 && got<want && at+want>at);
ensures result== -1 || (result==at+got && got>0 && got<want);
ensures result<0 || (want-got>0 && want-got<want);
fn sf_prove_retry(at,want,got) {return sf_retry(at,want,got);}
