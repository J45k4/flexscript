import "png-common.flex";

// Block-local Huffman coding. The min-heap contains (weight << 16) | node.
// Internal nodes have increasing IDs, so a descending walk finds all depths.
fn im_png_heap_push(heap,count,value) {
    let i=count+1;
    while i>1 && load64(heap+(i>>1)*8)>value {
        store64(heap+i*8,load64(heap+(i>>1)*8));i=i>>1;
    }
    store64(heap+i*8,value);return count+1;
}

fn im_png_heap_pop(heap,count) {
    let result=load64(heap+8);let value=load64(heap+count*8);
    let i=1;let child=2;
    while child<count {
        if child+1<count && load64(heap+(child+1)*8)<load64(heap+child*8) {child=child+1;}
        let next=load64(heap+child*8);
        if value<=next {store64(heap+i*8,value);return result;}
        store64(heap+i*8,next);i=child;child=i*2;
    }
    store64(heap+i*8,value);return result;
}

// If an unusually skewed histogram exceeds the RFC depth limit, halve all
// weights, rounding up. At most sixteen shifts make the weights uniform.
fn im_png_lengths(freq,n,lens,limit,heap) {
    let parents=heap+2304;let depths=parents+2304;let shift=0;
    while shift<=16 {
        let i=0;let count=0;bytes_fill(parents,0,n*4);
        while i<n {
            let weight=load64(freq+i*8);
            if weight {
                weight=1+((weight-1)>>shift);
                count=im_png_heap_push(heap,count,(weight<<16)|i);
            }
            i=i+1;
        }
        // A complete two-leaf tree also covers empty distance histograms.
        if !count {count=im_png_heap_push(heap,0,65536);}
        if count==1 {
            let other=(load64(heap+8)&65535)==0;
            count=im_png_heap_push(heap,1,65536|other);
        }
        let next=n;
        while count>1 {
            let a=im_png_heap_pop(heap,count);let b=im_png_heap_pop(heap,count-1);
            bytes_store32(parents+(a&65535)*4,next);bytes_store32(parents+(b&65535)*4,next);
            count=im_png_heap_push(heap,count-2,((a+b)&(-65536))|next);next=next+1;
        }
        let max=0;store8(depths+next-1,0);i=next-2;
        while i>=0 {
            let parent=bytes_load32(parents+i*4);let length=0;
            if parent {length=load8(depths+parent)+1;if length>max {max=length;}}
            store8(depths+i,length);i=i-1;
        }
        if max<=limit {bytes_copy(lens,depths,n);return 1;}
        shift=shift+1;
    }
    return 0;
}

fn im_png_encode_tree(codes,lens,n,next) {
    if !im_png_canonical(next,lens,n,0) {return 0;}
    let i=0;
    while i<n {
        let length=load8(lens+i);
        if length {
            let slot=next+length*8;let code=load64(slot);store64(slot,code+1);
            bytes_store32(codes+i*4,(im_png_reverse(code,length)<<4)|length);
        }
        i=i+1;
    }
    return 1;
}

// Emit the run-length alphabet for the combined literal and distance lengths.
fn im_png_runs(lens,n,stream,freq) {
    bytes_fill(freq,0,19*8);let i=0;let count=0;
    while i<n {
        let symbol=load8(lens+i);let run=1;let extra=0;
        while run<138 && i+run<n && load8(lens+i+run)==symbol {run=run+1;}
        if !symbol && run>=11 {symbol=18;extra=run-11;}
        else if !symbol && run>=3 {symbol=17;extra=run-3;}
        else if run>=3 && i && load8(lens+i-1)==symbol {
            if run>6 {run=6;}symbol=16;extra=run-3;
        }else {run=1;}
        store8(stream+count*2,symbol);store8(stream+count*2+1,extra);
        let slot=freq+symbol*8;store64(slot,load64(slot)+1);
        i=i+run;count=count+1;
    }
    return count;
}

// A token is a literal, or a length symbol (9 bits), distance symbol (5),
// length extra bits (5) and distance extra bits (13).
fn im_png_match(length,distance) {
    let lc=length+254;let le=0;let dc=distance-1;let de=0;
    if length==258 {lc=285;}
    else if length>10 {
        let bits=word_high_bit(length-3)-2;
        lc=261+bits*4+(((length-3)>>bits)&3);le=(length-3)&((1<<bits)-1);
    }
    if distance>4 {
        let bits=word_high_bit(distance-1)-1;
        dc=2+bits*2+(((distance-1)>>bits)&1);de=(distance-1)&((1<<bits)-1);
    }
    return lc|(dc<<9)|(le<<14)|(de<<19);
}

// Keep a 32 KiB sliding history across block boundaries. One-based offsets
// leave zero for empty buckets. Bound the search even for highly repetitive
// data, and retain both ends of a long match for subsequent searches.
fn im_png_tokens(raw,i,end,heads,links,tokens,freq) {
    bytes_fill(freq,0,316*8);store64(freq+256*8,1);
    let count=0;
    while i<end {
        let length=0;let distance=0;
        if i<=end-4 {
            let key=bytes_load32(raw+i)&0xffffff;
            let bucket=heads+(((key*2654435761)>>16)&65535)*4;
            let prev=bytes_load32(bucket)-1;let tries=0;
            let max=end-i;if max>258 {max=258;}
            while prev>=0 && i-prev<=32768 && tries<8 && length<max {
                if (bytes_load32(raw+prev)&0xffffff)==key {
                    let found=3+bytes_common_prefix(raw+i+3,raw+prev+3,max-3);
                    if found>length {length=found;distance=i-prev;}
                }
                prev=bytes_load32(links+(prev&32767)*4)-1;tries=tries+1;
            }
            bytes_store32(links+(i&32767)*4,bytes_load32(bucket));bytes_store32(bucket,i+1);
        }
        let token=load8(raw+i);
        if length>=4 || (length==3 && distance<=4096) {
            token=im_png_match(length,distance);
            let slot=freq+(286+((token>>9)&31))*8;store64(slot,load64(slot)+1);
            let j=i+1;let stop=i+length;
            while j<stop && j<=end-4 {
                let key=bytes_load32(raw+j)&0xffffff;
                let bucket=heads+(((key*2654435761)>>16)&65535)*4;
                bytes_store32(links+(j&32767)*4,bytes_load32(bucket));bytes_store32(bucket,j+1);
                j=j+1;if j==i+8 && length>16 {j=stop-8;}
            }
            i=stop;
        }else {i=i+1;}
        let slot=freq+(token&511)*8;store64(slot,load64(slot)+1);
        bytes_store32(tokens+count*4,token);count=count+1;
    }
    return count;
}

fn im_png_price(freq,lens,n) {
    let i=0;let bits=0;
    while i<n {bits=bits+load64(freq+i*8)*load8(lens+i);i=i+1;}
    return bits;
}

// The block price is checked against the exact output capacity before writing.
// The four zlib trailer bytes provide room for the final unaligned store.
fn im_png_put(dst,bit,value,width) {
    let p=dst+(bit>>3);let shift=bit&7;
    bytes_store32(p,(load8(p)&((1<<shift)-1))|(value<<shift));return bit+width;
}

fn im_png_put_header(dst,bit,nl,nd,nc,cl,clcodes,stream,runs) {
    bit=im_png_put(dst,bit,(nl-257)|((nd-1)<<5)|((nc-4)<<10),14);
    let i=0;
    while i<nc {bit=im_png_put(dst,bit,load8(cl+im_png_cl_order(i)),3);i=i+1;}
    i=0;
    while i<runs {
        let symbol=load8(stream+i*2);let entry=bytes_load32(clcodes+symbol*4);
        bit=im_png_put(dst,bit,entry>>4,entry&15);
        if symbol>=16 {
            let width=2;if symbol==17 {width=3;}else if symbol==18 {width=7;}
            bit=im_png_put(dst,bit,load8(stream+i*2+1),width);
        }
        i=i+1;
    }
    return bit;
}

fn im_png_put_tokens(dst,bit,tokens,count,lit,dist) {
    let i=0;
    while i<count {
        let token=bytes_load32(tokens+i*4);let symbol=token&511;
        let entry=bytes_load32(lit+symbol*4);
        bit=im_png_put(dst,bit,entry>>4,entry&15);
        if symbol>256 {
            if symbol>=265 && symbol<285 {bit=im_png_put(dst,bit,(token>>14)&31,(symbol-261)>>2);}
            let dc=(token>>9)&31;entry=bytes_load32(dist+dc*4);
            bit=im_png_put(dst,bit,entry>>4,entry&15);
            if dc>=4 {bit=im_png_put(dst,bit,token>>19,(dc>>1)-1);}
        }
        i=i+1;
    }
    let eob=bytes_load32(lit+256*4);return im_png_put(dst,bit,eob>>4,eob&15);
}

// Choose the shortest block, including dynamic tree headers or stored padding.
// Each block fits the 16-bit stored length, bounding incompressible output.
fn im_png_block(raw,start,end,final,work,dst,bit,limit) {
    let tokens=work+393216;let freq=work+655360;let df=freq+286*8;
    let count=im_png_tokens(raw,start,end,work,work+262144,tokens,freq);
    let heap=freq+316*8;let lens=heap+5248;let joined=lens+320;
    let stream=joined+320;let cf=stream+640;let cl=cf+160;
    let clcodes=cl+24;let codes=clcodes+80;
    let fixed=freq+12288;let lit=fixed+320;let dist=lit+288*4;
    if !im_png_lengths(freq,286,lens,15,heap) || !im_png_lengths(df,30,lens+286,15,heap) {return -1;}
    let nl=286;let nd=30;
    while nl>257 && !load8(lens+nl-1) {nl=nl-1;}
    while nd>1 && !load8(lens+286+nd-1) {nd=nd-1;}
    bytes_copy(joined,lens,nl);bytes_copy(joined+nl,lens+286,nd);
    let runs=im_png_runs(joined,nl+nd,stream,cf);
    if !im_png_lengths(cf,19,cl,7,heap) {return -1;}
    let nc=19;while nc>4 && !load8(cl+im_png_cl_order(nc-1)) {nc=nc-1;}
    let header=14+nc*3+im_png_price(cf,cl,19)+2*load64(cf+128)+3*load64(cf+136)+7*load64(cf+144);
    let extra=0;let i=265;
    while i<285 {extra=extra+load64(freq+i*8)*((i-261)>>2);i=i+1;}
    i=4;while i<30 {extra=extra+load64(df+i*8)*((i>>1)-1);i=i+1;}
    let best=bit+3+extra+im_png_price(freq,fixed,286)+im_png_price(df,fixed+288,30);
    let dynamic=bit+3+extra+header+im_png_price(freq,lens,316);
    let stored=((bit+10)&(-8))+32+8*(end-start);let kind=1;
    if dynamic<best {best=dynamic;kind=2;}
    if stored<best {best=stored;kind=0;}
    if best>limit {return -1;}
    bit=im_png_put(dst,bit,final|(kind<<1),3);
    if !kind {
        let p=dst+((bit+7)>>3);let n=end-start;
        bytes_store32(p,n|((65535-n)<<16));bytes_copy(p+4,raw+start,n);return best;
    }
    if kind==2 {
        lit=codes;dist=codes+286*4;
        if !im_png_encode_tree(clcodes,cl,19,heap) || !im_png_encode_tree(lit,lens,286,heap) ||
           !im_png_encode_tree(dist,lens+286,30,heap) {return -1;}
        bit=im_png_put_header(dst,bit,nl,nd,nc,cl,clcodes,stream,runs);
    }
    bit=im_png_put_tokens(dst,bit,tokens,count,lit,dist);
    if bit!=best {return -1;}
    return bit;
}

fn im_png_store_be32(p,value) {
    store8(p,value>>24);store8(p+1,value>>16);store8(p+2,value>>8);store8(p+3,value);return 0;
}

// 65536 hash heads, 32768 links, 65536 tokens (all 32-bit) and 16 KiB
// for histograms, tree construction, codes and the run-length stream.
fn im_png_deflate(raw,n,z,cap,work) {
    let fixed=work+655360+12288;let codes=fixed+320;
    im_png_fixed_lengths(fixed);
    im_png_encode_tree(codes,fixed,288,work+655360);
    im_png_encode_tree(codes+288*4,fixed+288,32,work+655360);
    store8(z,0x78);store8(z+1,0x9c);
    let at=0;let bit=0;
    while at<n {
        let end=at+65535;if end>n {end=n;}
        bit=im_png_block(raw,at,end,end==n,work,z+2,bit,(cap-6)*8);
        if bit<0 {return 0;}
        at=end;
    }
    let bytes=(bit+7)>>3;
    im_png_store_be32(z+2+bytes,im_png_adler(raw,n));return bytes+6;
}
