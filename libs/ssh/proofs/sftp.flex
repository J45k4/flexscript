// Check the production SFTP parsers and transfer bounds. The cursor and
// wire prefix use disjoint model addresses. Wire bytes remain symbolic.
import "../sftp-packet.flex";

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
// borrowed view. Verify both exact fits and all inconsistent wire sizes.
requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires n>=4 && n<=262139;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures !result || (sf_spec_u32(8192)==n-4 && n<=260);
ensures !result || (result==8196 && load64(4120)<=256 && load64(4112)==n);
fn sf_prove_handle(n) {return sf_handle_data(sw_begin(4096,8192,n));}

requires writable_bytes(4096,32) && writable_bytes(8192,4);
requires n>=0 && n<=256;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32),bytes(8192,4);
ensures result==8196 && load64(4120)==n && load64(4112)==n+4;
fn sf_prove_exact_handle(n) {
    cr_store32be(8192,n);
    return sf_handle_data(sw_begin(4096,8192,n+4));
}

requires writable_bytes(4096,32) && readable_bytes(8192,4);
requires n>=4 && n<=262139;
reads bytes(4096,32),bytes(8192,4);
modifies bytes(4096,32);
ensures !result || (sf_spec_u32(8192)==n-4 && n>4 && n-4<=want && want<=32768);
ensures !result || (result==8196 && load64(4120)==n-4 && load64(4112)==n);
ensures !result || (result+load64(4120)==8192+n && load64(4120)>0 && load64(4120)<=32768);
fn sf_prove_data(n,want) {return sf_read_data(sw_begin(4096,8192,n),want);}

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
ensures !result || at==limit || result==32768 || at+result==limit;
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
