// Private in-place glTF JSON reader. The shared UI JSON tree would copy large
// data URIs into the UI arena and imposes a hard response limit. Use a local
// arena, validate the entire length (including GLB padding), and index arrays.
import "input.flex";

// Node: kind (object,array,string,number,bool,null), key, payload, count, next.
fn aj_kind(n) {if !n {return 0;}return load64(n);}
fn aj_count(n) {if aj_kind(n)!=2 {return 0;}return load64(n+24);}
fn aj_at(n,i) {if i<0 || i>=aj_count(n) {return 0;}return load64(load64(n+16)+8*i);}
fn aj_get(n,key) {
    if aj_kind(n)!=1 {return 0;}
    let c=load64(n+16);while c {if ax_same(key,load64(c+8)) {return c;}c=load64(c+32);}
    return 0;
}
fn aj_text(n) {if aj_kind(n)!=3 {return 0;}return load64(n+16);}
fn aj_string(n,key) {return aj_text(aj_get(n,key));}
fn aj_flag(n,key) {
    let v=aj_get(n,key);if !v {return 0;}if aj_kind(v)!=5 {return -1;}return load64(v+16);
}
fn aj_num(n,otherwise) {if !n {return otherwise;}if aj_kind(n)!=4 {return f64_nan();}return load64(n+16);}
fn aj_index(n) {
    // All supported counts, offsets and indices fit in signed 32 bits.
    if aj_kind(n)!=4 {return -2;}
    let v=load64(n+16);let i=f64_to_i64_trunc(v);
    if i<0 || i>2147483647 || !f64_eq(v,f64_from_i64(i)) {return -2;}return i;
}
fn aj_int(n,key,otherwise) {let v=aj_get(n,key);if !v {return otherwise;}return aj_index(v);}
fn aj_vec(n,key,dst,size) {
    let p=aj_get(n,key);if !p {return 1;}if aj_count(p)!=size {return 0;}
    let i=0;while i<size {
        let v=aj_at(p,i);if aj_kind(v)!=4 {return 0;}store64(dst+8*i,load64(v+16));i=i+1;
    }
    return 1;
}
fn aj_space(c) {return c==32 || c==9 || c==10 || c==13;}
fn aj_skip(ctx) {
    let p=load64(ctx+8);let end=load64(ctx+16);
    while p<end && aj_space(load8(p)) {p=p+1;}
    store64(ctx+8,p);return p;
}
fn aj_code(p,end) {
    if p+4>end {return -1;}
    let i=0;let cp=0;while i<4 {
        let v=ax_hex(load8(p+i));if v<0 {return -1;}cp=(cp<<4)+v;i=i+1;
    }
    return cp;
}
fn aj_encode(dst,cp) {
    if cp<128 {store8(dst,cp);return dst+1;}
    if cp<2048 {store8(dst,192|(cp>>6));store8(dst+1,128|(cp&63));return dst+2;}
    if cp<65536 {store8(dst,224|(cp>>12));}else {
        store8(dst,240|(cp>>18));store8(dst+1,128|((cp>>12)&63));dst=dst+1;
    }
    store8(dst+1,128|((cp>>6)&63));store8(dst+2,128|(cp&63));return dst+3;
}
fn aj_quoted(ctx) {
    let p=load64(ctx+8);let end=load64(ctx+16);if p>=end || load8(p)!=34 {return 0;}
    let start=p+1;p=start;let dst=p;
    while p<end {
        let c=load8(p);p=p+1;
        if c==34 {store8(dst,0);store64(ctx+8,p);return start;}
        if c<32 {return 0;}
        if c==92 {
            if p==end {return 0;}c=load8(p);p=p+1;
            if c==117 {
                let cp=aj_code(p,end);if cp<=0 {return 0;}p=p+4;
                if cp>=55296 && cp<=56319 {
                    if p+6>end || load8(p)!=92 || load8(p+1)!=117 {return 0;}
                    let lo=aj_code(p+2,end);if lo<56320 || lo>57343 {return 0;}
                    cp=65536+1024*(cp-55296)+lo-56320;p=p+6;
                }else if cp>=56320 && cp<=57343 {return 0;}
                dst=aj_encode(dst,cp);c=-1;
            }else if c==98 {c=8;}else if c==102 {c=12;}else if c==110 {c=10;}
            else if c==114 {c=13;}else if c==116 {c=9;}
            else if c!=47 && c!=92 && c!=34 {return 0;}
        }
        if c>=0 {store8(dst,c);dst=dst+1;}
    }
    return 0;
}
fn aj_container(ctx,node,depth,object) {
    let close=93;store64(node,2);if object {close=125;store64(node,1);}
    let end=load64(ctx+16);let p=aj_skip(ctx);if p>=end {return 0;}
    if load8(p)==close {store64(ctx+8,p+1);return node;}
    let tail=0;let count=0;let done=0;
    while !done {
        let key=0;
        if object {
            key=aj_quoted(ctx);if !key || count>=256 || aj_get(node,key) {return 0;}
            p=aj_skip(ctx);if p>=end || load8(p)!=58 {return 0;}
            store64(ctx+8,p+1);
        }
        let item=aj_value(ctx,depth+1);if !item {return 0;}store64(item+8,key);
        if tail {store64(tail+32,item);}else {store64(node+16,item);}
        tail=item;count=count+1;
        p=aj_skip(ctx);if p>=end {return 0;}
        let c=load8(p);store64(ctx+8,p+1);
        if c==close {done=1;}else if c==44 {aj_skip(ctx);}else {return 0;}
    }
    store64(node+24,count);
    if !object {
        let arr=ax_take(load64(ctx),count*8);if !arr {return 0;}
        let q=load64(node+16);let i=0;
        while q {store64(arr+i*8,q);i=i+1;q=load64(q+32);}
        store64(node+16,arr);
    }
    return node;
}
fn aj_value(ctx,depth) {
    let p=aj_skip(ctx);let end=load64(ctx+16);
    if p>=end || depth>64 || load64(ctx+24)>=1048576 {return 0;}
    store64(ctx+24,load64(ctx+24)+1);
    let node=ax_take(load64(ctx),40);if !node {return 0;}
    let c=load8(p);
    if c==123 || c==91 {store64(ctx+8,p+1);return aj_container(ctx,node,depth,c==123);}
    if c==34 {
        let s=aj_quoted(ctx);if !s {return 0;}store64(node,3);store64(node+16,s);return node;
    }
    if c==110 || c==116 || c==102 {
        let s="null";store64(node,6);
        if c==116 {s="true";store64(node,5);store64(node+16,1);}
        if c==102 {s="false";store64(node,5);}
        let n=ax_len(s);if p+n>end || !ax_starts(p,s) {return 0;}
        store64(ctx+8,p+n);return node;
    }
    let start=p;
    while p<end && !aj_space(load8(p)) && load8(p)!=44 && load8(p)!=93 && load8(p)!=125 {p=p+1;}
    let number=ax_decimal(start,p,1);if !f64_is_finite(number) {return 0;}
    store64(node,4);store64(node+16,number);store64(ctx+8,p);return node;
}
fn aj_parse(pool,s,size) {
    if size<2 || !ax_text(s,size) {return ax_error(pool,"Invalid JSON text");}
    if size>=3 && load8(s)==239 && load8(s+1)==187 && load8(s+2)==191 {s=s+3;size=size-3;}
    let ctx=ax_take(pool,32);if !ctx {return 0;}
    ax_xyz(ctx,pool,s,s+size);let root=aj_value(ctx,0);
    if aj_kind(root)!=1 || aj_skip(ctx)!=s+size {return ax_error(pool,"Malformed glTF JSON");}
    return root;
}
