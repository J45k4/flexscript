// Increasing-Y OpenEXR v2. A sorted channel descriptor drives
// both the header and the row writer. Except for the ID index and metadata,
// storage is bounded by the largest scanline and the h-entry offset table.
import "color.flex";
import "cryptomatte.flex";

global COMP_EXR_NONE=0;
global COMP_EXR_RLE=1;

global COMP_EXR_R=1;
global COMP_EXR_G=2;
global COMP_EXR_B=3;
global COMP_EXR_Q16=4;
global COMP_EXR_NX=5;
global COMP_EXR_NY=6;
global COMP_EXR_NZ=7;
global COMP_EXR_MX=8;
global COMP_EXR_MY=9;
global COMP_EXR_UINT=10;
global COMP_EXR_FLOAT=11;
global COMP_EXR_Q12=12;
global COMP_EXR_ONE=13;
global comp__crypto_id=14;
global comp__coverage=15;
global comp__coverage2=16;
global comp__id_low=17;
global comp__id_high=18;
global comp__point17=19;

// IEEE binary32 of v / 2^fraction, rounded to nearest, ties to even.
// The supported fixed-point scales never require a subnormal or infinity.
fn comp__float(v,fraction) {
    if !v {return 0;}
    let sign=0;
    if v<0 {sign=0x80000000;v=-v;}
    let exponent=word_high_bit(v);
    let significand=0;
    if exponent<=23 {
        significand=v<<(23-exponent);
    }else {
        let shift=exponent-23;
        significand=(v>>shift)&0xffffff;
        let remainder=v&((1<<shift)-1);
        let half=1<<(shift-1);
        if remainder>half || (remainder==half && (significand&1)) {significand=significand+1;}
    }
    return sign|(((exponent+126-fraction)<<23)+significand);
}

// The header holds w, h, space, channel count, two pairs of ID/coverage planes,
// name table/count, optional deep offsets and sample count, compression,
// packed window origin, then up to 64 descriptors.
// Descriptors own a 31-byte name plus NUL and borrow their source planes.
fn comp_exr_create(w,h,space) {
    if !comp__size(w,h) || space<0 || space>1 {return 0;}
    let e=alloc(112+64*48);
    if e<=0 {return 0;}
    store64(e,w);store64(e+8,h);store64(e+16,space);
    store64(e+88,w*h);
    return e;
}

fn comp_exr_free(e) {return comp__release(e,112+64*48);}

fn comp_exr_origin(e,x,y) {
    if !e || x< -2147483648 || y< -2147483648 ||
       x>2147483648-load64(e) || y>2147483648-load64(e+8) {return 0;}
    store64(e+104,(x&4294967295)|(y<<32));return 1;
}

fn comp__exr_clone(e) {
    if e<=0 {return 0;}
    let copy=comp_exr_create(load64(e),load64(e+8),load64(e+16));
    if copy {bytes_copy(copy,e,112+load64(e+24)*48);}
    return copy;
}

// A duplicate channel or an exhausted descriptor can fail partway through
// a pass group. Publish the channel list and the matching metadata together.
fn comp__exr_commit(e,copy,ok) {
    if ok {bytes_copy(e,copy,112+load64(copy+24)*48);}
    comp_exr_free(copy);
    return ok;
}

fn comp_exr_compression(e,mode) {
    if e<=0 || (mode!=COMP_EXR_NONE && mode!=COMP_EXR_RLE) || load64(e+80) {return 0;}
    store64(e+96,mode);
    return 1;
}

fn comp__compare(a,b) {
    let i=0;
    while load8(a+i) && load8(a+i)==load8(b+i) {i=i+1;}
    return load8(a+i)-load8(b+i);
}

fn comp__channel(e,name,data,kind) {
    let len=comp__len(name,31);
    if e<=0 || len<=0 || load64(e+24)>=64 {return 0;}
    let count=load64(e+24);let p=e+112;
    let end=p+count*48;
    while p<end && comp__compare(p,name)<0 {p=p+48;}
    if p<end && !comp__compare(p,name) {return 0;}
    while end>p {bytes_copy(end,end-48,48);end=end-48;}
    bytes_copy(p,name,len+1);
    store64(p+32,data);store64(p+40,kind);store64(e+24,count+1);
    return 1;
}

fn comp_exr_add(e,name,data,kind) {
    if kind<1 || kind>13 || (kind!=COMP_EXR_ONE && data<=0) {return 0;}
    return comp__channel(e,name,data,kind);
}

// Supply [id, UTF-8 name pointer] pairs to override Object_<decimal id>.
// The table and its strings must remain readable until the last write.
fn comp_exr_names(e,table,count) {
    if e<=0 || count<0 || count>1048576 || (count && table<=0) {return 0;}
    store64(e+64,table);store64(e+72,count);
    return 1;
}

// Q12 coverage, descending rank. With no weights, one ID covers the
// complete pixel. ID zero is unassigned and always has zero coverage.
fn comp__add_objects(e,ids,weights,ids2,weights2) {
    if e<=0 || load64(e+32) || ids<=0 || weights<0 || ids2<0 || weights2<0 ||
       (!ids2 && weights2) || (ids2 && (!weights || !weights2)) {return 0;}
    if !comp__channel(e,"ObjectID",ids,comp__id_low) ||
       !comp__channel(e,"CryptoObject00.R",ids,comp__crypto_id) ||
       !comp__channel(e,"CryptoObject00.G",ids,comp__coverage) ||
       !comp__channel(e,"CryptoObject00.B",ids2,comp__crypto_id) ||
       !comp__channel(e,"CryptoObject00.A",ids2,comp__coverage2) {return 0;}
    store64(e+32,ids);store64(e+40,weights);store64(e+48,ids2);store64(e+56,weights2);
    return 1;
}

fn comp_exr_objects(e,ids,weights,ids2,weights2) {
    let copy=comp__exr_clone(e);
    if !copy {return 0;}
    return comp__exr_commit(e,copy,comp__add_objects(copy,ids,weights,ids2,weights2));
}

fn comp__add_passes(e,beauty,depth,normals,albedo,ids,motion) {
    if !comp_exr_add(e,"R",beauty,COMP_EXR_R) || !comp_exr_add(e,"G",beauty,COMP_EXR_G) ||
       !comp_exr_add(e,"B",beauty,COMP_EXR_B) || !comp_exr_add(e,"A",0,COMP_EXR_ONE) {return 0;}
    if depth && !comp_exr_add(e,"Z",depth,COMP_EXR_Q16) {return 0;}
    if normals && (!comp_exr_add(e,"N.X",normals,COMP_EXR_NX) ||
                   !comp_exr_add(e,"N.Y",normals,COMP_EXR_NY) ||
                   !comp_exr_add(e,"N.Z",normals,COMP_EXR_NZ)) {return 0;}
    if albedo && (!comp_exr_add(e,"Albedo.R",albedo,COMP_EXR_R) ||
                  !comp_exr_add(e,"Albedo.G",albedo,COMP_EXR_G) ||
                  !comp_exr_add(e,"Albedo.B",albedo,COMP_EXR_B)) {return 0;}
    if ids && !comp__add_objects(e,ids,0,0,0) {return 0;}
    if motion && (!comp_exr_add(e,"Motion.X",motion,COMP_EXR_MX) ||
                  !comp_exr_add(e,"Motion.Y",motion,COMP_EXR_MY)) {return 0;}
    return 1;
}

fn comp_exr_passes(e,beauty,depth,normals,albedo,ids,motion) {
    let copy=comp__exr_clone(e);
    if !copy {return 0;}
    return comp__exr_commit(e,copy,comp__add_passes(copy,beauty,depth,normals,albedo,ids,motion));
}

fn comp__attr(p,name,kind,size) {
    let n=comp__len(name,31)+1;bytes_copy(p,name,n);p=p+n;
    n=comp__len(kind,31)+1;bytes_copy(p,kind,n);p=p+n;
    bytes_store32(p,size);
    return p+4;
}

fn comp__str_attr(p,name,text) {
    let n=comp__len(text,255);
    let d=comp__attr(p,name,"string",n);
    bytes_copy(d,text,n);
    return d+n;
}

fn comp__int_attr(p,name,kind,value) {
    let d=comp__attr(p,name,kind,4);bytes_store32(d,value);
    return d+4;
}

fn comp__window(p,name,w,h,origin) {
    let d=comp__attr(p,name,"box2i",16);
    store64(d,origin);bytes_store32(d+8,origin+w-1);bytes_store32(d+12,(origin>>32)+h-1);
    return d+16;
}

fn comp__primaries(p,space) {
    let d=comp__attr(p,"chromaticities","chromaticities",32);
    if space==COMP_ACESCG {
        // AP1 red, green, blue and D60 white as xy binary32 pairs.
        store64(d,0x3e9604193f36872b);store64(d+8,0x3f547ae13e28f5c3);
        store64(d+16,0x3d3439583e03126f);store64(d+24,0x3eace3153ea4b33e);
        return comp__str_attr(d+32,"colorInteropID","lin_ap1_scene");
    }
    store64(d,0x3ea8f5c33f23d70a);store64(d+8,0x3f19999a3e99999a);
    store64(d+16,0x3d75c28f3e19999a);store64(d+24,0x3ea872b03ea01a37);
    return comp__str_attr(d+32,"colorInteropID","lin_rec709_scene");
}

fn comp__header(e,map,p) {
    let w=load64(e);let h=load64(e+8);let deep=load64(e+80);
    bytes_store32(p,20000630);
    let version=2;if deep {version=0x802;}
    bytes_store32(p+4,version);
    let list=comp__attr(p+8,"channels","chlist",0);
    p=list;let i=0;
    while i<load64(e+24) {
        let ch=e+112+i*48;
        let n=comp__len(ch,31)+1;bytes_copy(p,ch,n);p=p+n;
        let kind=load64(ch+40);
        let type=2;
        if kind==COMP_EXR_UINT || kind==comp__id_low || kind==comp__id_high {type=0;}
        store64(p,type);bytes_store32(p+8,1);bytes_store32(p+12,1);
        p=p+16;i=i+1;
    }
    store8(p,0);p=p+1;bytes_store32(list-4,p-list);
    p=comp__attr(p,"compression","compression",1);store8(p,load64(e+96));p=p+1;
    p=comp__window(p,"dataWindow",w,h,load64(e+104));
    p=comp__window(p,"displayWindow",w,h,load64(e+104));
    p=comp__attr(p,"lineOrder","lineOrder",1);store8(p,0);p=p+1;
    p=comp__int_attr(p,"pixelAspectRatio","float",0x3f800000);
    p=comp__attr(p,"screenWindowCenter","v2f",8);store64(p,0);p=p+8;
    p=comp__int_attr(p,"screenWindowWidth","float",0x3f800000);
    p=comp__primaries(p,load64(e+16));
    if deep {
        p=comp__int_attr(p,"chunkCount","int",h);
        p=comp__str_attr(p,"type","deepscanline");
        p=comp__int_attr(p,"version","int",1);
    }
    if map {
        // "3ae39a5" = the first seven hex digits of hash("CryptoObject").
        p=comp__str_attr(p,"cryptomatte/3ae39a5/name","CryptoObject");
        p=comp__str_attr(p,"cryptomatte/3ae39a5/hash","MurmurHash3_32");
        p=comp__str_attr(p,"cryptomatte/3ae39a5/conversion","uint32_to_float32");
        p=comp__attr(p,"cryptomatte/3ae39a5/manifest","string",0);
        let size=comp__manifest(map,p);bytes_store32(p-4,size);p=p+size;
    }
    store8(p,0);
    return p+1;
}

fn comp__encode(e,ch,map,first,count,out) {
    let kind=load64(ch+40);let src=load64(ch+32);
    if kind==COMP_EXR_ONE {
        let j=0;
        while j<count {bytes_store32(out+j*4,0x3f800000);j=j+1;}
        return 1;
    }
    if !src {bytes_fill(out,0,count*4);return 1;}
    let weights=load64(e+40);
    if kind==comp__coverage2 {weights=load64(e+56);}
    let i=first;
    while i<first+count {
        let v=load64(src+i*8);
        let bits=0;
        if kind<=3 {bits=comp__float((v>>((kind-1)*16))&65535,12);}
        else if kind==COMP_EXR_Q16 {bits=comp__float(v,16);}
        else if kind<=7 {bits=comp__float(comp__signed16(v>>((kind-5)*16)),14);}
        else if kind==COMP_EXR_MX {bits=comp__float(comp_motion_x(v),16);}
        else if kind==COMP_EXR_MY {bits=comp__float(comp_motion_y(v),16);}
        else if kind==COMP_EXR_UINT {
            if v<0 || v>0xffffffff {return 0;}
            bits=v;
        }
        else if kind==COMP_EXR_FLOAT {bits=v;}
        else if kind==COMP_EXR_Q12 {bits=comp__float(v,12);}
        else if kind>=comp__point17 && kind<comp__point17+3 {bits=comp__float((v>>((kind-comp__point17)*17))&131071,12);}
        else if kind==comp__id_low {bits=v&0xffffffff;}
        else if kind==comp__id_high {bits=v>>32;}
        else if kind==comp__crypto_id {
            if v {
                let slot=comp__slot(load64(map),load64(map+8),v);
                bits=comp_crypto_float(load64(slot+8));
            }
        }else if v {
            if weights {bits=comp__float(load64(weights+i*8),12);}
            else {bits=0x3f800000;}
        }
        bytes_store32(out,bits);out=out+4;i=i+1;
    }
    return 1;
}

// OpenEXR RLE first places even bytes before odd bytes, then differences
// consecutive bytes with a bias of 128. Encode runs of at least three. Stop
// as soon as the raw row is cheaper, the required fallback for such chunks.
fn comp__predict(src,n,delta) {
    let parity=0;let previous=128;let j=0;
    while parity<2 {
        let i=parity;
        while i<n {
            let v=load8(src+i);
            store8(delta+j,v-previous+128);
            previous=v;j=j+1;i=i+2;
        }
        parity=parity+1;
    }
    return 1;
}
fn comp__rle(src,n,delta,packed) {
    comp__predict(src,n,delta);
    let i=0;let used=0;
    while i<n {
        let start=i;let byte=load8(delta+i);
        if i+2<n && load8(delta+i+1)==byte && load8(delta+i+2)==byte {
            if used+2>=n {return 0;}
            i=i+3;
            while i<n && i-start<127 && load8(delta+i)==byte {i=i+1;}
            store8(packed+used,i-start-1);store8(packed+used+1,byte);
            used=used+2;
        }else {
            i=i+1;
            while i<n && i-start<127 && (i+2>=n || load8(delta+i)!=load8(delta+i+1) ||
                                          load8(delta+i)!=load8(delta+i+2)) {i=i+1;}
            if used+1+i-start>=n {return 0;}
            store8(packed+used,start-i);bytes_copy(packed+used+1,delta+start,i-start);
            used=used+1+i-start;
        }
    }
    return used;
}

fn comp__row(e,map,fd,y,row,capacity) {
    let w=load64(e);let deep=load64(e+80);let channels=load64(e+24);
    let first=y*w;let n=w;
    bytes_store32(row,y+(load64(e+104)>>32));
    let out=row+8;
    if deep {
        let offsets=deep+first*8;
        first=load64(offsets);n=load64(offsets+w*8)-first;
        store64(row+4,w*4);store64(row+12,n*channels*4);store64(row+20,n*channels*4);
        out=row+28;let x=0;
        while x<w {
            bytes_store32(out,load64(offsets+x*8+8)-first);
            x=x+1;out=out+4;
        }
    }else {bytes_store32(row+4,n*channels*4);}
    let i=0;
    while i<channels {
        if !comp__encode(e,e+112+i*48,map,first,n,out) {return 0;}
        out=out+n*4;i=i+1;
    }
    let size=out-row;
    if load64(e+96)==COMP_EXR_RLE {
        let packed=row+2*capacity;
        let nbytes=comp__rle(row+8,size-8,row+capacity,packed+8);
        if nbytes {
            row=packed;size=nbytes+8;
            bytes_store32(row,y+(load64(e+104)>>32));bytes_store32(row+4,nbytes);
        }
    }
    if !comp__write(fd,row,size) {return 0;}
    return size;
}

fn comp__export(e,path,map) {
    let w=load64(e);let h=load64(e+8);let deep=load64(e+80);
    // 64 chlist entries of at most 48 bytes, fixed metadata and offsets.
    let bytes=4096+8192+h*8;
    if map {bytes=bytes+load64(map+24)+2;}
    let tmp=alloc(bytes);
    if tmp<=0 {return 0;}
    let header=tmp+4096;let offsets=comp__header(e,map,header);
    let pos=offsets-header+h*8;
    let largest=0;let y=0;
    while y<h {
        store64(offsets+y*8,pos);
        let size=8+w*load64(e+24)*4;
        if deep {
            let start=deep+y*w*8;
            size=28+w*4+(load64(start+w*8)-load64(start))*load64(e+24)*4;
        }
        if size>largest {largest=size;}
        pos=pos+size;y=y+1;
    }
    if largest>268435456 {return comp__release(tmp,bytes);}
    let workspace=largest;
    if load64(e+96)==COMP_EXR_RLE {workspace=largest*3;}
    let row=alloc(workspace);
    if row<=0 {return comp__release(tmp,bytes);}
    let ok=0;
    let fd=comp__begin(path,tmp);
    if fd>=0 {
        ok=comp__write(fd,header,offsets-header+h*8);
        y=0;pos=offsets-header+h*8;
        while ok && y<h {
            let size=comp__row(e,map,fd,y,row,largest);
            if !size {ok=0;}
            store64(offsets+y*8,pos);
            pos=pos+size;y=y+1;
        }
        if ok && load64(e+96)==COMP_EXR_RLE {
            // Patch variable-sized row offsets before publishing the file.
            let table=offsets-header;
            ok=syscall(8,fd,table,0,0,0,0)==table && comp__write(fd,offsets,h*8);
        }
        ok=comp__finish(path,tmp,fd,ok);
    }
    comp__release(row,workspace);comp__release(tmp,bytes);
    return ok;
}

fn comp_exr_write(e,path) {
    if e<=0 || path<=0 || !load64(e+24) {return 0;}
    let map=0;
    if load64(e+32) {
        map=comp__crypto_index(load64(e+88),load64(e+32),load64(e+40),load64(e+48),
                               load64(e+56),load64(e+64),load64(e+72));
        if !map {return 0;}
    }
    let ok=0;
    if map && load64(map+64) {
        // OpenEXR UINT is 32 bits. Preserve large host IDs in a companion
        // channel without changing the caller's reusable descriptor.
        let copy=comp__exr_clone(e);
        if copy {
            ok=comp__channel(copy,"ObjectIDHigh",load64(e+32),comp__id_high) && comp__export(copy,path,map);
            comp_exr_free(copy);
        }
    }else {ok=comp__export(e,path,map);}
    comp__crypto_free(map);
    return ok;
}

fn comp_exr(path,w,h,beauty,depth,normals,albedo,ids,motion) {
    let e=comp_exr_create(w,h,COMP_REC709);
    if !e {return 0;}
    let ok=comp__add_passes(e,beauty,depth,normals,albedo,ids,motion) && comp_exr_write(e,path);
    comp_exr_free(e);
    return ok;
}
