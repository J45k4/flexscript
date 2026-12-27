import "../../compiler/native-validate.flex";
import "../../scripts/lib/host.flex";

// Exercise the real compiler output without running any modified file.
// The header words (other than entry), segment records and loader metadata
// must be exact or cross-checked against another field.
fn ev_bits(image,size,at,n) {
    let end=at+n;
    h_assert(at>=0 && end<=size,"invalid ELF test range");
    while at<end {
        let value=load8(image+at);
        let bit=1;
        while bit<256 {
            store8(image+at,value^bit);
            if nv_native(image,size) {
                h_die(h_cat3("accepted altered ELF byte ",h_int(at),h_cat(" mask ",h_int(bit))));
            }
            bit=bit<<1;
        }
        store8(image+at,value);
        at=at+1;
    }
    return 0;
}

fn ev_entry(image,size,entry,expected) {
    let saved=load64(image+24);
    store64(image+24,entry);
    h_assert(nv_native(image,size)==expected,"wrong ELF entry boundary");
    store64(image+24,saved);
    return 0;
}

// Put each truncated header at the end of a readable page. Even a rejected
// prefix must never cause a read beyond its supplied length.
fn ev_prefixes(image,size) {
    let p=alloc(8192);
    h_assert(p>0 && !syscall(10,p+4096,4096,0,0,0,0),"ELF test guard page");
    let n=0;
    while n<size && n<=792 {
        let start=p+4096-n;
        h_copy(start,image,n);
        h_assert(!nv_native(start,n),"accepted truncated ELF header");
        n=n+1;
    }
    h_assert(!nv_native(p+4096,-1) && !nv_native(p+4096,67108865),"invalid ELF size");
    h_assert(!syscall(11,p,8192,0,0,0,0),"ELF test unmap");
    return 0;
}

fn ev_image(path) {
    let mark=h_mark();
    let image=h_read(path);
    let size=h_file_size;
    h_assert(nv_native(image,size)==1,h_cat("rejected compiler output ",path));
    ev_prefixes(image,size);
    h_assert(!nv_native(image,size-1) && !nv_native(image,size+1),"incorrect ELF file extent");
    let ph=load64(image+32);
    let count=load64(image+56);
    ev_bits(image,size,0,24);
    ev_bits(image,size,32,32);
    ev_bits(image,size,ph,count*56);
    ev_entry(image,size,0,0);
    ev_entry(image,size,-1,0);
    if load8(image+16)==3 {
        let rx=ph+56;
        if count==8 {
            rx=rx+112;
            ev_bits(image,size,512,28);
            ev_bits(image,size,544,42);
            ev_bits(image,size,592,128);
            ev_bits(image,size,720,72);
            ev_bits(image,size,load64(image+ph+5*56+8),192);
        }
        let end=4096+load64(image+rx+32);
        ev_entry(image,size,4095,0);
        ev_entry(image,size,4096,1);
        ev_entry(image,size,end-1,1);
        ev_entry(image,size,end,0);
        ev_entry(image,size,load64(image+rx+56+8),0);
    }else if count==4 {
        ev_bits(image,size,size-664,42);
        ev_bits(image,size,size-616,128);
        ev_bits(image,size,ph-32,28);
        ev_bits(image,size,ph-192,160);
        ev_bits(image,size,ph-264,72);
        ev_entry(image,size,4194304+size-688,0);
    }else {
        ev_bits(image,size,24,8);
    }
    h_assert(nv_native(image,size),"ELF fixture was not restored");
    h_reset(mark);
    return 1;
}
