import "webp-common.flex";

// VP8L image-stream decoder (RFC 9649 section 3), also used by ALPH.
// The first 64 bytes hold bit position, limit, source, arena head, cursor,
// end, allocated bytes and allocation error. The remaining scratch holds
// the distance map, four transforms and the temporary prefix-code tables.
fn wpl_take(s,n) {
    n=(n+7)&-8;
    let p=load64(s+32);
    if n>load64(s+40)-p {
        let size=n+16;if size<65536 {size=65536;}
        if size>134217728-load64(s+48) {store64(s+56,1);return 0;}
        let block=alloc(size);
        if block<=0 {store64(s+56,1);return 0;}
        store64(block,load64(s+24));store64(block+8,size);
        store64(s+24,block);store64(s+40,block+size);
        store64(s+48,load64(s+48)+size);
        p=block+16;
    }
    store64(s+32,p+n);
    return p;
}

// Peek with zero extension for short final codes. Only consumed bits count
// against the input limit, including the zero-bit single-symbol case.
fn wpl_peek(s,at) {
    let p=load64(s+16)+(at>>3);
    if at+32<=load64(s+8) {return bytes_load32(p)>>(at&7);}
    let end=load64(s+16)+(load64(s+8)>>3);
    let word=0;
    while end>p {end=end-1;word=(word<<8)|load8(end);}
    return word>>(at&7);
}
fn wpl_bits(s,n) {
    let at=load64(s);store64(s,at+n);
    return wpl_peek(s,at)&((1<<n)-1);
}
fn wpl_prefix(s,code) {
    if code<4 {return code+1;}
    let n=(code-2)>>1;
    return ((2+(code&1))<<n)+wpl_bits(s,n)+1;
}

// A singleton is tagged with bit 0. Other trees have a lookup table for
// up to eight bits followed by binary nodes for longer codes. A nonzero
// low nibble is a leaf length, zero denotes a relative node offset.
fn wpl_symbol(s,t) {
    if t&1 {return t>>1;}
    let at=load64(s);let word=wpl_peek(s,at);
    let item=bytes_load32(t+8+(word&load64(t))*4);
    let bit=8;
    while !(item&15) {
        item=bytes_load32(t+(item>>4)+((word>>bit)&1)*4);
        bit=bit+1;
    }
    store64(s,at+(item&15));
    return item>>4;
}

fn wpl_build(s,lens,n,temporary) {
    let counts=s+320;let codes=s+448;
    bytes_fill(counts,0,128);
    let maxlen=0;let longs=0;let last=0;let i=0;
    while i<n {
        let length=load8(lens+i);
        if length {
            if length>15 {return 0;}
            if length>maxlen {maxlen=length;}
            if length>8 {longs=longs+1;}
            let p=counts+length*8;store64(p,load64(p)+1);last=i;
        }
        i=i+1;
    }
    if !maxlen {return 0;}
    if maxlen==1 && load64(counts+8)==1 {return (last<<1)|1;}
    // Verify completeness before allocating or populating any table.
    let next=0;i=1;
    while i<=maxlen {
        next=next<<1;store64(codes+i*8,next);
        next=next+load64(counts+i*8);
        if next>(1<<i) {return 0;}
        i=i+1;
    }
    if next!=(1<<maxlen) {return 0;}
    if temporary<0 {return 1;} // validated but unused spatial group
    let entries=256;if maxlen<8 {entries=1<<maxlen;}
    let node=8+entries*4;
    // Each binary subtree has fewer internal nodes than long leaves.
    let size=node+longs*8;let t=temporary;
    if !t {t=wpl_take(s,size);if !t {return 0;}}
    else if maxlen>7 {return 0;}
    store64(t,entries-1);
    i=0;
    while i<n {
        let length=load8(lens+i);
        if length {
            let p=codes+length*8;let code=wpl_reverse(load64(p),length);
            store64(p,load64(p)+1);
            let leaf=(i<<4)|length;
            if length<=8 {
                while code<entries {
                    bytes_store32(t+8+code*4,leaf);code=code+(1<<length);
                }
            }else {
                let slot=t+8+(code&255)*4;let bit=8;
                while bit<length {
                    let link=bytes_load32(slot);
                    if !link {
                        if node>size-8 {return 0;}
                        link=node<<4;node=node+8;bytes_store32(slot,link);
                    }
                    slot=t+(link>>4)+((code>>bit)&1)*4;bit=bit+1;
                }
                bytes_store32(slot,leaf);
            }
        }
        i=i+1;
    }
    return t;
}

fn wpl_tree(s,n,keep) {
    // The largest green alphabet is 256 literals, 24 lengths and 2048
    // cache indices. Lengths fit in the 2328 bytes starting at s+608.
    let lens=s+608;
    if wpl_bits(s,1) {
        let pair=wpl_bits(s,1);
        let a=wpl_bits(s,1+7*wpl_bits(s,1));let b=a;
        if pair {b=wpl_bits(s,8);}
        if a>=n || b>=n || load64(s)>load64(s+8) {return 0;}
        if !keep {return 1;}
        if a==b {return (a<<1)|1;}
        bytes_fill(lens,0,n);store8(lens+a,1);store8(lens+b,1);
    }else {
        let meta=s+576;bytes_fill(meta,0,19);
        let count=4+wpl_bits(s,4);let i=0;
        while i<count {store8(meta+wpl_order(i),wpl_bits(s,3));i=i+1;}
        let tree=wpl_build(s,meta,19,s+3072);
        if !tree {return 0;}
        let left=n;
        if wpl_bits(s,1) {
            left=2+wpl_bits(s,2+2*wpl_bits(s,3));
            if left>n {return 0;}
        }
        // The optional limit counts code-length symbols, including each
        // repeat instruction once, not the number of expanded lengths.
        let prev=8;i=0;
        while i<n && left {
            let symbol=wpl_symbol(s,tree);left=left-1;
            let value=symbol;let run=1;
            if symbol==16 {value=prev;run=3+wpl_bits(s,2);}
            else if symbol==17 {value=0;run=3+wpl_bits(s,3);}
            else if symbol==18 {value=0;run=11+wpl_bits(s,7);}
            else if symbol {prev=symbol;}
            if run>n-i || load64(s)>load64(s+8) {return 0;}
            bytes_fill(lens+i,value,run);i=i+run;
        }
        bytes_fill(lens+i,0,n-i);
    }
    return wpl_build(s,lens,n,keep-1);
}

fn wpl_pixels(s,dst,w,h,main_image) {
    let cache=0;let cache_bits=0;let cache_size=0;
    if wpl_bits(s,1) {
        cache_bits=wpl_bits(s,4);
        if cache_bits<1 || cache_bits>11 {return 0;}
        cache_size=1<<cache_bits;cache=wpl_take(s,cache_size*4);
        if !cache {return 0;}
    }
    let meta=0;let bits=0;let columns=0;let blocks=0;let groups=1;
    if main_image && wpl_bits(s,1) {
        bits=wpl_bits(s,3)+2;columns=wpl_subsample(w,bits);
        let rows=wpl_subsample(h,bits);
        blocks=columns*rows;meta=wpl_take(s,blocks*4);
        if !meta || !wpl_pixels(s,meta,columns,rows,0) {return 0;}
        let i=0;
        while i<blocks {
            let id=(bytes_load32(meta+i*4)>>8)&65535;
            if id>=groups {groups=id+1;}
            i=i+1;
        }
    }
    // Each group requires at least five four-bit singleton trees.
    if groups*20>load64(s+8)-load64(s) {return 0;}
    let tables=wpl_take(s,groups*40);if !tables {return 0;}
    // A sparse 16-bit group index can leave many unused groups. Validate
    // those descriptions too, without retaining their decoded trees.
    if groups>1 {
        let b=0;
        while b<blocks {
            let id=(bytes_load32(meta+b*4)>>8)&65535;
            store64(tables+id*40,1);b=b+1;
        }
    }
    let t=0;let keep=1;
    while t<groups*5 {
        let alphabet=256;
        if t%5==0 {
            alphabet=280+cache_size;keep=groups==1 || load64(tables+t*8);
        }
        else if t%5==4 {alphabet=40;}
        let tree=wpl_tree(s,alphabet,keep);if !tree {return 0;}
        store64(tables+t*8,tree);t=t+1;
    }
    let group=tables;let boundary=0;let index=0;let total=w*h;
    if groups==1 {
        meta=0;
        let g=load64(group);let r=load64(group+8);
        let b=load64(group+16);let a=load64(group+24);
        if (g&r&b&a&1) && g<512 {
            // Four literal singletons consume no bits for any pixel.
            let pixel=((a>>1)<<24)|((r>>1)<<16)|((g>>1)<<8)|(b>>1);
            let pair=pixel|(pixel<<32);
            while index+1<total {store64(dst+index*4,pair);index=index+2;}
            if index<total {bytes_store32(dst+index*4,pixel);}
            return 1;
        }
    }
    while index<total {
        if meta && index>=boundary {
            let y=index/w;let x=index-y*w;
            let block=(y>>bits)*columns+(x>>bits);
            group=tables+((bytes_load32(meta+block*4)>>8)&65535)*40;
            let edge=((x>>bits)+1)<<bits;if edge>w {edge=w;}
            boundary=index+edge-x;
        }
        let start=index;let g=wpl_symbol(s,load64(group));
        if g<256 {
            let r=wpl_symbol(s,load64(group+8));
            let b=wpl_symbol(s,load64(group+16));
            let a=wpl_symbol(s,load64(group+24));
            bytes_store32(dst+index*4,(a<<24)|(r<<16)|(g<<8)|b);
            index=index+1;
        }else if g<280 {
            let length=wpl_prefix(s,g-256);
            let code=wpl_prefix(s,wpl_symbol(s,load64(group+32)));
            let distance=wpl_distance(s+64,w,code);
            if distance>index || length>total-index {return 0;}
            // bytes_copy proceeds forward, including for overlapping runs.
            bytes_copy(dst+index*4,dst+(index-distance)*4,length*4);
            index=index+length;
        }else {
            bytes_store32(dst+index*4,bytes_load32(cache+(g-280)*4));
            index=index+1;
        }
        if load64(s)>load64(s+8) {return 0;}
        if cache {
            while start<index {
                let pixel=bytes_load32(dst+start*4);
                let key=((pixel*0x1e35a7bd)&0xffffffff)>>(32-cache_bits);
                bytes_store32(cache+key*4,pixel);start=start+1;
            }
        }
    }
    return 1;
}

fn wpl_undo_predict(dst,w,h,bits,map) {
    let columns=wpl_subsample(w,bits);let stride=w*4;
    let y=0;let p=dst;
    while y<h {
        let x=0;let left=0xff000000;
        let row=map+(y>>bits)*columns*4;
        while x<w {
            let mode=load8(row+(x>>bits)*4+1);
            if mode>13 {return 0;}
            let pred=left;
            if y {
                let top=bytes_load32(p-stride);
                if !x {pred=top;}
                else {
                    // At the right edge, top-right wraps to this row's
                    // already reconstructed first pixel.
                    pred=wpl_predict(mode,left,top,bytes_load32(p-stride-4),bytes_load32(p-stride+4));
                }
            }
            left=wpl_add(bytes_load32(p),pred);bytes_store32(p,left);
            x=x+1;p=p+4;
        }
        y=y+1;
    }
    return 1;
}

fn wpl_signed(v) {return (v^128)-128;}
fn wpl_undo_color(dst,w,h,bits,map) {
    let columns=wpl_subsample(w,bits);let p=dst;let y=0;
    while y<h {
        let row=map+(y>>bits)*columns*4;let x=0;
        while x<w {
            let m=row+(x>>bits)*4;
            let gr=wpl_signed(load8(m));let gb=wpl_signed(load8(m+1));
            let rb=wpl_signed(load8(m+2));
            let edge=x+(1<<bits);if edge>w {edge=w;}
            while x<edge {
                let g=wpl_signed(load8(p+1));
                let r=(load8(p+2)+((gr*g)>>5))&255;
                store8(p+2,r);
                store8(p,load8(p)+((gb*g)>>5)+((rb*wpl_signed(r))>>5));
                x=x+1;p=p+4;
            }
        }
        y=y+1;
    }
    return 1;
}

fn wpl_undo_palette(dst,w,h,bits,map) {
    let packed=wpl_subsample(w,bits);let step=8>>bits;
    let mask=(1<<step)-1;let y=h;
    // Expanding backwards keeps the as-yet unread packed rows intact.
    while y {
        y=y-1;let x=w;
        while x {
            x=x-1;
            let indices=load8(dst+(y*packed+(x>>bits))*4+1);
            let index=(indices>>((x*step)&7))&mask;
            bytes_store32(dst+(y*w+x)*4,bytes_load32(map+index*4));
        }
    }
    return 1;
}

fn wpl_stream(s,dst,w,h) {
    let seen=0;let stack=s+192;
    while wpl_bits(s,1) {
        let kind=wpl_bits(s,2);
        if seen&(1<<kind) {return 0;}
        seen=seen|(1<<kind);
        store64(stack,kind);store64(stack+8,w);
        if kind<2 {
            let bits=2+wpl_bits(s,3);
            let cols=wpl_subsample(w,bits);let rows=wpl_subsample(h,bits);
            let map=wpl_take(s,cols*rows*4);
            if !map || !wpl_pixels(s,map,cols,rows,0) {return 0;}
            store64(stack+16,bits);store64(stack+24,map);
        }else if kind==3 {
            let count=wpl_bits(s,8)+1;let bits=0;
            if count<=2 {bits=3;}else if count<=4 {bits=2;}else if count<=16 {bits=1;}
            // Indices outside the transmitted palette mean transparent black.
            let map=wpl_take(s,1024);
            if !map || !wpl_pixels(s,map,count,1,0) {return 0;}
            let i=4;
            while i<count*4 {
                bytes_store32(map+i,wpl_add(bytes_load32(map+i-4),bytes_load32(map+i)));
                i=i+4;
            }
            store64(stack+16,bits);store64(stack+24,map);
            w=wpl_subsample(w,bits);
        }
        stack=stack+32;
    }
    if !wpl_pixels(s,dst,w,h,1) {return 0;}
    while stack>s+192 {
        stack=stack-32;
        let kind=load64(stack);w=load64(stack+8);
        let bits=load64(stack+16);let map=load64(stack+24);
        if !kind {
            if !wpl_undo_predict(dst,w,h,bits,map) {return 0;}
        }else if kind==1 {wpl_undo_color(dst,w,h,bits,map);}
        else if kind==2 {
            let p=dst;let end=p+w*h*4;
            while p<end {
                let green=load8(p+1);
                store8(p,load8(p)+green);store8(p+2,load8(p+2)+green);p=p+4;
            }
        }else {wpl_undo_palette(dst,w,h,bits,map);}
    }
    return 1;
}

// Internal result still has the bitstream's BGRA byte order. ALPH needs
// just the green byte and can skip the final channel permutation.
fn wpl_load(c,p,n,w,h) {
    if n<1 || n>67108864 {return im_fail(c,"Invalid WebP lossless size");}
    let out=image_create(c,w,h,0);if !out {return 0;}
    let s=alloc(4096);
    if s<=0 {image_free(out);return im_fail(c,"Cannot allocate WebP decoder");}
    store64(s+8,n*8);store64(s+16,p);wpl_plane(s+64);
    let ok=wpl_stream(s,image_pixels(out),w,h);
    let block=load64(s+24);let exhausted=load64(s+56);
    while block {
        let next=load64(block);
        syscall(11,block,load64(block+8),0,0,0,0);block=next;
    }
    syscall(11,s,4096,0,0,0,0);
    if !ok {
        image_free(out);
        if exhausted {return im_fail(c,"WebP lossless workspace limit");}
        return im_fail(c,"Invalid or truncated WebP lossless stream");
    }
    return out;
}
fn wpl_rgba(image,hint) {
    let p=image_pixels(image);let end=p+load64(image+32);let opaque=255;
    while p<end {
        let pixel=bytes_load32(p);
        opaque=opaque&(pixel>>24);bytes_store32(p,wpl_swap(pixel));p=p+4;
    }
    store64(image+40,hint || opaque!=255);
    return image;
}
