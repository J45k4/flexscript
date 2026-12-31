// The Wasm allocator grows monotonically. Keep a sorted, coalescing list
// for temporary geometry, render surfaces and closed engines. Every block
// returned by this adapter has the same zero-fill guarantee as alloc().
global en_web_free=0;
fn en_alloc(bytes) {
    if bytes<1 || bytes>1073741800 {return 0;}
    bytes=(bytes+7)&-8;
    let prev=0;let p=en_web_free;
    while p && load64(p)<bytes {prev=p;p=load64(p+8);}
    if !p {
        p=alloc(bytes+16);if p<=0 {return 0;}
        store64(p,bytes);return p+16;
    }
    let next=load64(p+8);let size=load64(p);
    if size>=bytes+24 {
        let rest=p+bytes+16;store64(rest,size-bytes-16);store64(rest+8,next);
        next=rest;store64(p,bytes);
    }
    if prev {store64(prev+8,next);}else {en_web_free=next;}
    let i=0;while i<bytes {store64(p+16+i,0);i=i+8;}
    return p+16;
}
fn en_release(data,bytes) {
    if !data || !bytes {return 0;}
    let p=data-16;let prev=0;let next=en_web_free;
    while next && next<p {prev=next;next=load64(next+8);}
    if p+16+load64(p)==next {
        store64(p,load64(p)+16+load64(next));next=load64(next+8);
    }
    if prev && prev+16+load64(prev)==p {
        store64(prev,load64(prev)+16+load64(p));store64(prev+8,next);return 1;
    }
    store64(p+8,next);
    if prev {store64(prev+8,p);}else {en_web_free=p;}
    return 1;
}
