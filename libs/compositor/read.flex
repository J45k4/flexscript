// Read a single-part scanline OpenEXR on Linux. Keep file bytes mapped and
// decode one chunk at a time. Deep rows keep cumulative point offsets, not
// expanded channel planes. Caller owns the returned reader and output planes.
import "deep.flex";
import "../../lib/gpu.flex";
import "../../lib/ffi.flex";

fn comp_width(r) {return load64(r);}
fn comp_height(r) {return load64(r+8);}
fn comp_space(r) {return load64(r+16);}
fn comp_is_deep(r) {return load64(r+24);}
fn comp_channels(r) {return load64(r+48);}
fn comp_offsets(r) {return load64(r+80);}
fn comp_samples(r) {return load64(r+88);}
fn comp_origin_x(r) {return load64(r+176);}
fn comp_origin_y(r) {return load64(r+112);}
fn comp_line_order(r) {return load64(r+192+64*32);}
fn comp_channel_name(r,i) {
    if !r || i<0 || i>=comp_channels(r) {return 0;}
    return load64(r+192+32*i);
}
fn comp__find(r,name) {
    if !r || !name {return 0;}
    let i=0;
    while i<comp_channels(r) {
        let c=r+192+32*i;
        if !comp__compare(name,load64(c)) {return c;}i=i+1;
    }
    return 0;
}
fn comp_channel_type(r,name) {
    let c=comp__find(r,name);if !c {return -1;}return load64(c+8);
}
fn comp_read_close(r) {
    if !r {return 0;}
    comp__release(load64(r+32),load64(r+40));
    comp__release(comp_offsets(r),(comp_width(r)*comp_height(r)+1)*8);
    comp__release(load64(r+96),load64(r+104)*2);
    if load64(r+144) {ffi_close(load64(r+144));}
    return comp__release(r,200+64*32);
}
fn comp__string_end(p,end) {
    let start=p;
    while p<end && p-start<=255 {
        if !load8(p) {return p+1;}
        p=p+1;
    }
    return 0;
}
fn comp__channels(r,p,end) {
    let n=0;let stride=0;
    while p<end && load8(p) {
        let desc=comp__string_end(p,end);
        if !desc || desc+16>end || n>=64 || comp__find(r,p) {return 0;}
        let kind=bytes_load32(desc);
        if kind>2 || bytes_load32(desc+8)!=1 || bytes_load32(desc+12)!=1 {return 0;}
        let c=r+192+32*n;let bytes=4;if kind==1 {bytes=2;}
        store64(c,p);store64(c+8,kind);store64(c+16,stride);store64(c+24,bytes);
        stride=stride+bytes;p=desc+16;n=n+1;store64(r+48,n);
    }
    store64(r+56,stride);return n && p+1==end;
}
fn comp__s32(p) {return (bytes_load32(p)<<32)>>32;}
fn comp__read_header(r) {
    let base=load64(r+32);let end=base+load64(r+40);
    if bytes_load32(base)!=20000630 {return 0;}
    let version=bytes_load32(base+4);
    if (version&0xfffff3ff)!=2 {return 0;}
    let deep=(version&2048)!=0;store64(r+24,deep);store64(r+72,-1);
    let p=base+8;let count=0;let chunks=0;let part=0;let space= -1;let order= -1;
    while p<end && load8(p) {
        let name=p;let type=comp__string_end(name,end);
        if !type || type>=end || !load8(type) || count>=4096 {return 0;}
        let size=comp__string_end(type,end);if !size || size+4>end {return 0;}
        let bytes=bytes_load32(size);let data=size+4;
        p=data+bytes;count=count+1;if p>end {return 0;}
        if !comp__compare(name,"channels") {
            if comp_channels(r) || comp__compare(type,"chlist") || !comp__channels(r,data,p) {return 0;}
        }else if !comp__compare(name,"dataWindow") {
            if comp_width(r) || bytes!=16 || comp__compare(type,"box2i") {return 0;}
            let x=comp__s32(data);let y=comp__s32(data+4);
            let w=comp__s32(data+8)-x+1;let h=comp__s32(data+12)-y+1;
            if !comp__size(w,h) {return 0;}
            store64(r,w);store64(r+8,h);store64(r+112,y);store64(r+176,x);
        }else if !comp__compare(name,"compression") {
            if load64(r+72)!= -1 || bytes!=1 || comp__compare(type,"compression") {return 0;}
            store64(r+72,load8(data));
        }else if !comp__compare(name,"lineOrder") {
            if order!= -1 || bytes!=1 || comp__compare(type,"lineOrder") || load8(data)>1 {return 0;}
            order=load8(data);store64(r+192+64*32,order);
        }else if !comp__compare(name,"chunkCount") {
            if bytes!=4 || chunks || comp__compare(type,"int") || !bytes_load32(data) {return 0;}
            chunks=bytes_load32(data);
        }else if !comp__compare(name,"type") {
            if part || comp__compare(type,"string") {return 0;}
            let want="scanlineimage";let len=13;
            if deep {want="deepscanline";len=12;}
            if bytes!=len || bytes_common_prefix(data,want,len)!=len {return 0;}
            part=1;
        }else if !comp__compare(name,"chromaticities") && bytes==32 {
            if load64(data)==0x3e9604193f36872b && load64(data+8)==0x3f547ae13e28f5c3 &&
               load64(data+16)==0x3d3439583e03126f && load64(data+24)==0x3eace3153ea4b33e {space=COMP_ACESCG;}
            else if load64(data)==0x3ea8f5c33f23d70a && load64(data+8)==0x3f19999a3e99999a &&
                    load64(data+16)==0x3d75c28f3e19999a && load64(data+24)==0x3ea872b03ea01a37 {space=COMP_REC709;}
            else {space= -2;}
        }
    }
    if p>=end || !comp_width(r) || !comp_channels(r) || order<0 {return 0;}
    let codec=load64(r+72);if codec<0 || codec>3 || (deep && codec==3) {return 0;}
    let lines=1;if codec==3 {lines=16;}
    let total=(comp_height(r)+lines-1)/lines;
    if (chunks && chunks!=total) || (deep && (!part || !chunks)) || p+1+8*total>end {return 0;}
    store64(r+16,space);store64(r+64,p+1);store64(r+120,lines);
    store64(r+128,-1);store64(r+184,p+1+8*total);
    if codec>=2 {
        let lib=ffi_open("libz.so.1");if !lib {return 0;}
        store64(r+144,lib);let fnptr=ffi_symbol(lib,"uncompress2");
        if !fnptr {return 0;}store64(r+152,fnptr);
    }
    return 1;
}

// Byte predictor and even/odd deinterleave are shared by ZIP and RLE.
fn comp__unpack_rle(src,len,dst,n) {
    let j=0;let i=0;
    while i<len {
        let tag=load8(src+i);i=i+1;
        if tag>=128 {
            let count=256-tag;
            if i+count>len || j+count>n {return 0;}
            bytes_copy(dst+j,src+i,count);j=j+count;i=i+count;
        }else {
            if i>=len || j+tag+1>n {return 0;}
            bytes_fill(dst+j,load8(src+i),tag+1);j=j+tag+1;i=i+1;
        }
    }
    return j==n;
}
fn comp__unpack(r,p,bytes,n) {
    if bytes==n {return p;}
    let codec=load64(r+72);
    if !codec || bytes<=0 || bytes>n || n>268435456 {return 0;}
    if n>load64(r+104) {
        let block=alloc(n*2);if block<=0 {return 0;}
        comp__release(load64(r+96),load64(r+104)*2);
        store64(r+96,block);store64(r+104,n);
    }
    let tmp=load64(r+96);let dst=tmp+load64(r+104);
    if codec==1 {
        if !comp__unpack_rle(p,bytes,tmp,n) {return 0;}
    }else {
        store64(r+160,n);store64(r+168,bytes);
        if ffi_call_i32(load64(r+152),tmp,r+160,p,r+168,0,0) ||
           load64(r+160)!=n || load64(r+168)!=bytes {return 0;}
    }
    let previous=128;let j=0;let parity=0;
    while parity<2 {
        let i=parity;
        while i<n {
            previous=(previous+load8(tmp+j)-128)&255;
            store8(dst+i,previous);i=i+2;j=j+1;
        }
        parity=parity+1;
    }
    return dst;
}
fn comp__locate(r,y) {
    let pos=load64(load64(r+64)+8*(y/load64(r+120)));
    if pos<load64(r+184)-load64(r+32) || pos>load64(r+40)-8 {return 0;}
    let p=load64(r+32)+pos;
    if comp__s32(p)!=load64(r+112)+y {return 0;}
    return p;
}
fn comp__chunks(r) {
    let w=comp_width(r);let h=comp_height(r);let lines=load64(r+120);
    let end=load64(r+32)+load64(r+40);let count=0;let y=0;
    let offsets=0;let stride=load64(r+56);
    if comp_is_deep(r) {
        offsets=alloc((w*h+1)*8);if offsets<=0 {return 0;}store64(r+80,offsets);
    }
    while y<h {
        let row=comp__locate(r,y);if !row {return 0;}
        if offsets {
            if row+28>end {return 0;}
            let tableBytes=load64(row+4);let pixelBytes=load64(row+12);let size=load64(row+20);
            if tableBytes<=0 || tableBytes>w*4 || pixelBytes<0 || pixelBytes>size || size>268435456 ||
               row+28+tableBytes+pixelBytes>end {return 0;}
            let table=comp__unpack(r,row+28,tableBytes,w*4);if !table {return 0;}
            let last=0;let x=0;
            while x<w {
                let v=bytes_load32(table+4*x);
                if v<last || v-last>65536 || count+v>268435456 {return 0;}
                store64(offsets+8*(y*w+x+1),count+v);last=v;x=x+1;
            }
            if last*stride!=size || (size && !pixelBytes) || (!load64(r+72) && pixelBytes!=size) {return 0;}
            count=count+last;
        }else {
            let rows=lines;if y+rows>h {rows=h-y;}
            let bytes=bytes_load32(row+4);let size=w*stride*rows;
            if !bytes || bytes>size || row+8+bytes>end || (!load64(r+72) && bytes!=size) {return 0;}
            count=count+w*rows;
        }
        y=y+lines;
    }
    store64(r+88,count);return 1;
}
fn comp_read_open(path) {
    if comp__len(path,4095)<1 {return 0;}
    let r=alloc(200+64*32);if r<=0 {return 0;}
    let fd=syscall(2,path,0x80800,0,0,0,0);
    if fd<0 {return comp_read_close(r);}
    let stat=r+192;let ok=!syscall(5,fd,stat,0,0,0,0) && (bytes_load32(stat+24)&61440)==32768;
    let bytes=load64(stat+48);let data=0;
    if ok && bytes>=16 && bytes<=4294967296 {data=syscall(9,0,bytes,1,2,fd,0);}
    syscall(3,fd,0,0,0,0,0);
    if data<=0 {return comp_read_close(r);}
    store64(r+32,data);store64(r+40,bytes);
    if !comp__read_header(r) || !comp__chunks(r) {return comp_read_close(r);}
    return r;
}
fn comp__line(r,y) {
    let lines=load64(r+120);let start=(y/lines)*lines;
    if load64(r+128)!=start {
        store64(r+128,-1);
        let chunk=comp__locate(r,start);let p=0;
        if !chunk {return 0;}
        if comp_is_deep(r) {
            p=comp__unpack(r,chunk+28+load64(chunk+4),load64(chunk+12),load64(chunk+20));
        }else {
            let rows=lines;if start+rows>comp_height(r) {rows=comp_height(r)-start;}
            p=comp__unpack(r,chunk+8,bytes_load32(chunk+4),comp_width(r)*load64(r+56)*rows);
        }
        if !p {return 0;}
        store64(r+128,start);store64(r+136,p);
    }
    return load64(r+136)+(y-start)*load64(r+56)*comp_width(r);
}
// Opening a flat file checks chunk boundaries without decoding pixels.
// Validate the compressed payload of each chunk before publishing a frame.
fn comp_validate_pixels(r) {
    if !r || comp_is_deep(r) {return 0;}
    let y=0;
    while y<comp_height(r) {
        if !comp__line(r,y) {return 0;}
        y=y+load64(r+120);
    }
    return 1;
}
fn comp__bits(p,channel) {
    if load64(channel+8)==1 {return gpu_f16_to_f32_bits(load8(p)|(load8(p+1)<<8));}
    return bytes_load32(p);
}
// Quantize a finite half/float, saturating to +/- (2^53-1) before field
// packing. Exponent zero (including signed zero) rounds to zero. Raw reads
// remain available for arbitrary Cryptomatte bit patterns and nonfinite Z.
fn comp__fixed(bits,fraction) {
    let e=(bits>>23)&255;
    if e==255 {return 0x8000000000000000;}
    let shift=e-150+fraction;let m=8388608|(bits&8388607);
    if shift< -24 {return 0;}
    if shift>=30 {m=9007199254740991;}
    else if shift>=0 {m=m<<shift;}
    else {m=(m+(1<<(-shift-1)))>>(-shift);}
    if bits&2147483648 {return -m;}return m;
}
fn comp__row_samples(r,y) {
    let offsets=comp_offsets(r);let w=comp_width(r);
    if !offsets {return w;}
    return load64(offsets+(y+1)*w*8)-load64(offsets+y*w*8);
}
fn comp_read_plane(r,name,dst,fraction) {
    let c=comp__find(r,name);
    if !c || dst<=0 || fraction< -1 || fraction>30 {return 0;}
    let off=load64(c+16);let size=load64(c+24);let y=0;
    while y<comp_height(r) {
        let n=comp__row_samples(r,y);let row=comp__line(r,y);if !row {return 0;}
        let p=row+off*n;let i=0;
        while i<n {
            let v=comp__bits(p,c);
            if fraction>=0 && load64(c+8) {
                v=comp__fixed(v,fraction);if v==0x8000000000000000 {return 0;}
            }
            store64(dst,v);p=p+size;dst=dst+8;i=i+1;
        }
        y=y+1;
    }
    return 1;
}
fn comp_read_triple(r,red,green,blue,dst,bits) {
    let a=comp__find(r,red);let b=comp__find(r,green);let c=comp__find(r,blue);
    if !a || !b || !c || !load64(a+8) || !load64(b+8) || !load64(c+8) ||
       dst<=0 || (bits!=16 && bits!=17) {return 0;}
    let y=0;let limit=(1<<bits)-1;
    while y<comp_height(r) {
        let n=comp__row_samples(r,y);let row=comp__line(r,y);if !row {return 0;}
        let x=row+load64(a+16)*n;let v=row+load64(b+16)*n;let z=row+load64(c+16)*n;
        let i=0;
        while i<n {
            let cr=comp__fixed(comp__bits(x,a),12);let cg=comp__fixed(comp__bits(v,b),12);
            let cb=comp__fixed(comp__bits(z,c),12);
            if cr==0x8000000000000000 || cg==0x8000000000000000 || cb==0x8000000000000000 {return 0;}
            store64(dst,comp__clamp(cr,0,limit)|(comp__clamp(cg,0,limit)<<bits)|(comp__clamp(cb,0,limit)<<(2*bits)));
            dst=dst+8;x=x+load64(a+24);v=v+load64(b+24);z=z+load64(c+24);i=i+1;
        }
        y=y+1;
    }
    return 1;
}
fn comp_read_rgb(r,dst) {return comp_read_triple(r,"R","G","B",dst,16);}

// Named object coverage from the two Cryptomatte ranks in a flat render.
// Match hash bits directly, including negative FLOAT values.
fn comp_read_matte(r,name,dst) {
    if comp__len(name,255)<=0 {return 0;}
    return comp_read_matte_bits(r,comp_crypto_float(comp_crypto_hash(name)),dst);
}
fn comp_read_matte_bits(r,hash,dst) {
    if !r || !dst || comp_is_deep(r) || !hash {return 0;}
    let c1=comp__find(r,"CryptoObject00.R");let a1=comp__find(r,"CryptoObject00.G");
    let c2=comp__find(r,"CryptoObject00.B");let a2=comp__find(r,"CryptoObject00.A");
    if !c1 || !a1 || !c2 || !a2 || load64(c1+8)!=2 || load64(c2+8)!=2 || !load64(a1+8) || !load64(a2+8) {return 0;}
    let w=comp_width(r);let y=0;
    while y<comp_height(r) {
        let row=comp__line(r,y);if !row {return 0;}
        let first=row+w*load64(c1+16);let second=row+w*load64(c2+16);
        let x=0;
        while x<w {
            let channel=0;
            if bytes_load32(first+4*x)==hash {channel=a1;}
            else if bytes_load32(second+4*x)==hash {channel=a2;}
            let value=0;
            if channel {
                let p=row+w*load64(channel+16)+x*load64(channel+24);
                value=comp__fixed(comp__bits(p,channel),12);
                if value<0 || value>4096 {return 0;}
            }
            store64(dst,value);dst=dst+8;x=x+1;
        }
        y=y+1;
    }
    return 1;
}
fn comp_read_ids(r,dst) {
    if comp_channel_type(r,"ObjectID")!=0 || !comp_read_plane(r,"ObjectID",dst,0) {return 0;}
    let high=comp__find(r,"ObjectIDHigh");if !high {return 1;}
    if load64(high+8)!=0 {return 0;}
    let y=0;
    while y<comp_height(r) {
        let n=comp__row_samples(r,y);let row=comp__line(r,y);if !row {return 0;}
        let p=row+n*load64(high+16);let i=0;
        while i<n {
            let word=bytes_load32(p+i*4);if word>0x7fffffff {return 0;}
            store64(dst,load64(dst)|(word<<32));dst=dst+8;i=i+1;
        }
        y=y+1;
    }
    return 1;
}

// Resolve a numerical selection to both Cryptomatte ranks. A matched
// primary sample also works for a custom name. To find a custom name
// that appears only on rank 2, use comp_read_matte directly.
fn comp_read_object(r,id,dst) {
    if !r || comp_is_deep(r) || id<0 || dst<=0 || !comp_read_ids(r,dst) {return 0;}
    let c=comp__find(r,"CryptoObject00.R");let n=comp_samples(r)*8;
    if !id || !c {
        let i=0;
        while i<n {store64(dst+i,(load64(dst+i)==id)*4096);i=i+8;}
        return 1;
    }
    if load64(c+8)!=2 {return 0;}
    let w=comp_width(r);let i=0;
    while i<n {
        if load64(dst+i)==id {
            let row=comp__line(r,(i/8)/w);if !row {return 0;}
            return comp_read_matte_bits(r,bytes_load32(row+w*load64(c+16)+4*((i/8)%w)),dst);
        }
        i=i+8;
    }
    let name=alloc(32);if name<=0 {return 0;}
    bytes_copy(name,"Object_",7);store8(name+7+comp__decimal(name+7,id),0);
    let ok=comp_read_matte(r,name,dst);comp__release(name,32);return ok;
}
