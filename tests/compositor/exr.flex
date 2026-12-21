import "../../libs/test.flex";
import "../../libs/compositor/compositor.flex";

// Independent scan of known test fixtures. Attribute payloads are sized,
// strings have no trailing NUL, and channel data follows chlist order.
fn ce_read(path) {
    let fd=syscall(2,path,0,0,0,0,0);
    ft_require(fd>=0,"open fixture");
    let size=syscall(8,fd,0,2,0,0,0);
    ft_require(size>8 && size<=1048576 && !syscall(8,fd,0,0,0,0,0),"fixture length");
    let file=alloc(size+16);
    store64(file,size);
    let at=0;
    while at<size {
        let n=syscall(0,fd,file+8+at,size-at,0,0,0);
        ft_require(n>0,"complete read");
        at=at+n;
    }
    syscall(3,fd,0,0,0,0,0);
    ft_require_eq(bytes_load32(file+8),20000630,"OpenEXR magic");
    return file+8;
}

fn ce_attr(file,name) {
    let p=file+8;let end=file+load64(file-8);
    while p<end && load8(p) {
        let current=p;
        p=p+ft__strlen(p)+1;p=p+ft__strlen(p)+1;
        if p+4>end {return 0;}
        let size=bytes_load32(p);p=p+4;
        if p+size>end {return 0;}
        if name && ft__streq(current,name) {return p;}
        p=p+size;
    }
    if !name && p<end {return p+1;}
    return 0;
}

fn ce_text(file,name) {
    let p=ce_attr(file,name);
    ft_require(p,name);
    let n=bytes_load32(p-4);
    let out=alloc(n+1);bytes_copy(out,p,n);
    return out;
}

fn ce_index(file,name) {
    let p=ce_attr(file,"channels");let i=0;
    ft_require(p,"channel list");
    while load8(p) {
        if name && ft__streq(name,p) {return i;}
        p=p+ft__strlen(p)+17;i=i+1;
    }
    if name {return -1;}
    return i;
}
fn ce_type(file,name) {
    let p=ce_attr(file,"channels");
    while load8(p) {
        let desc=p+ft__strlen(p)+1;
        if ft__streq(name,p) {return bytes_load32(desc);}
        p=desc+16;
    }
    return -1;
}

fn ce_deep_radiance() {
    let offsets=alloc(16);store64(offsets+8,1);
    let color=alloc(8);let alpha=alloc(8);let z=alloc(8);let id=alloc(8);
    store64(color,98304|(1234<<17)|(131070<<34));
    store64(alpha,4096);store64(z,196608);store64(id,0x10000000b);
    let path="build/comp-test/radiance.exr";
    ft_require(comp_deep_exr17(path,1,1,offsets,1,color,alpha,z,id,COMP_REC709),"high radiance point");
    let f=ce_read(path);
    ft_eq(ce_type(f,"R"),2,"deep R is FLOAT");
    ft_eq(ce_type(f,"G"),2,"deep G is FLOAT");
    ft_eq(ce_type(f,"B"),2,"deep B is FLOAT");
    ft_eq(ce_type(f,"ObjectID"),0,"deep ID is UINT");
    ft_eq(ce_type(f,"ObjectIDHigh"),0,"deep high ID is UINT");
    let row=ce_row(f,0)+32;
    ft_eq(bytes_load32(row+ce_index(f,"R")*4),0x41c00000,"24.0 retains direct plus indirect");
    ft_eq(bytes_load32(row+ce_index(f,"G")*4),comp__float(1234,12),"middle lane");
    ft_eq(bytes_load32(row+ce_index(f,"B")*4),0x41ffff00,"maximum radiance");
    return 0;
}

fn ce_row(file,y) {
    let table=ce_attr(file,0);
    ft_require(table,"offset table");
    let offset=load64(table+y*8);
    ft_require(offset>0 && offset+8<=load64(file-8),"offset in file");
    let row=file+offset;
    ft_require_eq(bytes_load32(row),y,"row index");
    return row;
}

fn ce_bits(file,channel,x,y) {
    let i=ce_index(file,channel);ft_require(i>=0,channel);
    let w=bytes_load32(ce_attr(file,"dataWindow")+8)+1;
    let row=ce_row(file,y);
    ft_require_eq(bytes_load32(row+4),ce_index(file,0)*w*4,"uncompressed size");
    return bytes_load32(row+8+(i*w+x)*4);
}

fn ce_numeric() {
    ft_eq(comp__float(1,12),0x39800000,"smallest Q12");
    ft_eq(comp__float(65535,12),0x417fff00,"largest Q12");
    ft_eq(comp__float(-16384,14),0xbf800000,"signed unit");
    ft_eq(comp__float(-2147483648,16),0xc7000000,"signed motion minimum");
    ft_eq(comp__float(16777217,0),0x4b800000,"round ties to even down");
    ft_eq(comp__float(16777219,0),0x4b800002,"round ties to even up");
    ft_eq(comp__float(33554431,0),0x4c000000,"significand carry");
    ft_eq(comp__float(0x7fffffffffffffff,0),0x5f000000,"positive word limit");
    ft_eq(comp__float(0x8000000000000000,0),0xdf000000,"negative word limit");
    ft_eq(comp_crypto_hash(""),0,"empty hash");
    ft_eq(comp_crypto_hash("foo"),0xf6a5c420,"MurmurHash3 tail");
    ft_eq(comp_crypto_hash("hello"),0x248bfa47,"MurmurHash3 block and tail");
    ft_eq(comp_crypto_hash("CryptoObject"),0x3ae39a58,"metadata namespace");
    ft_eq(comp_crypto_float(0x7fc921de),0x7f4921de,"reserved NaN exponent");
    ft_eq(comp_crypto_float(0x80000001),0x80800001,"reserved subnormal exponent");
    return 0;
}

fn ce_flat() {
    let rgb=alloc(48);let z=alloc(48);let normal=alloc(48);
    let albedo=alloc(48);let ids=alloc(48);let motion=alloc(48);
    let i=0;
    while i<6 {
        store64(rgb+i*8,comp_pack(i*4096,i*2048,65535-i));
        store64(z+i*8,i*65536+32768);
        store64(normal+i*8,0x4000e000c000);
        store64(albedo+i*8,comp_pack(1,2,3));
        store64(ids+i*8,i);store64(motion+i*8,(131072<<32)|0xffff8000);
        i=i+1;
    }
    store64(z,0);store64(z+40,0xffffffff);store64(ids+8,30);store64(ids+40,0xffffffff);
    store64(motion+40,0x800000007fffffff);
    let path="build/comp-test/bridge.exr";
    ft_require(comp_exr(path,3,2,rgb,z,normal,albedo,ids,motion),"write complete renderer frame");
    let f=ce_read(path);
    ft_eq(bytes_load32(f+4),2,"flat scanline version");
    ft_eq(ce_index(f,0),18,"18 channels");
    ft_eq(ce_index(f,"A"),0,"chlist sorted first");
    ft_eq(ce_index(f,"Z"),17,"chlist sorted last");
    ft_eq(ce_index(f,"ObjectIDHigh"),-1,"no high channel for 32-bit IDs");
    ft_eq(ce_bits(f,"A",0,0),0x3f800000,"opaque");
    ft_eq(ce_bits(f,"B",0,0),0x417fff00,"full-range HDR blue");
    ft_eq(ce_bits(f,"R",2,1),0x40a00000,"bottom right remains 5.0");
    ft_eq(ce_bits(f,"G",2,1),0x40200000,"green lane");
    ft_eq(ce_bits(f,"Albedo.R",0,0),0x39800000,"albedo lane");
    ft_eq(ce_bits(f,"Z",0,0),0,"zero-depth sky");
    ft_eq(ce_bits(f,"Z",1,0),0x3fc00000,"Q16 depth");
    ft_eq(ce_bits(f,"Z",2,1),0x47800000,"wide depth rounded");
    ft_eq(ce_bits(f,"N.X",0,0),0xbf800000,"negative normal");
    ft_eq(ce_bits(f,"N.Y",0,0),0xbf000000,"negative normal Y");
    ft_eq(ce_bits(f,"N.Z",0,0),0x3f800000,"positive normal");
    ft_eq(ce_bits(f,"Motion.X",0,0),0xbf000000,"signed fractional motion");
    ft_eq(ce_bits(f,"Motion.Y",0,0),0x40000000,"positive vertical motion");
    ft_eq(ce_bits(f,"Motion.Y",2,1),0xc7000000,"negative vertical motion");
    ft_eq(ce_bits(f,"ObjectID",2,1),0xffffffff,"UINT ID preserved");
    ft_eq(ce_bits(f,"CryptoObject00.R",1,0),0x7f4921de,"reserved exponent remapped");
    ft_eq(ce_bits(f,"CryptoObject00.G",0,0),0,"background coverage");
    ft_eq(ce_bits(f,"CryptoObject00.G",1,0),0x3f800000,"single-surface coverage");
    ft_eq(ce_bits(f,"CryptoObject00.B",2,0),0,"unused second rank");
    ft_str_eq(ce_text(f,"cryptomatte/3ae39a5/name"),"CryptoObject","layer name");
    ft_str_eq(ce_text(f,"cryptomatte/3ae39a5/hash"),"MurmurHash3_32","hash name");
    ft_str_eq(ce_text(f,"cryptomatte/3ae39a5/conversion"),"uint32_to_float32","conversion metadata");
    let manifest=ce_text(f,"cryptomatte/3ae39a5/manifest");
    ft_ok(ft__str_has(manifest,"\"Object_30\":\"7fc921de\""),"raw hash retained in manifest");
    ft_ok(!ft__str_has(manifest,"\"Object_0\""),"background excluded from manifest");
    ft_str_eq(ce_text(f,"colorInteropID"),"lin_rec709_scene","default scene space");
    ft_eq(ce_row(f,1)+8+18*3*4-f,load64(f-8),"no trailing or missing row bytes");
    path="build/comp-test/minimal.exr";
    ft_require(comp_exr(path,1,1,rgb,0,0,0,0,0),"only beauty required");
    f=ce_read(path);
    ft_eq(ce_index(f,0),4,"RGBA only");
    ft_ok(!ce_attr(f,"cryptomatte/3ae39a5/name"),"unrequested layer omitted");
    return 0;
}

fn ce_rle() {
    // Reference chunks generated independently by OpenEXR 3.5.5.
    let p=alloc(48*8);let i=0;
    while i<12 {
        store64(p+(12+i)*8,i*4096);
        store64(p+(36+i)*8,4096);i=i+1;
    }
    store64(p+24*8,4096);store64(p+34*8,2048);
    let e=comp_exr_create(12,4,COMP_REC709);
    ft_ok(!comp_exr_compression(e,2),"unsupported compression");
    ft_ok(comp_exr_compression(e,COMP_EXR_RLE),"enable lossless RLE");
    ft_ok(comp_exr_add(e,"R",p,COMP_EXR_R),"RLE plane");
    let path="build/comp-test/rle.exr";
    ft_require(comp_exr_write(e,path),"write variable-length chunks");
    let f=ce_read(path);
    ft_eq(load8(ce_attr(f,"compression")),1,"RLE header");
    let first=ce_row(f,0);let raw=ce_row(f,1);let mixed=ce_row(f,2);let last=ce_row(f,3);
    ft_eq(bytes_load32(first+4),4,"zero row compresses");
    ft_eq(bytes_load32(first+8),0x802e00ff,"predictor and repeated run");
    ft_eq(bytes_load32(raw+4),48,"uncompressible row stored verbatim");
    ft_eq(bytes_load32(raw+12),0x3f800000,"raw fallback keeps original bytes");
    ft_eq(bytes_load32(mixed+4),13,"mixed literals and runs");
    ft_eq(load64(mixed+8),0x1141bffe80150002,"literal and run control bytes");
    ft_eq(bytes_load32(last+4),26,"last variable row");
    ft_eq(raw-first,12,"first offset");
    ft_eq(mixed-raw,56,"raw row offset");
    ft_eq(last-mixed,21,"mixed row offset");
    ft_eq(last+34-f,load64(f-8),"RLE file length");
    ft_ok(comp_exr_compression(e,COMP_EXR_NONE),"reset compression");
    comp_exr_free(e);
    return 0;
}

fn ce_custom() {
    let n=513;let ids=alloc(n*8);let raw=alloc(n*8);let i=0;
    while i<n {
        store64(ids+i*8,i+1);store64(raw+i*8,0xbf140000+i);
        i=i+1;
    }
    store64(ids+8,0x7fffffffffffffff);
    let e=comp_exr_create(n,1,COMP_ACESCG);
    ft_require(e,"allocate custom file");
    ft_ok(comp_exr_objects(e,ids,0,0,0),"indexed object pass");
    ft_ok(comp_exr_add(e,"custom.value",raw,COMP_EXR_FLOAT),"raw FLOAT");
    ft_ok(!comp_exr_add(e,"custom.value",raw,COMP_EXR_FLOAT),"duplicate channel");
    ft_ok(!comp_exr_add(e,"",raw,COMP_EXR_FLOAT),"empty channel");
    ft_ok(!comp_exr_add(e,"12345678901234567890123456789012",raw,COMP_EXR_FLOAT),"long channel");
    ft_ok(!comp_exr_add(e,"bad",raw,94),"invalid format");
    let path="build/comp-test/sparse.exr";
    ft_require(comp_exr_write(e,path),"write growing sparse ID index");
    let f=ce_read(path);
    ft_eq(ce_bits(f,"ObjectIDHigh",1,0),0x7fffffff,"high UINT");
    ft_eq(ce_bits(f,"ObjectID",1,0),0xffffffff,"low UINT");
    ft_eq(ce_bits(f,"ObjectID",512,0),513,"last sparse key");
    ft_eq(ce_bits(f,"custom.value",512,0),0xbf140200,"raw FLOAT bits exact");
    ft_eq(ce_bits(f,"CryptoObject00.R",0,0),0xce5f25f3,"lookup after rehash");
    ft_ok(ft__str_has(ce_text(f,"cryptomatte/3ae39a5/manifest"),"Object_9223372036854775807"),"wide ID name");
    ft_str_eq(ce_text(f,"colorInteropID"),"lin_ap1_scene","AP1 tag");
    path="build/comp-test/sparse-rle.exr";
    ft_require(comp_exr_compression(e,COMP_EXR_RLE) && comp_exr_write(e,path),"RLE with wide IDs");
    let compressed=ce_read(path);
    ft_eq(load8(ce_attr(compressed,"compression")),1,"compression survives companion channel");
    ft_lt(load64(compressed-8),load64(f-8),"long runs reduce a sparse guide row");
    ft_ok(comp_exr_compression(e,COMP_EXR_NONE),"reuse uncompressed descriptor");
    store64(ids+8,2);
    path="build/comp-test/reused.exr";
    ft_require(comp_exr_write(e,path),"reuse descriptor with new IDs");
    ft_eq(ce_index(ce_read(path),"ObjectIDHigh"),-1,"wide companion is per frame");
    comp_exr_free(e);
    return 0;
}

fn ce_deep() {
    // Three mixed samples, a hole, a partially transparent sample, a fully
    // empty row, two holes, and a final near/far pair.
    let offsets=alloc(80);
    store64(offsets+8,3);store64(offsets+16,3);store64(offsets+24,4);
    let p=4;while p<=8 {store64(offsets+p*8,4);p=p+1;}
    store64(offsets+72,6);
    let rgb=alloc(48);let alpha=alloc(48);let z=alloc(48);let ids=alloc(48);
    store64(rgb,2048);store64(rgb+8,2048<<16);store64(rgb+16,4096<<32);
    store64(rgb+24,comp_pack(256,512,1024));store64(rgb+32,1024<<32);store64(rgb+40,4096<<16);
    store64(alpha,2048);store64(alpha+8,2048);store64(alpha+16,4096);
    store64(alpha+24,2048);store64(alpha+32,1024);store64(alpha+40,4096);
    store64(z,65536);store64(z+8,131072);store64(z+16,196608);
    store64(z+24,262144);store64(z+32,98304);store64(z+40,163840);
    store64(ids,7);store64(ids+8,8);store64(ids+16,7);
    store64(ids+24,10);store64(ids+32,9);store64(ids+40,10);
    let path="build/comp-test/points.exr";
    ft_require(comp_deep_exr(path,3,3,offsets,6,rgb,alpha,z,ids,COMP_ACESCG),"deep scanline EXR");
    let file=ce_read(path);
    ft_eq(bytes_load32(file+4),0x802,"deep version and flags");
    ft_str_eq(ce_text(file,"type"),"deepscanline","deep part type");
    ft_eq(bytes_load32(ce_attr(file,"chunkCount")),3,"deep chunk count");
    let row=ce_row(file,0);let empty=ce_row(file,1);let last=ce_row(file,2);
    ft_eq(load64(row+4),12,"sample count table bytes");
    ft_eq(load64(row+12),96,"packed sample bytes");
    ft_eq(load64(row+20),96,"unpacked sample bytes");
    ft_eq(bytes_load32(row+28),3,"cumulative sample count");
    ft_eq(bytes_load32(row+32),3,"hole retains preceding count");
    ft_eq(bytes_load32(row+36),4,"row total");
    ft_eq(bytes_load32(row+40),0x3f000000,"first alpha");
    ft_eq(empty-row,136,"second chunk offset");
    ft_eq(load64(empty+12),0,"empty scanline");
    ft_eq(last-empty,40,"empty scanline size");
    ft_eq(last+40+48-file,load64(file-8),"deep file ends after last sample");
    let out=alloc(72);let out_a=alloc(72);
    ft_ok(comp_deep_flatten(3,3,offsets,6,rgb,alpha,z,out,out_a),"flatten front to back");
    ft_eq(load64(out),comp_pack(2048,1024,1024),"premultiplied deep RGB");
    ft_eq(load64(out_a),4096,"opaque stack");
    ft_eq(load64(out_a+8),0,"empty pixel transparent");
    ft_eq(load64(out_a+16),2048,"partial transparency");
    ft_eq(load64(out+64),comp_pack(0,3072,1024),"last point stack");
    let id1=alloc(72);let weight1=alloc(72);let id2=alloc(72);let weight2=alloc(72);
    ft_ok(comp_deep_mattes(3,3,offsets,6,alpha,z,ids,id1,weight1,id2,weight2),"visible coverage");
    ft_eq(load64(id1),7,"first object");
    ft_eq(load64(weight1),3072,"repeated IDs aggregated");
    ft_eq(load64(id2),8,"runner up");
    ft_eq(load64(weight2),1024,"rear attenuation");
    ft_eq(load64(id1+64),10,"larger rear contribution ranked first");
    ft_eq(load64(id2+64),9,"smaller front contribution ranked second");
    ft_eq(load64(weight1+64),3072,"occluded rear coverage");
    ft_eq(load64(weight1+8),0,"empty coverage");
    let picked=alloc(72);
    ft_ok(comp_object_mask(3,3,id1,weight1,id2,weight2,picked,8),"extract second-ranked object");
    ft_eq(load64(picked),1024,"visible fraction instead of binary coverage");
    ft_eq(load64(picked+8),0,"empty pixel excluded");
    ft_ok(!comp_object_mask(3,3,id1,weight1,id2,0,picked,8),"rank pair required");
    ft_ok(!comp_deep_flatten(3,3,offsets,6,rgb,alpha,z,rgb,out_a),"deep flatten needs separate output");
    ft_ok(!comp_deep_mattes(3,3,offsets,6,alpha,z,ids,id1,weight1,id1,weight2),"distinct rank outputs");
    let names=alloc(32);
    store64(names,7);store64(names+8,"Hero");
    store64(names+16,8);store64(names+24,"Glass\"A\\B\n");
    let e=comp_exr_create(3,3,COMP_ACESCG);
    ft_ok(comp_exr_add(e,"R",out,COMP_EXR_R) && comp_exr_add(e,"G",out,COMP_EXR_G) &&
          comp_exr_add(e,"B",out,COMP_EXR_B) && comp_exr_add(e,"A",out_a,COMP_EXR_Q12),"custom premultiplied RGBA");
    ft_ok(comp_exr_objects(e,id1,weight1,id2,weight2),"two coverage ranks");
    ft_ok(comp_exr_names(e,names,2),"object overrides");
    path="build/comp-test/ranked.exr";
    ft_require(comp_exr_write(e,path),"ranked Cryptomatte");
    file=ce_read(path);
    ft_eq(ce_bits(file,"CryptoObject00.R",0,0),0xd3fcd9ab,"named object hash");
    ft_eq(ce_bits(file,"CryptoObject00.G",0,0),0x3f400000,"primary coverage");
    ft_eq(ce_bits(file,"CryptoObject00.A",0,0),0x3e800000,"secondary coverage");
    ft_eq(ce_bits(file,"A",2,0),0x3f000000,"image alpha independent of second rank");
    let manifest=ce_text(file,"cryptomatte/3ae39a5/manifest");
    ft_ok(ft__str_has(manifest,"\"Hero\":\"d3fcd9ab\""),"named manifest");
    ft_ok(ft__str_has(manifest,"Glass\\\"A\\\\B\\u000a"),"JSON escaping");
    store64(weight2,2048);ft_ok(!comp_exr_write(e,path),"total coverage bounded");store64(weight2,1024);
    store64(weight1,512);ft_ok(!comp_exr_write(e,path),"ranks must descend");store64(weight1,3072);
    store64(id2,7);ft_ok(!comp_exr_write(e,path),"ranks must differ");store64(id2,8);
    store64(names+16,7);ft_ok(!comp_exr_write(e,path),"duplicate name binding");
    store64(names+16,8);store64(names+24,"Hero");
    ft_ok(!comp_exr_write(e,path),"duplicate manifest key");
    store64(names+24,"Object_9");
    ft_ok(!comp_exr_write(e,path),"name collides with generated key");
    let malformed=alloc(4);store8(malformed,0xc0);store8(malformed+1,0x80);
    store64(names+24,malformed);
    ft_ok(!comp_exr_write(e,path),"invalid UTF-8 rejected");
    store64(names+24,"灯光");
    ft_ok(comp_exr_write(e,"build/comp-test/unicode.exr"),"UTF-8 custom names");
    comp_exr_free(e);
    store64(z+8,32768);
    ft_ok(!comp_deep_flatten(3,3,offsets,6,rgb,alpha,z,out,out_a),"unsorted Z rejected");
    store64(z+8,131072);store64(alpha,4097);
    ft_ok(!comp_deep_exr(path,3,3,offsets,6,rgb,alpha,z,ids,COMP_ACESCG),"invalid alpha rejected");
    store64(alpha,2048);store64(offsets+16,2);
    ft_ok(!comp_deep_flatten(3,3,offsets,6,rgb,alpha,z,out,out_a),"descending offsets rejected");
    store64(offsets+16,7);
    ft_ok(!comp_deep_flatten(3,3,offsets,6,rgb,alpha,z,out,out_a),"out-of-bounds offset rejected");
    store64(offsets+16,3);
    ft_ok(!comp_deep_flatten(3,3,offsets,7,rgb,alpha,z,out,out_a),"terminal offset must equal count");
    let none=alloc(16);store64(out,1234);store64(out_a,1234);
    ft_ok(comp_deep_flatten(1,1,none,0,0,0,0,out,out_a),"empty frame");
    ft_ok(!load64(out) && !load64(out_a),"empty frame clears both planes");
    return 0;
}

fn ce_failures() {
    let path="build/comp-test/atomic.exr";
    let p=alloc(32);store64(p,123);store64(p+24,456);
    ft_require(comp_exr(path,2,2,p,0,0,0,0,0),"initial destination");
    let before=ce_read(path);
    ft_ok(!comp_exr(path,2,2,0,0,0,0,0,0),"beauty required");
    ft_ok(!comp_exr(path,65536,65536,p,0,0,0,0,0),"pixel limit");
    ft_ok(!comp_exr(path,0x7fffffffffffffff,0x7fffffffffffffff,p,0,0,0,0,0),"no product overflow");
    ft_ok(!comp_exr("",1,1,p,0,0,0,0,0),"empty path");
    ft_ok(!comp_exr(0,1,1,p,0,0,0,0,0),"missing path");
    ft_ok(!comp_exr("build/comp-test",1,1,p,0,0,0,0,0),"directory cannot be replaced");
    ft_ok(!comp_exr("build/comp-test/bad-directory/never.exr",1,1,p,0,0,0,0,0),"missing directory");
    let e=comp_exr_create(2,2,COMP_REC709);
    ft_ok(!comp_exr_write(e,path),"cannot write empty descriptor");
    ft_ok(comp_exr_add(e,"asset.ID",p,COMP_EXR_UINT),"custom UINT pass");
    store64(p+24,-1);
    ft_ok(!comp_exr_write(e,path),"reject negative UINT on second scanline");
    store64(p+24,4294967296);
    ft_ok(!comp_exr_write(e,path),"raw UINT cannot silently truncate");
    comp_exr_free(e);
    store64(p+24,-1);
    ft_ok(!comp_exr(path,2,2,p,0,0,0,p,0),"negative object ID rejected");
    let after=ce_read(path);
    ft_eq(load64(before-8),load64(after-8),"destination size preserved");
    ft_bytes_eq(before,after,load64(before-8),"failed writes preserve the previous frame");
    e=comp_exr_create(1,1,COMP_REC709);
    ft_ok(comp_exr_add(e,"CryptoObject00.G",p,COMP_EXR_Q12),"force a late name conflict");
    ft_ok(!comp_exr_objects(e,p,0,0,0),"object group conflict");
    ft_ok(!comp_exr_passes(e,p,p,p,p,p,p),"bridge group conflict");
    ft_ok(comp_exr_passes(e,p,0,0,0,0,0),"no partial RGB additions remain");
    path="build/comp-test/recovered.exr";
    ft_require(comp_exr_write(e,path),"write after failed pass addition");
    let recovered=ce_read(path);
    ft_eq(ce_index(recovered,0),5,"only successfully added channels remain");
    ft_eq(ce_index(recovered,"CryptoObject00.R"),-1,"no partial Cryptomatte group");
    ft_eq(ce_index(recovered,"ObjectID"),-1,"no partial ID plane");
    ft_eq(ce_index(recovered,"Z"),-1,"no partial depth plane");
    comp_exr_free(e);
    return 0;
}

fn main(argc,argv) {
    ft_init(argc,argv);
    syscall(83,"build/comp-test",493,0,0,0,0);
    if ft_case("binary32 and Cryptomatte vectors") {ce_numeric();ft_end();}
    if ft_case("renderer EXR bridge") {ce_flat();ft_end();}
    if ft_case("lossless scanline compression") {ce_rle();ft_end();}
    if ft_case("custom channels and sparse IDs") {ce_custom();ft_end();}
    if ft_case("deep samples, flattening and ranked mattes") {ce_deep();ft_end();}
    if ft_case("deep point radiance above 16") {ce_deep_radiance();ft_end();}
    if ft_case("atomic output and failures") {ce_failures();ft_end();}
    return ft_summary();
}
