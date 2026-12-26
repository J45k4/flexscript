// Allocate independent storage for the picture being decoded. Keep the
// reference set unchanged until its entire successor has been validated.
fn hevc_close(b) {
    if b>0 {
        if load64(b+480)>0 {syscall(11,load64(b+480),load64(b+488),0,0,0,0);}
        if load64(b+248)>0 {syscall(11,load64(b+248),load64(b+256),0,0,0,0);}
        syscall(11,b,HEVC_STATE_BYTES,0,0,0,0);
    }
    return 0;
}
fn hevc_open(config,n,w,h) {
    if config<=0 || n<23 || n>1048576 || w<1 || h<1 || w>16384 || h>16384 ||
       w*h>16777216 || ((w|h)&1) {return 0;}
    let b=alloc(HEVC_STATE_BYTES);if b<=0 {return 0;}
    store64(b+32,w);store64(b+40,h);
    let p=alloc(n);if p<=0 {return hevc_close(b);}
    store64(b+248,p);store64(b+256,n);bytes_copy(p,config,n);
    let tmp=alloc(n);if tmp<=0 {return hevc_close(b);}
    let ok=hevc_config(b,p,n,tmp);syscall(11,tmp,n,0,0,0,0);
    if !ok {return hevc_close(b);}
    let pixels=hevc_width(b)*hevc_height(b);
    let size=1<<hevc_ctb_log(b);
    let cols=(hevc_width(b)+size-1)/size;let rows=(hevc_height(b)+size-1)/size;
    let slots=load64(b+160)+1;
    let bytes=slots*4*pixels+pixels/2+cols*rows*256+3*pixels;
    if bytes>536870912 {return hevc_close(b);}
    p=alloc(bytes);if p<=0 {return hevc_close(b);}
    store64(b+480,p);store64(b+488,bytes);
    let i=0;
    while i<slots {store64(b+1024+32*i,p);p=p+4*pixels;i=i+1;}
    store64(b+504,p);store64(b+512,p+pixels/2);
    store64(b+520,p+pixels/2+cols*rows*256);
    store64(b+528,pixels);store64(b+536,cols);store64(b+544,rows);
    return b;
}
fn hevc_current(b) {
    let i=0;
    while i<=load64(b+160) {
        let slot=b+1024+32*i;
        if !load64(slot+16) {
            store64(b+496,slot);
            let pixels=load64(b+528);
            bytes_fill(load64(b+504),0,pixels/2);
            let mv=load64(slot)+pixels*3;let end=mv+pixels;
            while mv<end {
                store64(mv,2147483647);store64(mv+8,2147483647);mv=mv+16;
            }
            return 1;
        }
        i=i+1;
    }
    return 0;
}
fn hevc_find_ref(b,poc) {
    let i=0;
    while i<=load64(b+160) {
        let slot=b+1024+32*i;
        if load64(slot+16) && load64(slot+8)==poc {return slot;}
        i=i+1;
    }
    return 0;
}
// Make the two default lists from short-term pictures used by this slice.
// L0 visits the past first, L1 the future first, each nearest to farthest.
// +24 is provisional. The valid flag at +16 survives a failed sample.
fn hevc_lists(b,set) {
    let i=0;
    while i<=load64(b+160) {store64(b+1048+32*i,0);i=i+1;}
    let count=0;let neg=0;i=0;
    while i<load64(set) {
        let d=load64(set+8+16*i);
        let slot=hevc_find_ref(b,hevc_poc(b)+d);
        if slot {store64(slot+24,1);}
        if load64(set+16+16*i) {
            if !slot {return -1;}
            store64(b+1600+8*count,slot);
            count=count+1;if d<0 {neg=neg+1;}
        }
        i=i+1;
    }
    i=0;
    while i<count {
        store64(b+1728+8*i,load64(b+1600+8*((neg+i)%count)));
        i=i+1;
    }
    return count;
}
fn hevc_is_reference(nal) {return nal>=16 || (nal&1);}
fn hevc_commit(b,nal,tid) {
    let i=0;
    while i<=load64(b+160) {
        let slot=b+1024+32*i;store64(slot+16,load64(slot+24));i=i+1;
    }
    if hevc_is_reference(nal) {
        let slot=load64(b+496);
        store64(slot+8,hevc_poc(b));store64(slot+16,1);
        if !tid && (nal<6 || nal>9) {store64(b+552,hevc_poc(b));}
    }
    store64(b+560,1);
    return 1;
}
fn hevc_output(b) {return hevc_output_into(b,load64(b+520));}
// Main pictures share the 16-bit decoder layout with Main 10. Compact
// four low bytes at a time without ever reading across a cropped row.
fn hevc_pack4(v) {
    let pairs=(v|(v>>8))&0x0000ffff0000ffff;
    return (pairs|(pairs>>16))&0xffffffff;
}
fn hevc_output_into(b,out) {
    let dst=out;let c=0;
    while c<3 {
        let shift=c!=0;
        let w=load64(b+32)>>shift;let h=load64(b+40)>>shift;
        let src=hevc_dst(b,c,load64(b+192)>>shift,load64(b+200)>>shift);
        let stride=2*hevc_stride(b,c);
        if hevc_depth(b)==10 {
            while h {bytes_copy(dst,src,2*w);dst=dst+2*w;src=src+stride;h=h-1;}
        }else {
            while h {
                let x=0;
                while x+8<=w {
                    let a=hevc_pack4(load64(src+2*x));let d=hevc_pack4(load64(src+2*x+8));
                    store64(dst+x,a|(d<<32));x=x+8;
                }
                while x<w {store8(dst+x,load8(src+2*x));x=x+1;}
                dst=dst+w;src=src+stride;h=h-1;
            }
        }
        c=c+1;
    }
    return out;
}
