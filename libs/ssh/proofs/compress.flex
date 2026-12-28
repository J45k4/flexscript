import "../compress.flex";

// Admission rules include both packet buffers and the entire stream.
ensures !result || (n>=1 && n<=262144 && cap>=1 && cap<=262144);
ensures !result || (p>0 && out>0 && z>0 && p<=0x7fffffffffffffff-n
    && out<=0x7fffffffffffffff-cap && z<=0x7fffffffffffffff-98368);
ensures !result || ((p+n<=out || out+cap<=p) && (p+n<=z || z+98368<=p)
    && (out+cap<=z || z+98368<=out));
fn sz_prove_spans(z,p,n,out,cap) {return sz_spans(z,p,n,out,cap);}

// A direction cannot be switched or a failed stream silently restarted.
requires writable_bytes(4096,8) && (mode==1 || mode==2);
requires n>=1 && n<=262144 && cap>=1 && cap<=262144;
reads bytes(4096,8);
modifies bytes(4096,8);
ensures result==(old(load64(4096))==0 || old(load64(4096))==mode);
ensures !result || load64(4096)== -1;
ensures result || load64(4096)==old(load64(4096));
fn sz_prove_begin(mode,n,cap) {return sz_begin(4096,131072,n,393216,cap,mode);}

requires start>=0 && start<32768 && keep>=1 && keep<=32768;
ensures result>=1 && result<=keep && start+result<=32768;
ensures result==keep || start+result==32768;
ensures keep-result<=start;
fn sz_prove_ring(start,keep) {return sz_part(start,keep);}

// All 2^18 possible packet sizes. Count one five-byte header per
// stored block plus the empty sync marker and the initial zlib header.
ensures result>=12 && result<=32;
fn sz_prove_stored_size(raw) {
    let n=1+(raw&262143);let r=sz_stored_size(n);
    assert n>65535 || r==n+10;
    assert n<=65535 || n>131070 || r==n+15;
    assert n<=131070 || n>196605 || r==n+20;
    assert n<=196605 || n>262140 || r==n+25;
    assert n<=262140 || r==n+30;
    assert r+2<=262144 || n>262112;
    return r+2-n;
}

requires word>=0 && word<=0xffffffff;
requires at>=0 && at<=n && n<=262144 && pos>=0 && pos<=cap && cap<=262144;
ensures (result>=0)==((word>>16)==65535-(word&65535)
    && (word&65535)<=n-at && (word&65535)<=cap-pos);
ensures result== -1 || (result==(word&65535) && at+result<=n && pos+result<=cap);
fn sz_prove_stored_length(word,at,n,pos,cap) {
    return sz_stored_length(word,at,n,pos,cap);
}

// The decoder's match gate must establish both available history and
// space for every byte, including self-overlapping copies.
requires have>=0 && have<=32768 && window>=256 && window<=32768;
requires pos>=0 && pos<=cap && cap<=262144;
ensures result==(length>=3 && length<=258 && d>=1 && d<=window
    && d<=have+pos && length<=cap-pos);
ensures !result || (d<=32768 && pos-d<pos && pos+length>pos && pos+length<=cap);
fn sz_prove_copy(have,window,pos,cap,length,d) {
    return sz_can_copy(have,window,pos,cap,length,d);
}

// Model any step of a match. Only the history ring and the prefix
// already produced may be read. Only the next output byte may change.
requires head>=0 && head<32768 && i>=0 && i<262144 && d>=1 && d<=32768;
requires readable_bytes(4096,32768) && writable_bytes(65536,262144);
reads bytes(4096,32768),bytes(65536,i);
modifies bytes(65536+i,1);
ensures result==i+1;
fn sz_prove_byte(head,i,d) {return sz_copy_byte(4096,head,65536,i,d);}

// No extra bytes of lookahead after the end of the received packet.
requires n>=0 && n<=262144 && bit>=0 && bit<=n*8;
requires readable_bytes(4096,n);
reads bytes(4096,n);
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures bit<n*8 || !result;
fn sz_prove_peek(n,bit) {return sz_peek(4096,n,bit);}

// Model a field starting in the first byte of a suffix. Every alignment
// and capacity through the longest possible field, including no space.
requires cap>=0 && cap<=4 && bit>= -1 && bit<=7;
requires writable_bytes(4096,cap);
reads bytes(4096,cap);
modifies bytes(4096,cap);
ensures (result>=0)==(width>=1 && width<=18 && bit>=0 && width<=cap*8-bit);
ensures result== -1 || (result==bit+width && result>bit && result<=cap*8);
fn sz_prove_put(cap,bit,value,width) {return sz_put(4096,cap,bit,value,width);}

// All eight alignments and field widths 1 through 18. Check the actual
// bit writer and reader, including preservation of the preceding field.
requires (w&31)<18;
requires writable_bytes(4096,4);
reads bytes(4096,4);
modifies bytes(4096,4);
ensures result==(value&((1<<((w&31)+1))-1));
fn sz_prove_fields(align,w,value) {
    let bit=align&7;let width=1+(w&31);
    let prefix=load8(4096)&((1<<bit)-1);
    let end=sz_put(4096,4,bit,value,width);
    assert end==bit+width;
    assert (load8(4096)&((1<<bit)-1))==prefix;
    return sz_peek(4096,4,bit)&((1<<width)-1);
}

// All byte alignments of the ten-bit partial-flush block. The following
// packet must finish exactly the omitted zero suffix.
ensures (result>=0)==(left>=3 && left<=10 && bits==2);
ensures result== -1 || (result>=0 && result<=7 && result+left==10);
fn sz_prove_tail(left,bits) {return sz_tail(left,bits);}

requires first>=0 && first<=255;
ensures result==(pending>=0 && pending<=7 && (first&((1<<pending)-1))==0);
fn sz_prove_prefix(pending,first) {return sz_prefix(pending,first);}

// Every fixed literal, EOB, length and reserved code, with arbitrary
// following bits. Check the decoder's consumed width as well as value.
requires s>=0 && s<288;
ensures result==s;
fn sz_prove_fixed(s,following) {
    let code=sz_fixed_code(s);let width=code&15;
    assert width>=7 && width<=9;
    let entry=sz_fixed_symbol((code>>4)|(following<<width));
    assert (entry&15)==width;
    return entry>>4;
}

// The low 8 and 15 bits range over every permitted length and distance
// after subtraction of their respective minimums.
ensures result==3+(x&255);
fn sz_prove_length(x) {
    let length=3+(x&255);let s=sz_length_code(length);
    assert s>=257 && s<=285;
    let width=sz_length_bits(s);assert width>=0 && width<=5;
    return sz_length(s,x);
}

ensures result==1+(x&32767);
fn sz_prove_distance(x) {
    let d=1+(x&32767);
    let s=sz_distance_code(d);
    assert s>=0 && s<30;
    let width=sz_distance_bits(s);assert width>=0 && width<=13;
    let restored=sz_distance(s,x&32767);
    // Split the equivalence by interval to bound solver work.
    assert d>256 || restored==d;
    assert d<=256 || d>1024 || restored==d;
    assert d<=1024 || d>2048 || restored==d;
    assert d<=2048 || d>4096 || restored==d;
    assert d<=4096 || d>8192 || restored==d;
    assert d<=8192 || d>16384 || restored==d;
    assert d<=16384 || restored==d;
    return restored;
}

requires s>=0 && s<30;
ensures result==s;
fn sz_prove_distance_bits(s,following) {
    return sz_reverse(sz_reverse(s,5)|(following<<5),5);
}

requires cmf>=0 && cmf<=255 && flg>=0 && flg<=255;
ensures (result!=0)==((cmf&15)==8 && (cmf>>4)<=7 && !(flg&32)
    && (cmf*256+flg)%31==0);
ensures !result || (result>=256 && result<=32768 && result==(256<<(cmf>>4)));
fn sz_prove_header(cmf,flg) {return sz_window(cmf,flg);}

// The transmitted length permutation is injective and stays in the
// 19-byte code-length alphabet even for a full HCLEN.
requires (x&31)<19 && (y&31)<19;
ensures result>=0 && result<19;
fn sz_prove_order(x,y) {
    let i=x&31;let j=y&31;
    let a=sz_order(i);let b=sz_order(j);
    assert (a==b)==(i==j);
    return a;
}

// A stale or colliding two-byte slot may nominate only an in-window
// distance. Matching against the actual byte sequence is still required.
requires writable_bytes(4096,65536) && readable_bytes(73728,3);
reads bytes(4096,65536),bytes(73728,3);
modifies bytes(4096,65536);
ensures result>=1 && result<=32768;
fn sz_prove_recent(at) {
    return sz_recent(4096,73728,at);
}
