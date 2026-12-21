// Regrade without rebuilding a pass list. Preserve the original window,
// header, channel types and auxiliary samples bit-for-bit. Only the R/G/B
// values selected by the optional write mask are replaced. RGB is already
// blended and must use the source's linear primaries.
import "read.flex";

fn comp__replace_lane(row,channel,w,rgb,mask,shift) {
    let dst=row+w*load64(channel+16);let n=load64(channel+24);let x=0;
    while x<w*8 {
        if !mask || load64(mask+x) {
            let bits=comp__float((load64(rgb+x)>>shift)&65535,12);
            if n==2 {
                let v=gpu_f32_to_f16_bits(bits);store8(dst,v);store8(dst+1,v>>8);
            }else {bytes_store32(dst,bits);}
        }
        dst=dst+n;x=x+8;
    }
    return 1;
}

// A failed compression attempt can always fall back to the raw chunk.
// OpenEXR uses unpacked data when the packed and raw sizes are equal.
fn comp__encode_chunk(r,row,n,cap,compress) {
    let dst=row+cap*2;let codec=load64(r+72);let used=0;
    if codec==1 {
        used=comp__rle(row+8,n,row+cap,dst+8);
    }else if compress {
        comp__predict(row+8,n,row+cap);store64(dst,n);
        if !ffi_call_i32(compress,dst+8,dst,row+cap,n,4,0) && load64(dst)<n {used=load64(dst);}
    }
    if !used {bytes_store32(row+4,n);return row;}
    bytes_store32(dst,bytes_load32(row));bytes_store32(dst+4,used);
    return dst;
}
fn comp_replace_rgb(r,path,rgb,mask) {
    if !r || comp_is_deep(r) || rgb<=0 || mask<0 ||
        comp_channel_type(r,"R")<1 || comp_channel_type(r,"G")<1 || comp_channel_type(r,"B")<1 {return 0;}
    let red=comp__find(r,"R");let green=comp__find(r,"G");let blue=comp__find(r,"B");
    let h=comp_height(r);let w=comp_width(r);let lines=load64(r+120);
    let stride=w*load64(r+56);let count=(h+lines-1)/lines;
    let header=load64(r+64)-load64(r+32);let cap=8+lines*stride;
    let size=4096+count*8+cap*3;
    let tmp=alloc(size);if tmp<=0 {return 0;}
    let table=tmp+4096;let row=table+count*8;
    let compress=0;
    if load64(r+144) {compress=ffi_symbol(load64(r+144),"compress2");}
    let fd=comp__begin(path,tmp);let ok=0;
    if fd>=0 {
        ok=comp__write(fd,load64(r+32),header+count*8);
        let pos=header+count*8;let i=0;
        while i<count && ok {
            let index=i;if comp_line_order(r) {index=count-1-i;}
            let y=index*lines;
            let rows=lines;if y+rows>h {rows=h-y;}
            let src=comp__line(r,y);
            if !src {ok=0;}else {
                let n=rows*stride;bytes_copy(row+8,src,n);
                let j=0;
                while j<rows {
                    let out=row+8+j*stride;let offset=(y+j)*w*8;
                    let key=0;if mask {key=mask+offset;}
                    comp__replace_lane(out,red,w,rgb+offset,key,0);
                    comp__replace_lane(out,green,w,rgb+offset,key,16);
                    comp__replace_lane(out,blue,w,rgb+offset,key,32);
                    j=j+1;
                }
                bytes_store32(row,y+comp_origin_y(r));
                let chunk=comp__encode_chunk(r,row,n,cap,compress);
                let bytes=8+bytes_load32(chunk+4);
                store64(table+index*8,pos);pos=pos+bytes;
                ok=comp__write(fd,chunk,bytes);i=i+1;
            }
        }
        if ok {ok=syscall(8,fd,header,0,0,0,0)==header && comp__write(fd,table,count*8);}
        ok=comp__finish(path,tmp,fd,ok);
    }
    comp__release(tmp,size);return ok;
}
