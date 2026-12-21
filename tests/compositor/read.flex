// The EXR writer suite creates all input fixtures in build/comp-test/.
import "../../libs/test.flex";
import "../../libs/compositor/points.flex";
import "../../libs/compositor/rewrite.flex";

fn cr_flat() {
    let r=comp_read_open("build/comp-test/bridge.exr");
    ft_require(r,"flat open");
    ft_eq(comp_width(r),3,"width");ft_eq(comp_height(r),2,"height");
    ft_eq(comp_channels(r),18,"channel count");ft_eq(comp_samples(r),6,"flat sample count");
    ft_eq(comp_space(r),COMP_REC709,"709 chromaticities");ft_eq(comp_is_deep(r),0,"flat storage");
    ft_str_eq(comp_channel_name(r,0),"A","first channel");ft_str_eq(comp_channel_name(r,17),"Z","last channel");
    ft_eq(comp_channel_name(r,18),0,"channel limit");ft_eq(comp_channel_type(r,"unknown"),-1,"missing channel");
    ft_eq(comp_channel_type(r,"Z"),2,"float depth");ft_eq(comp_channel_type(r,"ObjectID"),0,"unsigned id");
    let p=alloc(48);let m=alloc(48);
    ft_ok(comp_read_rgb(r,p),"beauty");
    let i=0;
    while i<6 {
        ft_eq(load64(p+i*8),comp_pack(i*4096,i*2048,65535-i),"three Q12 components");i=i+1;
    }
    ft_ok(comp_read_ids(r,p),"IDs");ft_eq(load64(p+40),4294967295,"UINT max");
    ft_ok(comp_read_plane(r,"N.Y",p,14),"normals");ft_eq(load64(p),-8192,"negative Q14");
    ft_ok(comp_read_plane(r,"Motion.Y",p,16),"motion");ft_eq(load64(p+40),-2147483648,"negative Q16");
    ft_ok(comp_read_plane(r,"CryptoObject00.R",p,-1),"raw hash");ft_eq(load64(p+8),0x7f4921de,"positive bit exact");
    ft_ok(comp_read_object(r,30,p) && comp_read_matte(r,"Object_30",m),"select same object");
    ft_bytes_eq(p,m,48,"id and name agree");ft_eq(load64(m+8),4096,"hash fixup");
    ft_ok(!comp_read_triple(r,"R","G","ObjectID",p,16),"integer is not a colour");
    ft_ok(!comp_read_plane(r,"X",p,12) && !comp_read_plane(r,"A",p,31),"bad plane arguments");
    ft_ok(!comp_points_read(r),"flat is not a deep point file");
    ft_ok(comp_read_rgb(r,p),"read before patch");store64(p,0);store64(p+8,comp_pack(777,123,5050));
    ft_ok(comp_replace_rgb(r,"build/comp-test/replaced.exr",p,m),"patch just one pixel");
    comp_read_close(r);
    r=comp_read_open("build/comp-test/replaced.exr");
    ft_require(r && comp_read_rgb(r,p),"reopen");
    ft_eq(load64(p),comp_pack(0,0,65535),"outside mask preserved");
    ft_eq(load64(p+8),comp_pack(777,123,5050),"inside mask replaced");
    ft_ok(comp_read_matte(r,"Object_30",p),"mattes survive");
    ft_bytes_eq(p,m,48,"unchanged matte");comp_read_close(r);
    return 0;
}
fn cr_sparse() {
    let r=comp_read_open("build/comp-test/sparse-rle.exr");let p=alloc(513*8);
    ft_require(r && comp_read_ids(r,p),"RLE wide IDs");
    ft_eq(comp_space(r),COMP_ACESCG,"ACEScg chromaticities");
    ft_eq(load64(p+8),0x7fffffffffffffff,"reassembled 63-bit ID");
    ft_ok(comp_read_plane(r,"custom.value",p,-1),"raw float");
    ft_eq(load64(p+512*8),0xbf140200,"negative bits");
    comp_read_close(r);
    r=comp_read_open("build/comp-test/rle.exr");
    ft_require(r && comp_read_plane(r,"R",p,12),"mixed raw and RLE scanlines");
    ft_ok(!comp_read_rgb(r,p),"missing G/B rejected");
    ft_eq(load64(p+23*8),11*4096,"ramp");ft_eq(load64(p+34*8),2048,"half light");
    comp_read_close(r);
    r=comp_read_open("build/comp-test/ranked.exr");
    ft_require(r && comp_read_object(r,7,p),"custom first-rank name found by id");
    ft_eq(load64(p),3072,"custom name coverage");
    ft_ok(comp_read_matte(r,"Glass\"A\\B\n",p),"escaped name");ft_eq(load64(p),1024,"secondary rank");
    ft_ok(comp_read_matte(r,"Not present",p),"absent object is transparent");
    ft_eq(load64(p),0,"absent coverage");comp_read_close(r);
    r=comp_read_open("build/comp-test/unicode.exr");
    ft_ok(comp_read_matte(r,"灯光",p),"UTF-8 matte");ft_eq(load64(p),1024,"UTF-8 hash");
    comp_read_close(r);return 0;
}
fn cr_points() {
    let r=comp_read_open("build/comp-test/points.exr");
    ft_require(r && comp_is_deep(r),"deep scanlines");
    ft_eq(comp_samples(r),6,"holes and empty rows");
    let a=comp_points_read(r);ft_require(a,"read points");comp_read_close(r);
    let rgb=alloc(72);let alpha=alloc(72);let z=alloc(72);let mask=alloc(72);
    ft_ok(comp_points_resolve(a,rgb,alpha,z,mask,7),"deep composite");
    ft_eq(load64(rgb),comp_pack(2048,1024,1024),"premultiplied layers");
    ft_eq(load64(mask),3072,"repeated ID coverage");ft_eq(load64(z),65536,"first depth");
    ft_eq(load64(z+8),0,"empty sky");ft_eq(load64(alpha+16),2048,"half alpha");
    ft_ok(comp_points_grade(a,7,8192,comp_pack(4096,4096,1024)),"double red and halve blue on selected points");
    ft_ok(comp_points_resolve(a,rgb,alpha,z,mask,7),"resolve after grade");
    ft_eq(load64(rgb),comp_pack(4096,1024,512),"middle green layer unaffected");
    ft_eq(load64(rgb+16),comp_pack(256,512,1024),"unrelated pixel unaffected");
    ft_ok(comp_points_write(a,"build/comp-test/changed.exr"),"save graded points");
    ft_ok(comp_points_flat_exr(a,"build/comp-test/resolved.exr"),"save ranked composite");
    r=comp_read_open("build/comp-test/resolved.exr");let p=alloc(72);
    ft_require(r && comp_read_rgb(r,p),"flattened beauty");ft_bytes_eq(p,rgb,72,"beauty retained");
    ft_ok(comp_read_plane(r,"A",p,12),"read opacity");ft_bytes_eq(p,alpha,72,"alpha retained");
    ft_ok(comp_read_plane(r,"Z",p,16),"read depths");ft_bytes_eq(p,z,72,"depth retained");
    ft_ok(comp_read_object(r,7,p),"read ranked coverage");ft_bytes_eq(p,mask,72,"coverage retained");
    comp_read_close(r);
    let b=comp_points_create(3,3,2,COMP_ACESCG);
    let i=1;while i<=9 {store64(comp_points_offsets(b)+8*i,2);i=i+1;}
    store64(comp_points_z(b),65536);store64(comp_points_z(b)+8,80000);
    store64(comp_points_alpha(b),1024);store64(comp_points_alpha(b)+8,4096);
    store64(comp_points_colors(b),1024<<17);store64(comp_points_colors(b)+8,4096<<34);
    store64(comp_points_ids(b),35);store64(comp_points_ids(b)+8,40);
    let joined=comp_points_merge(a,b);ft_require(joined && comp_points_valid(joined),"ordered join");
    ft_eq(load64(comp_points_offsets(joined)+8),5,"combined point count");
    ft_eq(load64(comp_points_ids(joined)),7,"first image wins ties");ft_eq(load64(comp_points_ids(joined)+8),35,"second image follows tie");
    ft_ok(comp_points_resolve(joined,rgb,alpha,z,mask,40),"resolve joined image");
    ft_eq(load64(rgb),comp_pack(4096,512,1536),"inserted opaque blue occludes later surfaces");
    ft_eq(load64(mask),1536,"inserted layer coverage");
    store64(comp_points_z(b)+8,1000);ft_ok(!comp_points_merge(a,b),"unsorted points refused");
    store64(comp_points_z(b)+8,80000);store64(b+24,COMP_REC709);ft_ok(!comp_points_merge(a,b),"colour space mismatch");
    store64(b+24,COMP_ACESCG);store64(b+72,1);ft_ok(!comp_points_merge(a,b),"window mismatch");
    comp_points_close(a);comp_points_close(b);comp_points_close(joined);
    r=comp_read_open("build/comp-test/radiance.exr");a=comp_points_read(r);
    ft_require(a,"deep high radiance");ft_eq(load64(comp_points_colors(a)),98304|(1234<<17)|(131070<<34),"17-bit lanes");
    ft_eq(load64(comp_points_ids(a)),0x10000000b,"deep wide ID");
    comp_points_close(a);comp_read_close(r);return 0;
}
fn cr_bad() {
    ft_ok(!comp_read_open(0) && !comp_read_open("") && !comp_read_open("build/comp-test"),"invalid path and directory");
    ft_ok(!comp_read_open("tests/compositor/fixtures/combined.cube"),"wrong format");
    let r=comp_read_open("build/comp-test/bridge.exr");ft_require(r,"source fixture");
    let path="build/comp-test/corrupt.exr";let tmp=alloc(4096);let bytes=load64(r+40);
    let buf=alloc(bytes);bytes_copy(buf,load64(r+32),bytes);let table=buf+load64(r+64)-load64(r+32);
    let n=0;
    while n<bytes {
        let fd=comp__begin(path,tmp);
        ft_require(fd>=0 && comp__finish(path,tmp,fd,comp__write(fd,buf,n)),"truncated file");
        ft_ok(!comp_read_open(path),"truncation rejected");n=n+31;
    }
    let i=0;
    while i<5 {
        bytes_copy(buf,load64(r+32),bytes);
        if i==0 {store64(table,0);}
        if i==1 {store64(table,bytes-4);}
        if i==2 {store64(table,load64(table+8));}
        if i==3 {bytes_store32(buf+4,0x1002);}
        if i==4 {bytes_store32(buf+load64(table)+4,0xffffffff);}
        let fd=comp__begin(path,tmp);ft_require(fd>=0 && comp__finish(path,tmp,fd,comp__write(fd,buf,bytes)),"bad file");
        ft_ok(!comp_read_open(path),"unsafe offset, version or size rejected");i=i+1;
    }
    comp_read_close(r);
    ft_ok(!comp__unpack_rle("a",1,tmp,3) && !comp__unpack_rle("abc",3,tmp,1),"invalid RLE length");
    ft_eq(comp__fixed(0x7fc00000,12),0x8000000000000000,"NaN is not a fixed number");
    ft_eq(comp__fixed(0xff800000,0),0x8000000000000000,"infinite channel");
    ft_eq(comp__fixed(0x3f800000,30),1073741824,"largest fraction");
    ft_ok(!comp_points_create(0,1,1,0) && !comp_points_create(2,2,67108865,0),"point allocation bounds");
    return 0;
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("flat passes and masked replacement") {cr_flat();ft_end();}
    if ft_case("mixed compression, names and integer IDs") {cr_sparse();ft_end();}
    if ft_case("deep read, selective grade, merge and resolve") {cr_points();ft_end();}
    if ft_case("bad headers, offsets and truncated files") {cr_bad();ft_end();}
    return ft_summary();
}
