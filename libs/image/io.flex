import "codecs.flex";
import "../io/atomic.flex";

// Linux x86-64. Open nonblocking so an accidental FIFO never stalls a
// camera or preview worker. Snapshot into owned memory before parsing.
// A concurrent truncate becomes a short read, never a fault in an mmap.
fn im_load_file(c,path,orient) {
    if c<=0 {return 0;}
    if file_atomic_len(path,4095)<=0 {return im_fail(c,"Invalid image path");}
    let fd=syscall(2,path,0x80800,0,0,0,0);
    if fd<0 {return im_fail(c,"Cannot open image");}
    let info=alloc(144);let size=0;
    if info>0 {
        if !syscall(5,fd,info,0,0,0,0) && (bytes_load32(info+24)&61440)==32768 {
            size=load64(info+48);
        }
        syscall(11,info,144,0,0,0,0);
    }
    if size<8 || size>67108864 {
        syscall(3,fd,0,0,0,0,0);
        return im_fail(c,"Expected a regular image file of 8 bytes to 64 MiB");
    }
    let p=alloc(size);let at=0;
    while p>0 && at<size {
        let n=syscall(0,fd,p+at,size-at,0,0,0);
        if n>0 {at=at+n;}else if n!=-4 {at=size+1;}
    }
    syscall(3,fd,0,0,0,0,0);
    if p<=0 {return im_fail(c,"Cannot allocate image file buffer");}
    let out=0;
    if at!=size {im_fail(c,"Short read from image file");}
    else if orient {out=image_decode_oriented(c,p,size);}
    else {out=image_decode(c,p,size);}
    syscall(11,p,size,0,0,0,0);return out;
}
fn image_load(c,path) {return im_load_file(c,path,1);}
fn image_load_raw(c,path) {return im_load_file(c,path,0);}

fn im_suffix(path,n,ext,len) {
    if n<=len || load8(path+n-len-1)!=46 {return 0;}
    let i=0;
    while i<len {
        if (load8(path+n-len+i)|32)!=load8(ext+i) {return 0;}
        i=i+1;
    }
    return 1;
}
// Encode completely before opening the temporary file. The same path may
// be used as input and output and a failed save leaves the old file intact.
fn image_save(c,i,path,quality) {
    if c<=0 {return 0;}
    let n=file_atomic_len(path,4064);
    if i<=0 || n<=0 {return im_fail(c,"Invalid image or output path");}
    let b=0;
    if im_suffix(path,n,"png",3) {b=image_encode_png(c,i);}
    else if im_suffix(path,n,"jpg",3) || im_suffix(path,n,"jpeg",4) {
        b=image_encode_jpeg(c,i,quality);
    }else if im_suffix(path,n,"webp",4) {b=image_encode_webp(c,i,quality);}
    else {return im_fail(c,"Use .png, .jpg, .jpeg or .webp for output");}
    if !b {return 0;}
    let ok=file_atomic_save(path,image_blob_data(b),image_blob_size(b));
    image_blob_free(b);
    if !ok {return im_fail(c,"Cannot save image file");}
    return 1;
}
