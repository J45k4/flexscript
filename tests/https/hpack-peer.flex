// Binary driver for hpack.py. Requests and replies use two big-endian
// words (operation, length) and one word (length) respectively. Keep the
// same decoder across blocks to exercise the compression context.
import "../../libs/http2/hpack.flex";

fn hpp_io(fd,p,n) {
    while n>0 {
        let r=syscall(fd,fd,p,n,0,0,0);
        if r>0 {p=p+r;n=n-r;} else if r!= -4 {return 0;}
    }
    return 1;
}

fn hpp_decode(h,p,n,out) {
    if !hpack_decode(h,p,n) {return -1;}
    cr_store32be(out,load64(h+8));
    cr_store32be(out+4,load64(h+16));
    cr_store32be(out+8,load64(h+24));
    let at=12;let i=0;
    while i<hpack_count(h) {
        let nn=hpack_name_size(h,i);let vn=hpack_value_size(h,i);
        cr_store32be(out+at,nn);cr_store32be(out+at+4,vn);
        cr_copy(out+at+8,hpack_name(h,i),nn);
        cr_copy(out+at+8+nn,hpack_value(h,i),vn);
        at=at+8+nn+vn;i=i+1;
    }
    return at;
}

fn hpp_encode(p,n,out) {
    let at=0;let used=0;
    while at<n {
        if n-at<12 {return -1;}
        let nn=cr_load32be(p+at);let vn=cr_load32be(p+at+4);
        let flag=cr_load32be(p+at+8);
        at=at+12;
        if nn+vn>n-at {return -1;}
        let m=hpack_encode_field(out+used,262144-used,p+at,nn,p+at+nn,vn,flag);
        if m<0 {return -1;}
        used=used+m;at=at+nn+vn;
    }
    return used;
}

fn main() {
    let h=hpack_new(4096);
    let w=cr_alloc(524296);
    if !h || !w {return 1;}
    let p=w+8;let out=p+262144;
    while hpp_io(0,w,8) {
        let op=cr_load32be(w);let n=cr_load32be(w+4);
        if op==0 {
            hpack_free(h);
            return cr_free(w,524296);
        }
        if n>262144 || !hpp_io(0,p,n) {return 2;}
        let result=0;
        if op==1 {result=hpp_decode(h,p,n,out);}
        else if op==2 {result=hpp_encode(p,n,out);}
        else if op==3 && (!n || n==4) {
            let limit=4096;
            if n {limit=cr_load32be(p);}
            hpack_free(h);h=hpack_new(limit);
            if !h {return 3;}
        } else {return 4;}
        cr_store32be(w,result);
        if !hpp_io(1,w,4) || (result>0 && !hpp_io(1,out,result)) {return 5;}
    }
    return 6;
}
