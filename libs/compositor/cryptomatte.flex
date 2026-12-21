// Cryptomatte Object layer. Manifests carry raw MurmurHash3_x86_32 values.
// Only the FLOAT channel uses the spec's exponent fixup.
import "io.flex";
import "../unicode/utf8.flex";

fn comp__crypto_mix(v) {
    v=(v*0xcc9e2d51)&0xffffffff;
    v=(v<<15)|(v>>17);
    return (v*0x1b873593)&0xffffffff;
}

fn comp_crypto_hash(name) {
    let n=comp__len(name,255);
    if n<=0 {return 0;}
    let h=0;let i=0;
    while i+4<=n {
        h=h^comp__crypto_mix(bytes_load32(name+i));
        h=(((h<<13)|(h>>19))*5+0xe6546b64)&0xffffffff;
        i=i+4;
    }
    let tail=0;let shift=0;
    while i<n {
        tail=tail|(load8(name+i)<<shift);
        i=i+1;shift=shift+8;
    }
    h=h^comp__crypto_mix(tail)^n;
    h=((h^(h>>16))*0x85ebca6b)&0xffffffff;
    h=((h^(h>>13))*0xc2b2ae35)&0xffffffff;
    return h^(h>>16);
}

fn comp_crypto_float(hash) {
    let e=(hash>>23)&255;
    if e==0 || e==255 {return hash^0x800000;}
    return hash;
}

fn comp__hex(out,v,digits) {
    let i=digits;
    while i {
        i=i-1;
        store8(out+i,load8("0123456789abcdef"+(v&15)));
        v=v>>4;
    }
    return digits;
}

// A growable index by integer object ID. Store one entry per distinct ID,
// independent of image size and the largest (possibly sparse) ID.
fn comp__bucket(id,cap) {
    let x=(id^((id>>32)*0x85ebca6b))&0xffffffff;
    return (((x^(x>>16))*2654435761)&0xffffffff)>>(32-word_high_bit(cap));
}

fn comp__slot(data,cap,id) {
    let k=comp__bucket(id,cap);
    while load64(data+k*24) && load64(data+k*24)!=id {k=(k+1)&(cap-1);}
    return data+k*24;
}

fn comp__grow(map) {
    let cap=load64(map+8);
    let next=cap*2;
    if !next {next=64;}
    if next>2097152 {return 0;}
    let data=alloc(next*24);
    if data<=0 {return 0;}
    let old=load64(map);let i=0;
    while i<cap {
        let slot=old+i*24;
        if load64(slot) {bytes_copy(comp__slot(data,next,load64(slot)),slot,24);}
        i=i+1;
    }
    comp__release(old,cap*24);
    store64(map,data);store64(map+8,next);
    return 1;
}

fn comp__object_name(map,id,name) {
    if name {return name;}
    let tmp=map+32;
    bytes_copy(tmp,"Object_",7);
    store8(tmp+7+comp__decimal(tmp+7,id),0);
    return tmp;
}

fn comp__register(map,id,name) {
    if !id {return !name;}
    if id<0 {return 0;}
    let slot=comp__slot(load64(map),load64(map+8),id);
    if load64(slot) {return !name;}
    if load64(map+16)*2>=load64(map+8) {
        if !comp__grow(map) {return 0;}
        slot=comp__slot(load64(map),load64(map+8),id);
    }
    let key=comp__object_name(map,id,name);
    let n=comp__len(key,255);
    if n<=0 {return 0;}
    let required=n+14;let i=0;
    while i<n {
        let ch=load8(key+i);
        if ch<32 {required=required+5;}
        else if ch==34 || ch==92 {required=required+1;}
        else if ch>=128 {
            let code=unicode_utf8_read(key,n,i);
            if code<0 {return 0;}
            i=i+(code&7)-1;
        }
        i=i+1;
    }
    if load64(map+24)+required>67108862 {return 0;}
    store64(slot,id);store64(slot+8,comp_crypto_hash(key));store64(slot+16,name);
    store64(map+16,load64(map+16)+1);store64(map+24,load64(map+24)+required);
    return 1;
}

fn comp__crypto_free(map) {
    if map>0 {
        comp__release(load64(map),load64(map+8)*24);
        comp__release(map,72);
    }
    return 0;
}

// Distinct IDs cannot share a JSON key. Generated names are unique by
// construction. Check overrides against each other and against defaults.
fn comp__unique_names(map) {
    let cap=load64(map+8);let names=alloc(cap*8);
    if names<=0 {return 0;}
    let i=0;let ok=1;
    while i<cap && ok {
        let slot=load64(map)+i*24;
        if load64(slot) {
            let hash=load64(slot+8);
            let k=comp__bucket(hash,cap);
            while load64(names+k*8) && ok {
                let other=load64(names+k*8);
                if hash==load64(other+8) && (load64(slot+16) || load64(other+16)) {
                    let a=comp__object_name(map,load64(slot),load64(slot+16));
                    let b=comp__object_name(map,load64(other),load64(other+16));
                    let n=comp__len(a,255);
                    if n==comp__len(b,255) && bytes_common_prefix(a,b,n)==n {ok=0;}
                }
                k=(k+1)&(cap-1);
            }
            store64(names+k*8,slot);
        }
        i=i+1;
    }
    comp__release(names,cap*8);
    return ok;
}

fn comp__crypto_index(n,ids,weights,ids2,weights2,names,count) {
    let map=alloc(72);
    if map<=0 {return 0;}
    if !comp__grow(map) {return comp__crypto_free(map);}
    let i=0;
    while i<count {
        let id=load64(names+i*16);let name=load64(names+i*16+8);
        if !id || name<=0 || !comp__register(map,id,name) {return comp__crypto_free(map);}
        i=i+1;
    }
    i=0;
    while i<n*8 {
        let id=load64(ids+i);
        if id>0xffffffff {store64(map+64,1);}
        if !comp__register(map,id,0) {return comp__crypto_free(map);}
        if weights {
            let a=load64(weights+i);
            if a<0 || a>4096 || (!id && a) {return comp__crypto_free(map);}
            if ids2 {
                let b=load64(weights2+i);let second=load64(ids2+i);
                if b<0 || b>a || a+b>4096 || (!second && b) || (second && id==second) ||
                   !comp__register(map,second,0) {return comp__crypto_free(map);}
            }
        }
        i=i+8;
    }
    if count && !comp__unique_names(map) {return comp__crypto_free(map);}
    return map;
}

fn comp__manifest(map,out) {
    let p=out;store8(p,123);p=p+1;
    let i=0;
    while i<load64(map+8) {
        let slot=load64(map)+i*24;
        if load64(slot) {
            if p>out+1 {store8(p,44);p=p+1;}
            store8(p,34);p=p+1;
            let name=comp__object_name(map,load64(slot),load64(slot+16));
            while load8(name) {
                let ch=load8(name);
                if ch<32 {
                    bytes_copy(p,"\\u00",4);comp__hex(p+4,ch,2);p=p+6;
                }else {
                    if ch==34 || ch==92 {store8(p,92);p=p+1;}
                    store8(p,ch);p=p+1;
                }
                name=name+1;
            }
            store8(p,34);store8(p+1,58);store8(p+2,34);
            comp__hex(p+3,load64(slot+8),8);store8(p+11,34);p=p+12;
        }
        i=i+1;
    }
    store8(p,125);
    return p+1-out;
}
