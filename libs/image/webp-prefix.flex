import "webp-common.flex";

// VP8L bit writer. The cursor advances by the logical size even on overflow.
// The encoder checks the final cursor against the exact precomputed size.
fn wple_put(s,value,n) {
    let bits=load64(s+24);
    let word=load64(s+16)|((value&((1<<n)-1))<<bits);
    bits=bits+n;
    if bits>=32 {
        let p=load64(s);
        if p<=load64(s+8)-4 {bytes_store32(p,word);}
        store64(s,p+4);word=word>>32;bits=bits-32;
    }
    store64(s+16,word);store64(s+24,bits);return 0;
}
fn wple_finish(s) {
    let p=load64(s);let bits=load64(s+24);let word=load64(s+16);
    while bits>0 {
        if p<load64(s+8) {store8(p,word);}
        p=p+1;word=word>>8;bits=bits-8;
    }
    return p;
}
fn wple_emit(s,packed) {return wple_put(s,packed>>4,packed&15);}
fn wple_simple(s,a,b) {
    wple_put(s,1|((a!=b)<<1)|((a>1)<<2),3);
    if a>1 {wple_put(s,a,8);}else {wple_put(s,a,1);}
    if b!=a {wple_put(s,b,8);}
    return 0;
}
fn wple_constant(s,pixel) {
    let g=(pixel>>8)&255;let r=(pixel>>16)&255;let b=pixel&255;let a=pixel>>24;
    wple_simple(s,g,g);wple_simple(s,r,r);wple_simple(s,b,b);
    wple_simple(s,a,a);wple_simple(s,0,0);
    return 0;
}

// Min-heap of (weight, node index), with index as a deterministic tie break.
fn wple_push(heap,n,key) {
    while n>1 && load64(heap+(n>>1)*8)>key {
        store64(heap+n*8,load64(heap+(n>>1)*8));n=n>>1;
    }
    store64(heap+n*8,key);return 0;
}
fn wple_pop(heap,n) {
    let first=load64(heap+8);let key=load64(heap+n*8);let i=1;
    while i*2<n {
        let child=i*2;
        if child+1<n && load64(heap+(child+1)*8)<load64(heap+child*8) {child=child+1;}
        let next=load64(heap+child*8);
        if key<=next {store64(heap+i*8,key);return first;}
        store64(heap+i*8,next);i=child;
    }
    store64(heap+i*8,key);return first;
}

// Replace a histogram with its canonical codes, packed as reversed bits
// above the length nibble. A raised minimum weight balances trees that
// would exceed the 15-bit limit (7 bits for the code-length alphabet).
fn wple_codes(s,hist,n,limit) {
    let counts=s+320;let codes=s+448;
    let heap=s+15360;let parents=s+20480;let lengths=s+24832;
    let minimum=1;let maxlen=limit+1;
    while maxlen>limit {
        let size=0;let i=0;
        while i<n {
            let weight=load64(hist+i*8);
            if weight {
                if weight<minimum {weight=minimum;}
                size=size+1;wple_push(heap,size,(weight<<16)|i);
            }
            i=i+1;
        }
        if size<2 {
            let symbol=0;if size {symbol=load64(heap+8)&65535;}
            store64(hist+symbol*8,1);return 0;
        }
        let node=n;
        while size>1 {
            let a=wple_pop(heap,size);let b=wple_pop(heap,size-1);
            bytes_store32(parents+(a&65535)*4,node);
            bytes_store32(parents+(b&65535)*4,node);
            size=size-1;wple_push(heap,size,((a+b)&-65536)|node);
            node=node+1;
        }
        // Parents always have larger indices, so a reverse walk suffices.
        i=node-1;store8(lengths+i,0);maxlen=0;
        while i {
            i=i-1;
            if i>=n || load64(hist+i*8) {
                let depth=load8(lengths+bytes_load32(parents+i*4))+1;
                store8(lengths+i,depth);
                if depth>maxlen {maxlen=depth;}
            }
        }
        minimum=minimum*2;
    }
    bytes_fill(counts,0,128);
    let i=0;
    while i<n {
        if load64(hist+i*8) {
            let p=counts+load8(lengths+i)*8;store64(p,load64(p)+1);
        }
        i=i+1;
    }
    let next=0;i=1;
    while i<=maxlen {
        next=next<<1;store64(codes+i*8,next);
        next=next+load64(counts+i*8);i=i+1;
    }
    let cost=0;i=0;
    while i<n {
        let freq=load64(hist+i*8);
        if freq {
            let length=load8(lengths+i);let p=codes+length*8;
            let code=wpl_reverse(load64(p),length);store64(p,load64(p)+1);
            store64(hist+i*8,(code<<4)|length);cost=cost+freq*length;
        }
        i=i+1;
    }
    return cost;
}

// Run-length encode a code-length vector, recording a histogram of its own
// 19-symbol alphabet. A token packs symbol, extra bit count and extra value.
fn wple_lengths(hist,n,meta,tokens) {
    bytes_fill(meta,0,19*8);let count=0;let i=0;let previous=8;
    while i<n {
        let value=load64(hist+i*8)&15;let end=i+1;
        while end<n && (load64(hist+end*8)&15)==value {end=end+1;}
        while i<end {
            let run=end-i;let symbol=value;let bits=0;let extra=0;
            if !value && run>=11 {
                if run>138 {run=138;}
                symbol=18;bits=7;extra=run-11;
            }else if !value && run>=3 {
                symbol=17;bits=3;extra=run-3;
            }else if value==previous && run>=3 {
                if run>6 {run=6;}
                symbol=16;bits=2;extra=run-3;
            }else {
                run=1;if value {previous=value;}
            }
            let entry=meta+symbol*8;store64(entry,load64(entry)+1);
            bytes_store32(tokens+count*4,symbol|(bits<<8)|(extra<<16));
            count=count+1;i=i+run;
        }
    }
    return count;
}

fn wple_tree(s,hist,n) {
    let cost=wple_codes(s,hist,n,15);
    let first=-1;let last=0;let used=0;let i=0;
    while i<n {
        if load64(hist+i*8) {
            if first<0 {first=i;}
            last=i;used=used+1;
        }
        i=i+1;
    }
    if used<=2 && last<256 {
        wple_simple(s,first,last);
    }else {
        let meta=s+12288;let tokens=s+12800;
        let count=wple_lengths(hist,n,meta,tokens);
        wple_codes(s,meta,19,7);
        let size=19;
        while size>4 && !load64(meta+wpl_order(size-1)*8) {size=size-1;}
        wple_put(s,0,1);wple_put(s,size-4,4);
        let single=-1;i=0;
        while i<size {
            let symbol=wpl_order(i);let length=load64(meta+symbol*8)&15;
            wple_put(s,length,3);
            if length {if single==-1 {single=symbol;}else {single=-2;}}
            i=i+1;
        }
        if single>=0 {store64(meta+single*8,0);}
        wple_put(s,0,1); // describe the full alphabet
        i=0;
        while i<count {
            let token=bytes_load32(tokens+i*4);
            wple_emit(s,load64(meta+(token&255)*8));
            if token>>8 {wple_put(s,token>>16,(token>>8)&255);}
            i=i+1;
        }
    }
    // The single length of one is transmitted in the tree description,
    // but no bits are consumed when reading the symbol itself.
    if used==1 {store64(hist+first*8,0);}
    return cost;
}
