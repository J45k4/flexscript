// Linux x86-64. All paths are under one trusted, hard-link-capable mount.
import "../../scripts/lib/host.flex";
import "../compositor/read.flex";

global farm_crc_table=0;

fn farm_ms(clock) {
    let ts=h_take(16);
    h_assert(syscall(228,clock,ts,0,0,0,0)==0,"farm clock failed");
    return load64(ts)*1000+load64(ts+8)/1000000;
}
fn farm_random() {
    let p=h_take(8);
    h_assert(syscall(318,p,8,0,0,0,0)==8,"farm getrandom failed");
    return load64(p)&0x7fffffffffffffff;
}
fn farm_sync(fd) {
    let r=syscall(74,fd,0,0,0,0,0);
    while r==-4 {r=syscall(74,fd,0,0,0,0,0);}
    return !r;
}
fn farm_sync_dir(dir) {
    let fd=syscall(2,dir,0x90000,0,0,0,0);
    h_assert(fd>=0 && farm_sync(fd),h_cat("cannot sync directory ",dir));
    h_close(fd);
    return 0;
}
fn farm_new(path) {
    // O_CLOEXEC | O_CREAT | O_EXCL | O_WRONLY, mode 0600.
    return syscall(2,path,0x800c1,384,0,0,0);
}
fn farm_stat(path) {
    let st=h_take(144);
    let r=syscall(6,path,st,0,0,0,0);
    if r==-2 {return 0;}
    h_assert(!r && (load64(st+24)&61440)==32768,h_cat("cannot stat regular file ",path));
    return st;
}
fn farm_same(a,b) {
    return a && b && load64(a)==load64(b) && load64(a+8)==load64(b+8);
}
// link() chooses one winner, even on a worker restart. A lost NFS reply
// can look like EEXIST on retransmission. Confirm identity before deciding.
fn farm_link(src,dst) {
    let r=syscall(86,src,dst,0,0,0,0);
    if !r || farm_same(farm_stat(src),farm_stat(dst)) {return 1;}
    h_assert(r==-17,h_cat("cannot publish ",dst));
    return 0;
}
fn farm_publish(path,text) {
    let tmp=h_cat3(path,".tmp-",h_int(farm_random()));
    let fd=farm_new(tmp);
    h_assert(fd>=0,h_cat("cannot create ",tmp));
    let n=h_len(text);
    let ok=h_write(fd,text,n)==n && farm_sync(fd);
    let closed=syscall(3,fd,0,0,0,0,0);
    h_assert(ok && !closed,h_cat("cannot persist ",tmp));
    let won=farm_link(tmp,path);
    syscall(87,tmp,0,0,0,0,0);
    if won {farm_sync_dir(h_dir(path));}
    return won;
}
// A missing record is normal. Access errors, partial writes and embedded
// NULs must never be treated as an empty queue or a free slot.
fn farm_record(path) {
    let fd=syscall(2,path,0xa0800,0,0,0,0);
    if fd==-2 {return 0;}
    let st=h_take(144);
    h_assert(fd>=0 && !syscall(5,fd,st,0,0,0,0) && (load64(st+24)&61440)==32768,h_cat("cannot open record ",path));
    let n=load64(st+48);
    h_assert(n>0 && n<=1024,h_cat("invalid record size ",path));
    let text=h_take(n+1);let at=0;
    while at<n {
        let r=syscall(0,fd,text+at,n-at,0,0,0);
        if r>0 {at=at+r;}else if r!=-4 {h_die(h_cat("short record ",path));}
    }
    h_close(fd);store8(text+n,0);
    h_assert(h_len(text)==n && load8(text+n-1)==10,h_cat("invalid text record ",path));
    return text;
}
fn farm_line(text,cursor,separator) {
    let a=load64(cursor);let b=a;
    while load8(text+b) && load8(text+b)!=separator {b=b+1;}
    h_assert(b>a && load8(text+b)==separator,"malformed farm record");
    store64(cursor,b+1);
    return h_slice(text+a,b-a);
}
fn farm_numbers(text,count) {
    let p=h_take(count*8);let at=h_zero(h_take(8),8);let i=0;
    while i<count {
        let sep=32;if i==count-1 {sep=10;}
        store64(p+i*8,h_number(farm_line(text,at,sep)));i=i+1;
    }
    h_assert(!load8(text+load64(at)),"trailing farm record data");
    return p;
}
fn farm_crc(data,n) {
    if !farm_crc_table {
        farm_crc_table=alloc(2048);
        h_assert(farm_crc_table>0,"CRC table allocation failed");
        let i=0;
        while i<256 {
            let c=i;let k=0;
            while k<8 {
                if c&1 {c=(c>>1)^0xedb88320;}else {c=c>>1;}
                k=k+1;
            }
            store64(farm_crc_table+i*8,c);i=i+1;
        }
    }
    let crc=0xffffffff;let i=0;
    while i<n {
        crc=(crc>>8)^load64(farm_crc_table+((crc^load8(data+i))&255)*8);i=i+1;
    }
    return crc^0xffffffff;
}
fn farm_be32(p) {
    return (load8(p)<<24)|(load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3);
}
fn farm_png_depth(depth,color) {
    if color==0 || color==3 {
        return depth==1 || depth==2 || depth==4 || depth==8 || (!color && depth==16);
    }
    return (color==2 || color==4 || color==6) && (depth==8 || depth==16);
}
// Check the PNG container, dimensions and every chunk's CRC. No image
// library, GPU or DEFLATE decoder needed on coordinator machines.
fn farm_png(p,n,w,h) {
    if n<57 || load64(p)!=0x0a1a0a0d474e5089 {return 0;}
    let at=8;let idat=0;
    while n-at>=12 {
        let size=farm_be32(p+at);let typ=p+at+4;
        if size>n-at-12 || farm_crc(typ,size+4)!=farm_be32(typ+size+4) {return 0;}
        if at==8 {
            if size!=13 || !h_bytes(typ,"IHDR",4) || farm_be32(typ+4)!=w || farm_be32(typ+8)!=h {return 0;}
            if !farm_png_depth(load8(typ+12),load8(typ+13)) || load8(typ+14) || load8(typ+15) || load8(typ+16)>1 {return 0;}
        }else if h_bytes(typ,"IHDR",4) {return 0;}
        else if h_bytes(typ,"IDAT",4) {idat=idat+size;}
        else if h_bytes(typ,"IEND",4) {return !size && at+12==n && idat>=6;}
        at=at+12+size;
    }
    return 0;
}
fn farm_exr(path,w,h,passes) {
    let r=comp_read_open(path);if !r {return 0;}
    let ok=comp_width(r)==w && comp_height(r)==h && comp_space(r)==passes-1 &&
        comp_channel_type(r,"ObjectID")==0 && comp_channel_type(r,"Material.ID")==0;
    let fields=h_args("R","G","B","A","Z","Motion.X");h_add(fields,"Motion.Y");
    h_add(fields,"N.X");h_add(fields,"N.Y");h_add(fields,"N.Z");
    h_add(fields,"Albedo.R");h_add(fields,"Albedo.G");h_add(fields,"Albedo.B");
    h_add(fields,"Direct.R");h_add(fields,"Direct.G");h_add(fields,"Direct.B");
    h_add(fields,"Indirect.R");h_add(fields,"Indirect.G");h_add(fields,"Indirect.B");
    h_add(fields,"CryptoObject00.R");h_add(fields,"CryptoObject00.G");
    h_add(fields,"CryptoObject00.B");h_add(fields,"CryptoObject00.A");
    let i=0;
    while ok && i<h_count(fields) {ok=comp_channel_type(r,h_at(fields,i))==2;i=i+1;}
    ok=ok && comp_validate_pixels(r);comp_read_close(r);return ok;
}
// Validate a completed output, optionally persist it or copy it to a
// serial merge. On success return (size, CRC32). w=0 denotes text.
fn farm_output_limit(passes) {if passes {return 2147483648;}return 536870912;}
fn farm_inspect_file(path,w,h,passes,persist,copy_to) {
    let fd=syscall(2,path,0xa0800,0,0,0,0);
    if fd<0 {return 0;}
    let st=h_take(144);
    if syscall(5,fd,st,0,0,0,0)<0 || (load64(st+24)&61440)!=32768 {h_close(fd);return 0;}
    let n=load64(st+48);
    if n<=0 || n>farm_output_limit(passes) {h_close(fd);return 0;}
    let p=syscall(9,0,n,1,2,fd,0);
    if p<0 {h_close(fd);return 0;}
    let ok=1;
    if passes {ok=farm_exr(path,w,h,passes);}
    else if w== -1 {
        // A physics cache is a size-delimited frame. The importing
        // solver additionally checks the decompressed content and topology.
        ok=n>=36 && load64(p)==0x314d49534c584c46 && load64(p+8)>0 && load64(p+8)<=536870912 &&
           load64(p+16)==n-32 && farm_be32(p+32)==0x28b52ffd;
    }else if w {ok=farm_png(p,n,w,h);}else {ok=load8(p+n-1)==10;}
    if ok && persist {ok=farm_sync(fd);}
    if ok && copy_to>=0 {ok=h_write(copy_to,p,n)==n;}
    let result=0;
    if ok {
        result=h_take(16);store64(result,n);store64(result+8,farm_crc(p,n));
    }
    syscall(11,p,n,0,0,0,0);h_close(fd);
    if result && persist {farm_sync_dir(h_dir(path));}
    return result;
}
