// Source proofs over the production HPACK routines.
import "../hpack.flex";

// All valid prefixes and tags, including the boundary where the initial
// octet saturates and a zero continuation must be emitted.
requires mask>=1 && mask<=255 && !(mask&(mask+1));
requires tag>=0 && tag<=255 && !(tag&mask);
requires x>=0 && x<=0x7fffffff;
requires writable_bytes(4096,6);
reads bytes(4096,6);
modifies bytes(4096,6);
ensures result==x;
ensures (load8(4096)&(255-mask))==tag;
fn hpk_prove_integer(x,mask,tag) {
    let n=hpk_write_int(4096,6,tag,mask,x);
    assert n>=1 && n<=6;
    assert (n==1)==(x<mask);
    assert n==1 || (load8(4096)&mask)==mask;
    // The decoder packs the value and the consumed width together.
    // Check both parts on each encoding path, including the 31-bit cap.
    let value=hpk_read_int(4096,n,mask);
    assert n!=1 || value==x*8+1;
    assert n!=2 || value==x*8+2;
    assert n!=3 || value==x*8+3;
    assert n!=4 || value==x*8+4;
    assert n!=5 || value==x*8+5;
    assert n!=6 || value==x*8+6;
    assert (value&7)==n;
    return value>>3;
}

// For arbitrary input, never read beyond a short prefix. A successful
// token consumes at least one byte and its value is bounded to 31 bits.
requires n>=0 && n<=6 && readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result== -1 || (result>=0 && (result>>3)<=0x7fffffff
    && (result&7)>=1 && (result&7)<=n);
fn hpk_prove_read(n,mask) {return hpk_read_int(4096,n,mask);}

// For each possible short capacity, never write beyond the caller's
// span and leave every byte untouched on failure.
requires cap>=0 && cap<=6;
requires writable_bytes(4096,6);
reads bytes(4096,6);
modifies bytes(4096,cap);
ensures result== -1 || (result>=1 && result<=cap);
ensures result!= -1 || (forall i in 0..6: load8(4096+i)==old(load8(4096+i)));
fn hpk_prove_write(cap,tag,mask,x) {
    return hpk_write_int(4096,cap,tag,mask,x);
}

// All static name and exact-match indices. Never issue an indexed field
// for sensitive input, even if the lookup were to supply an exact match.
requires index>= -61 && index<=61;
requires writable_bytes(4096,2);
reads bytes(4096,2);
modifies bytes(4096,2);
ensures (result== -1)==(sensitive && index<0);
ensures result== -1 || (result>=1 && result<=2);
ensures result== -1 || !sensitive || (load8(4096)&240)==16;
ensures result== -1 || sensitive || index<0 || (load8(4096)&240)==0;
ensures result== -1 || index>=0 || (result==1 && load8(4096)==128-index);
fn hpk_prove_field_head(index,sensitive) {return hpk_field_head(4096,2,index,sensitive);}

// The only 30-bit lookahead excluded from the octet table is EOS.
ensures (result&31)>=5 && (result&31)<=30;
ensures (result>>5)>=0 && (result>>5)<=256;
ensures ((result>>5)==256)==((word&0x3fffffff)==0x3fffffff);
fn hpk_prove_prefix(word) {
    let x=word&0x3fffffff;
    let code=hpk_huffman_prefix(x);
    assert x>=0x3fff8000 || (code>>5)<95;
    assert x<0x3fff8000 || (code>>5)<=256;
    return code;
}

// Include partial final octets and every possible refill alignment.
requires count>=0 && count<=37 && bits>=0 && bits<(1<<count);
ensures result>=0 && result<0x40000000;
ensures count>=30 || result==(bits<<(30-count));
ensures count<30 || result==(bits>>(count-30));
fn hpk_prove_window(bits,count) {return hpk_huffman_window(bits,count);}

// For every candidate, consume only a complete non-EOS code. A partial
// code may terminate the string precisely when it is valid padding.
requires count>=0 && count<=37;
requires (code>>5)>=0 && (code>>5)<=256 && (code&31)>=5 && (code&31)<=30;
ensures (result==0)==((code&31)>count && count<=7 && bits==(1<<count)-1);
ensures (result>0)==((code&31)<=count && (code>>5)<256);
ensures result== -1 || result==0 || result==code;
fn hpk_prove_huffman_use(bits,count,code) {return hpk_huffman_use(bits,count,code);}

// Compose all three production functions for every possible valid tail.
requires count>=0 && count<=7;
ensures result==0;
fn hpk_prove_padding(count) {
    let bits=(1<<count)-1;
    let prefix=hpk_huffman_prefix(hpk_huffman_window(bits,count));
    return hpk_huffman_use(bits,count,prefix);
}

// An EOS always fails, whatever the alignment of the next octet.
requires trailing>=0 && trailing<=7;
ensures result== -1;
fn hpk_prove_eos(trailing,suffix) {
    let bits=(0x3fffffff<<trailing)|(suffix&((1<<trailing)-1));
    let lookahead=hpk_huffman_window(bits,30+trailing);
    assert lookahead==0x3fffffff;
    let prefix=hpk_huffman_prefix(lookahead);
    assert (prefix>>5)==256 && (prefix&31)==30;
    return hpk_huffman_use(bits,30+trailing,prefix);
}

// Both the descriptor index and the payload cursor can wrap at most
// once. Advancing by a complete buffer aliases exactly its old position.
requires slots>=1 && slots<=65536 && head>=0 && head<slots;
requires age>=0 && age<=slots;
ensures result>=0 && result<slots;
ensures result==head+age || result+slots==head+age;
ensures (age!=0 && age!=slots) || result==head;
fn hpk_prove_slot(head,age,slots) {return hpk_slot(head,age,slots);}

// For every nonempty table, each slot admitted by the cursor bound
// has a full descriptor between the output arena and the payload ring.
requires limit>=32 && limit<=65536;
requires slot>=0 && slot<(limit>>5);
ensures result>=72000 && result+8<=72000+8*(limit>>5);
fn hpk_prove_dynamic(limit,slot) {
    let bytes=hpk_storage(limit);
    assert bytes<=153920;
    let ring=hpk_descriptor(limit>>5);
    assert ring+limit==bytes;
    return hpk_descriptor(slot);
}

// All byte offsets and lengths permitted by the table and list bounds
// survive packing, including empty fields at the wrap point.
requires at>=0 && at<65536 && nn>=0 && nn<=65504 && vn>=0 && vn<=65504-nn;
ensures result==at;
fn hpk_prove_entry(at,nn,vn) {
    let entry=hpk_entry(at,nn,vn);
    let name=hpk_nn(entry);let value=hpk_vn(entry);
    assert name==nn && value==vn;
    return hpk_offset(entry);
}

requires limit>=32 && limit<=65536 && at>=0 && at<limit;
requires n>=1 && n<=limit;
ensures result>=1;
ensures result<=n;
ensures result<=limit-at;
ensures result==n || result==limit-at;
ensures n-result<=limit-result;
fn hpk_prove_ring(limit,at,n) {
    assert limit-at>=1;
    return hpk_part(limit,at,n);
}

// Both NUL terminators fit within the 32 bytes charged per field.
ensures (result>=0)==(count>=0 && count<256 && used>=0 && used<=65504);
ensures result<0 || (used+result+2<=65536 && used+result+32==65536);
ensures result<0 || (320+24*count>=320 && 320+24*count+24<=6464);
fn hpk_prove_list(used,count) {return hpk_room(used,count);}

requires room>=0 && room<=65504;
ensures result==(nn>=0 && nn<=room && vn>=0 && vn<=room-nn);
ensures !result || (nn+vn>=0 && nn+vn<=room);
fn hpk_prove_fits(room,nn,vn) {return hpk_fits(room,nn,vn);}

requires limit>=0 && limit<=65536 && previous>=0 && previous<=limit;
ensures result==(fields==0 && size>=0 && size<=limit && updates>=0 && updates<=1
    && (updates!=1 || previous<=size));
fn hpk_prove_update(fields,updates,previous,limit,size) {
    return hpk_update_ok(fields,updates,previous,limit,size);
}

// A rejected block hides any partial output and prevents resumption.
requires writable_bytes(4096,64);
reads bytes(4096,64);
modifies bytes(4144,8);
ensures result==0 && load64(4144)== -1;
fn hpk_prove_failure(block,n) {
    hpk_fail(4096);
    let resumed=hpack_decode(4096,block,n);
    assert !resumed;
    return hpack_count(4096);
}
