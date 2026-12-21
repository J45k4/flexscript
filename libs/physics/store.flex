// Versioned Zstandard envelope for a trusted simulation job. The content
// checksum catches damage in storage. It does not authenticate a worker.
import "../compress/zstd.flex";
import "../io/atomic.flex";

fn sim_checksum(p,n) {
    let x=alloc(80);if x<=0 {return 0;}
    fz_xreset(x);fz_xupdate(x,p,n);let sum=fz_xdigest(x);
    syscall(11,x,80,0,0,0,0);return sum;
}
fn sim_store(path,p,n) {
    if p<=0 || n<1 || n>536870912 {return 0;}
    let size=zstd_compress_bound(n);if size<1 {return 0;}
    let dst=alloc(size+32);if dst<=0 {return 0;}
    let enc=zstd_encoder_open();let ok=0;
    if enc {
        let count=zstd_compress(enc,dst+32,size,p,n);zstd_encoder_close(enc);
        if count>0 {
            store64(dst,0x314d49534c584c46);store64(dst+8,n);
            store64(dst+16,count);store64(dst+24,sim_checksum(p,n));
            ok=file_atomic_save(path,dst,count+32);
        }
    }
    syscall(11,dst,size+32,0,0,0,0);return ok;
}
fn sim_release(p) {
    if p>0 {syscall(11,p-8,load64(p-8)+8,0,0,0,0);}
    return 0;
}
fn sim_bytes(p) {if p<=0 {return 0;}return load64(p-8);}
fn sim_unpack(src,bytes,limit) {
    if !src || bytes<33 || limit<1 || limit>536870912 ||
       load64(src)!=0x314d49534c584c46 || load64(src+16)!=bytes-32 {return 0;}
    let n=load64(src+8);if n<1 || n>limit || bytes-32>zstd_compress_bound(n) {return 0;}
    let p=alloc(n+8);if p<=0 {return 0;}store64(p,n);
    let dec=zstd_decoder_open(8388608);let ok=0;
    if dec {
        ok=zstd_decompress(dec,p+8,n,src+32,bytes-32)==n && sim_checksum(p+8,n)==load64(src+24);
        zstd_decoder_close(dec);
    }
    if !ok {return sim_release(p+8);}return p+8;
}
fn sim_load(path,limit) {
    if file_atomic_len(path,4095)<1 || limit<1 || limit>536870912 {return 0;}
    let st=alloc(144);if st<=0 {return 0;}
    let fd=syscall(2,path,0x80800,0,0,0,0);let p=0;
    if fd>=0 {
        if !syscall(5,fd,st,0,0,0,0) && (bytes_load32(st+24)&61440)==32768 {
            let bytes=load64(st+48);
            if bytes>=33 && bytes<=32+zstd_compress_bound(limit) {
                let src=syscall(9,0,bytes,1,2,fd,0);
                if src>0 {
                    p=sim_unpack(src,bytes,limit);
                    syscall(11,src,bytes,0,0,0,0);
                }
            }
        }
        syscall(3,fd,0,0,0,0,0);
    }
    syscall(11,st,144,0,0,0,0);return p;
}
