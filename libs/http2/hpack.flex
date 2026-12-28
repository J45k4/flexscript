// RFC 7541. One decoder per connection and compression direction.
// The HTTP/2 layer supplies a complete block and validates HTTP semantics.
import "hpack-integer.flex";
import "hpack-static.flex";
import "hpack-huffman.flex";

// 0/8 maximum and current table capacities, 16/24 bytes and entries
// in use, 32 newest slot, 40 next byte in the circular payload buffer.
// 48/56 decoded field count (-1 on failure) and charged list size.
// 64 Huffman symbols, 320 output descriptors, 6464 output bytes.
// 72000 dynamic descriptors followed by the dynamic payload buffer.
// Output descriptors hold a pointer and two lengths (24 bytes).
// Dynamic descriptors fit in one word because offsets are below 65536
// and each length is at most 65504. Both strings have a trailing NUL.
fn hpk_descriptor(slot) {return 72000+8*slot;}
fn hpk_storage(limit) {return hpk_descriptor(limit>>5)+limit;}
fn hpk_entry(at,nn,vn) {return at|(nn<<16)|(vn<<32);}
fn hpk_offset(entry) {return entry&65535;}
fn hpk_nn(entry) {return (entry>>16)&65535;}
fn hpk_vn(entry) {return entry>>32;}

fn hpack_new(limit) {
    if limit<0 || limit>65536 {return 0;}
    let h=cr_alloc(hpk_storage(limit));
    if !h {return 0;}
    store64(h,limit);store64(h+8,limit);
    hpk_huffman_table(h+64);
    return h;
}
fn hpack_free(h) {
    if h<=0 {return 0;}
    return cr_free(h,hpk_storage(load64(h)));
}
fn hpack_count(h) {
    if h<=0 || load64(h+48)<0 {return 0;}
    return load64(h+48);
}
fn hpk_field(h,i) {
    if i<0 || i>=hpack_count(h) {return 0;}
    return h+320+24*i;
}
fn hpack_name(h,i) {
    let d=hpk_field(h,i);if !d {return 0;}
    return load64(d);
}
fn hpack_name_size(h,i) {
    let d=hpk_field(h,i);if !d {return 0;}
    return load64(d+8);
}
fn hpack_value(h,i) {
    let d=hpk_field(h,i);if !d {return 0;}
    return load64(d)+load64(d+8)+1;
}
fn hpack_value_size(h,i) {
    let d=hpk_field(h,i);if !d {return 0;}
    return load64(d+16);
}

// Dynamic entries are addressed newest first. Even a field with two
// empty strings costs 32 bytes, bounding the number of descriptors.
fn hpk_slot(head,age,slots) {
    let i=head+age;
    if i>=slots {return i-slots;}
    return i;
}
fn hpk_dynamic(h,age) {
    return h+hpk_descriptor(hpk_slot(load64(h+32),age,load64(h)>>5));
}
fn hpk_part(limit,at,n) {
    if n>limit-at {return limit-at;}
    return n;
}
fn hpk_ring(h,at,p,n,write) {
    let limit=load64(h);
    let ring=h+hpk_descriptor(limit>>5);
    let first=hpk_part(limit,at,n);
    if write {
        cr_copy(ring+at,p,first);
        cr_copy(ring,p+first,n-first);
    } else {
        cr_copy(p,ring+at,first);
        cr_copy(p+first,ring,n-first);
    }
    return 0;
}
fn hpk_evict(h,keep) {
    let used=load64(h+16);let count=load64(h+24);
    while used>keep {
        count=count-1;
        let entry=load64(hpk_dynamic(h,count));
        used=used-32-hpk_nn(entry)-hpk_vn(entry);
    }
    store64(h+16,used);store64(h+24,count);
    return 0;
}

// The complete field already resides in the output list. In particular
// its name survives eviction of the very entry used to obtain that name.
fn hpk_insert(h,p,nn,vn) {
    let cost=32+nn+vn;let cap=load64(h+8);
    if cost>cap {return hpk_evict(h,0);}
    hpk_evict(h,cap-cost);
    let limit=load64(h);
    let head=load64(h+32)-1;
    if head<0 {head=(limit>>5)-1;}
    store64(h+32,head);
    let at=load64(h+40);
    store64(hpk_dynamic(h,0),hpk_entry(at,nn,vn));
    hpk_ring(h,at,p,nn+vn+2,1);
    // Reserve the entire charged size. Since live entries form a FIFO
    // suffix totaling at most limit bytes, this cannot overwrite a survivor.
    store64(h+40,hpk_slot(at,cost,limit));
    store64(h+16,load64(h+16)+cost);
    store64(h+24,load64(h+24)+1);
    return 0;
}

fn hpk_room(used,count) {
    if used<0 || used>65504 || count<0 || count>=256 {return -1;}
    return 65504-used;
}
fn hpk_fits(room,nn,vn) {
    return nn>=0 && nn<=room && vn>=0 && vn<=room-nn;
}

// Copy an indexed name or a complete field into the output arena.
fn hpk_lookup(h,index,d,room,whole) {
    let out=load64(d);let nn=0;let vn=0;
    if index<1 {return 0;}
    if index<=61 {
        let row=hpk_static(index);nn=hpk_static_length(row);
        if whole {vn=hpk_static_length(row+nn+1);}
        if !hpk_fits(room,nn,vn) {return 0;}
        cr_copy(out,row,nn+1+vn);
    } else {
        let age=index-62;
        if age>=load64(h+24) {return 0;}
        let entry=load64(hpk_dynamic(h,age));
        nn=hpk_nn(entry);
        if whole {vn=hpk_vn(entry);}
        if !hpk_fits(room,nn,vn) {return 0;}
        hpk_ring(h,hpk_offset(entry),out,nn+1+vn,0);
    }
    store64(d+8,nn);store64(d+16,vn);
    return 1;
}

// Low 16 bits hold the decoded length (at most 65504). The remaining
// bits count wire bytes, including the integer. Both spans are bounded.
fn hpk_string(h,p,n,out,room) {
    let size=hpk_read_int(p,n,127);
    if size<0 {return -1;}
    let head=size&7;let len=size>>3;
    if len>n-head {return -1;}
    let written=len;
    if load8(p)&128 {
        written=hpk_unhuff(h+64,p+head,len,out,room);
        if written<0 {return -1;}
    } else {
        if len>room {return -1;}
        cr_copy(out,p+head,len);
    }
    return ((head+len)<<16)|written;
}

// Called only for a field representation, never for a table size update.
fn hpk_decode_field(h,p,n,first) {
    let count=load64(h+48);let used=load64(h+56);
    let room=hpk_room(used,count);
    if room<0 {return -1;}
    let whole=first>=128;
    let insert=first>=64 && first<128;
    let mask=15;
    if whole {mask=127;} else if insert {mask=63;}
    let id=hpk_read_int(p,n,mask);
    if id<0 {return -1;}
    let at=id&7;let index=id>>3;
    let d=h+320+24*count;let out=h+6464+used;
    store64(d,out);
    if index || whole {
        if !hpk_lookup(h,index,d,room,whole) {return -1;}
    } else {
        let name=hpk_string(h,p+at,n-at,out,room);
        if name<0 {return -1;}
        store64(d+8,name&65535);at=at+(name>>16);
    }
    let nn=load64(d+8);
    store8(out+nn,0);
    if !whole {
        let value=hpk_string(h,p+at,n-at,out+nn+1,room-nn);
        if value<0 {return -1;}
        store64(d+16,value&65535);at=at+(value>>16);
    }
    let vn=load64(d+16);
    store8(out+nn+1+vn,0);
    if insert {hpk_insert(h,out,nn,vn);}
    store64(h+48,count+1);store64(h+56,used+32+nn+vn);
    return at;
}

// Section 4.2 permits the smallest size and then the final size at the
// start of a block. Neither may exceed the advertised decoder limit.
fn hpk_update_ok(fields,updates,previous,limit,size) {
    return fields==0 && size>=0 && size<=limit
        && (updates==0 || (updates==1 && size>=previous));
}
fn hpk_fail(h) {store64(h+48,-1);return 0;}

fn hpack_decode(h,block,n) {
    if h<=0 || load64(h+48)<0 {return 0;}
    if n>262144 || !cr_span(block,n)
        || cr_overlap(h,hpk_storage(load64(h)),block,n) {return hpk_fail(h);}
    store64(h+48,0);store64(h+56,0);
    let at=0;let updates=0;
    while at<n {
        let first=load8(block+at);
        if first>=32 && first<64 {
            let size=hpk_read_int(block+at,n-at,31);
            if size<0 || !hpk_update_ok(load64(h+48),updates,load64(h+8),load64(h),size>>3) {
                return hpk_fail(h);
            }
            store64(h+8,size>>3);hpk_evict(h,size>>3);
            updates=updates+1;at=at+(size&7);
        } else {
            let step=hpk_decode_field(h,block+at,n-at,first);
            if step<1 {return hpk_fail(h);}
            at=at+step;
        }
    }
    return 1;
}

// The stateless request encoder never modifies a dynamic table. Protect
// credential and cookie fields even when the caller omits the sensitive flag.
fn hpk_matches_lower(p,n,lower) {
    let i=0;
    while i<n {
        let b=load8(p+i);
        if b>=65 && b<=90 {b=b+32;}
        if b!=load8(lower+i) {return 0;}
        i=i+1;
    }
    return 1;
}
fn hpk_private(p,n) {
    return (n==13 && hpk_matches_lower(p,n,"authorization"))
        || (n==19 && hpk_matches_lower(p,n,"proxy-authorization"))
        || (n==6 && hpk_matches_lower(p,n,"cookie"))
        || (n==10 && hpk_matches_lower(p,n,"set-cookie"));
}

// A negative result indicates an exact (name,value) match. Otherwise
// return the first matching name, or zero to encode the name literally.
fn hpk_find(name,nn,value,vn,sensitive) {
    let found=0;let i=1;
    while i<=61 {
        let row=hpk_static(i);
        if nn==hpk_static_length(row) && crypto_equal(row,name,nn) {
            if !found {found=i;}
            if sensitive {return found;}
            let val=row+nn+1;
            if vn==hpk_static_length(val) && crypto_equal(val,value,vn) {return -i;}
        } else if found {return found;}
        i=i+1;
    }
    return found;
}

// A sensitive field can use a static name, never a complete indexed
// field. Reject a negative (exact-match) index in that case.
fn hpk_field_head(out,cap,index,sensitive) {
    if sensitive {return hpk_write_int(out,cap,16,15,index);}
    if index<0 {return hpk_write_int(out,cap,128,127,-index);}
    return hpk_write_int(out,cap,0,15,index);
}

// Preflight the complete wire size and overlap before writing any byte.
fn hpack_encode_field(out,cap,name,nn,value,vn,sensitive) {
    if !hpk_fits(65504,nn,vn) || !cr_span(name,nn) || !cr_span(value,vn)
        || !cr_span(out,cap) {return -1;}
    sensitive=sensitive || hpk_private(name,nn);
    let index=hpk_find(name,nn,value,vn,sensitive);
    let size=1;
    if index>=0 {
        size=hpk_int_size(index,15)+hpk_int_size(vn,127)+vn;
        if !index {size=size+hpk_int_size(nn,127)+nn;}
    }
    if size>cap || cr_overlap(out,size,name,nn) || cr_overlap(out,size,value,vn) {return -1;}
    let at=hpk_field_head(out,cap,index,sensitive);
    if at<0 || index<0 {return at;}
    if !index {
        at=at+hpk_write_int(out+at,cap-at,0,127,nn);
        cr_copy(out+at,name,nn);at=at+nn;
    }
    at=at+hpk_write_int(out+at,cap-at,0,127,vn);
    cr_copy(out+at,value,vn);
    return at+vn;
}
