// Wavefront text and MTL records. Material IDs are stable in declaration or
// first-use order. A usemtl without an MTL still gets a named neutral material.
import "material.flex";

fn ao_space(c) {return c==32 || c==9 || c==11 || c==12;}
fn ao_skip(p) {while ao_space(load8(p)) {p=p+1;}return p;}
fn ao_end(p) {while load8(p) && !ao_space(load8(p)) {p=p+1;}return p;}
fn ao_words(p) {
    let count=0;p=ao_skip(p);
    while load8(p) {count=count+1;p=ao_skip(ao_end(p));}return count;
}
fn ao_number(p) {return ax_decimal(p,ao_end(p),0);}
fn ao_integer(p,end) {
    if p>=end {return 0;}
    let neg=load8(p)==45;if neg || load8(p)==43 {p=p+1;}
    let n=0;while p<end {
        let c=load8(p);if !ax_digit(c) || n>214748364 {return 0;}
        n=n*10+c-48;p=p+1;
    }
    if neg {return -n;}return n;
}
fn ao_prepare(file) {
    let p=load64(file);let n=load64(file+8);if !ax_text(p,n) {return 0;}
    if n>=3 && load8(p)==239 && load8(p+1)==187 && load8(p+2)==191 {
        store8(p,32);store8(p+1,32);store8(p+2,32);
    }
    let i=0;let comment=0;
    while i<n {
        let c=load8(p+i);
        if c==35 {comment=1;}
        if c==13 || c==10 {
            if !comment && i && load8(p+i-1)==92 {
                store8(p+i-1,32);store8(p+i,32);
                if c==13 && i+1<n && load8(p+i+1)==10 {i=i+1;store8(p+i,32);}
            }else {store8(p+i,0);}
            comment=0;
        }else if comment {store8(p+i,32);}
        i=i+1;
    }
    return 1;
}
fn ao_hash(s) {
    let h=5381;while load8(s) {h=h*33+load8(s);s=s+1;}return h&8191;
}
fn ao_lookup(c,name,create) {
    let bucket=load64(c+88)+8*ao_hash(name);let entry=load64(bucket);
    while entry {if ax_same(load64(entry),name) {return entry;}entry=load64(entry+16);}
    if !create || load64(c+80)>=65536 || ax_len(name)>4095 {return 0;}
    let pool=load64(c);entry=ax_take(pool,200);if !entry {return 0;}
    let copy=ax_string(pool,name);if !copy {return 0;}
    let id=load64(c+80)+1;store64(c+80,id);ax_xyz(entry,copy,id,load64(bucket));store64(bucket,entry);
    store64(entry+24,load64(c+96));store64(c+96,entry);ax_default(entry+40,0);return entry;
}
fn ao_color(m,p,light) {
    if ao_words(p)!=3 {return 0;}
    let k=0;let peak=0;while k<24 {
        let v=ax_q12(ao_number(p));if v<0 || v>1073741824 {return 0;}
        if light {store64(m+56+k,v);peak=ax_max(peak,v);}else {store64(m+k,ax_min(v,4096));}
        k=k+8;p=ao_skip(ao_end(p));
    }
    if light {store64(m+40,peak);}return 1;
}
fn ao_map_name(pool,lib,filename) {
    // MTL texture paths are relative to the MTL itself. Neither component
    // may introduce an absolute path, even if lib is in a subdirectory.
    if !load8(filename) || load8(filename)==47 || load8(filename)==45 {return 0;}
    let n=ax_len(lib);while n && load8(lib+n-1)!=47 {n=n-1;}
    let m=ax_len(filename);if n+m>4095 {return 0;}
    let out=ax_take(pool,n+m+1);if !out {return 0;}
    ax_copy(out,lib,n);ax_copy(out+n,filename,m);return out;
}
fn ao_mtl_field(c,lib,m,key,args) {
    if ax_same(key,"Kd") {return ao_color(m,args,0);}
    if ax_same(key,"Ke") {return ao_color(m,args,1);}
    if ax_same(key,"map_Kd") || ax_same(key,"map_Ke") || ax_same(key,"norm") {
        let slot=0;if ax_same(key,"map_Ke") {slot=4;}if ax_same(key,"norm") {slot=2;}
        let file=ao_map_name(load64(c),lib,args);if !file {return 0;}store64(m+112+slot*8,file);return 1;
    }
    if ax_same(key,"Ns") {
        let v=ao_number(args);if !f64_is_finite(v) || f64_lt(v,0) {return 0;}
        let two=0x4000000000000000;
        store64(m+32,ax_q12(f64_sqrt(f64_div(two,f64_add(v,two)))));return 1;
    }
    if ax_same(key,"Pr") || ax_same(key,"Pm") || ax_same(key,"d") || ax_same(key,"Tr") {
        let v=ax_q12(ao_number(args));if v<0 || v>4096 {return 0;}
        if ax_same(key,"Pr") {store64(m+32,v);}else if ax_same(key,"Pm") {store64(m+24,v);}
        else {
            if ax_same(key,"Tr") {v=4096-v;}
            store64(m+48,v);store64(m+80,2*(v<4096));
        }
    }
    return 1;
}
fn ao_mtl(c,name) {
    let file=ax_relative(load64(c),load64(c+8),name,0);if !file || !ao_prepare(file) {return 0;}
    let p=load64(file);let end=p+load64(file+8);let current=0;
    while p<end {
        let next=p+ax_len(p)+1;let q=next-1;
        while q>p && ao_space(load8(q-1)) {q=q-1;store8(q,0);}
        let key=ao_skip(p);let split=ao_end(key);let args=ao_skip(split);store8(split,0);
        if ax_same(key,"newmtl") {
            if !load8(args) {return 0;}
            let entry=ao_lookup(c,args,1);if !entry || load64(entry+32) {return 0;}
            store64(entry+32,1);current=entry+40;
        }else if current && !ao_mtl_field(c,name,current,key,args) {return 0;}
        p=next;
    }
    return 1;
}
fn ao_libraries(c,p) {
    if !load8(p) {return 0;}
    while load8(p) {
        let end=ao_end(p);let next=ao_skip(end);store8(end,0);
        if !ao_mtl(c,p) {return 0;}p=next;
    }
    return 1;
}
fn ao_materials(c,a) {
    let pool=load64(a+64);let item=load64(c+96);
    while item {
        let m=asset_material(a,load64(item+8));ax_copy(m,item+40,160);
        let name=ax_string(pool,load64(item));if !name {return 0;}store64(m+104,name);
        let k=0;
        while k<5 {
            let path=load64(m+112+8*k);
            if path {
                let file=ax_relative(load64(c),load64(c+8),path,0);if !file {return 0;}
                let image=ax_image(pool,load64(file),load64(file+8),0,path);if !image {return 0;}
                let t=ax_binding(pool,image);if !t {return 0;}
                // Preserve original OBJ vt values and flip V in its sampler.
                store64(t+56,65536);store64(t+72,-65536);store64(m+112+8*k,t);
            }
            k=k+1;
        }
        item=load64(item+24);
    }
    return 1;
}
