// Native unit tests. With arguments, act as a raw RGBA8 differential driver
// for filters.py, without involving an encoder or decoder.
import "../../libs/image/filters.flex";
import "../../scripts/lib/host.flex";

fn ft_owned(c,i,out) {
    h_assert(out,image_error(c));
    h_assert(!image_error(c) && out!=i && image_pixels(out)!=image_pixels(i) &&
             image_width(out)==image_width(i) && image_height(out)==image_height(i) &&
             image_has_alpha(out)==image_has_alpha(i) && image_stride(out)==image_stride(i),
             "owned result with identical geometry and alpha flag");
    let k=3;
    while k<load64(i+32) {
        h_assert(load8(image_pixels(out)+k)==load8(image_pixels(i)+k),"centre alpha");
        k=k+4;
    }
    return out;
}
fn ft_copy(c,i,out) {
    ft_owned(c,i,out);
    let n=load64(i+32);
    h_assert(bytes_common_prefix(image_pixels(i),image_pixels(out),n)==n,"identity result");
    return image_free(out);
}
fn ft_reject(c,bad) {
    h_assert(!bad && image_error(c),"invalid input must return zero and set an error");
    im_ok(c);
    return 0;
}
fn ft_validation(c) {
    let i=image_create(c,2,1,1);h_assert(i,"validation fixture");
    let src=image_pixels(i);store64(src,0x0405060700010203);
    let buf=h_take(2048);bytes_fill(buf,51,2048);
    h_assert(!image_histogram(0,0,buf) && !image_histogram(i,-1,buf) &&
             !image_histogram(i,5,buf) && !image_histogram(i,0,0) &&
             !image_histogram(i,1,src) && !image_histogram(i,4,i) &&
             load64(src)==0x0405060700010203 && load8(buf)==51,"bad histogram arguments");
    h_assert(!image_grayscale(0,i) && !image_otsu(0,0) && image_otsu_level(0,i)==-1,
             "null context");
    ft_reject(c,image_grayscale(c,0));
    ft_reject(c,image_otsu(c,0));
    store64(i+16,4);ft_reject(c,image_equalize(c,i));store64(i+16,8);
    store64(i+32,9);ft_reject(c,image_median(c,i,0));store64(i+32,8);
    store64(i,40000001);ft_reject(c,image_gaussian(c,i,0));store64(i,2);
    ft_reject(c,image_threshold(c,i,-1));ft_reject(c,image_threshold(c,i,256));
    ft_reject(c,image_adaptive_threshold(c,i,0,0));ft_reject(c,image_adaptive_threshold(c,i,64,0));
    ft_reject(c,image_adaptive_threshold(c,i,1,-256));ft_reject(c,image_adaptive_threshold(c,i,1,256));
    ft_reject(c,image_sharpen(c,i,-1));ft_reject(c,image_sharpen(c,i,257));
    bytes_fill(buf,0,2048);
    ft_reject(c,image_convolve(c,i,0,1,1,0));
    ft_reject(c,image_convolve(c,i,buf,0,1,0));ft_reject(c,image_convolve(c,i,buf,2,1,0));
    ft_reject(c,image_convolve(c,i,buf,17,1,0));ft_reject(c,image_convolve(c,i,buf,1,0,0));
    ft_reject(c,image_convolve(c,i,buf,1,-1,0));ft_reject(c,image_convolve(c,i,buf,1,16777217,0));
    ft_reject(c,image_convolve(c,i,buf,1,1,-65536));ft_reject(c,image_convolve(c,i,buf,1,1,65536));
    store64(buf+224*8,-32769);
    ft_reject(c,image_convolve(c,i,buf,15,1,0));store64(buf+224*8,32769);
    ft_reject(c,image_convolve(c,i,buf,15,1,0));store64(buf,-9223372036854775807-1);
    ft_reject(c,image_convolve(c,i,buf,1,1,0));
    ft_reject(c,image_morphology(c,i,-1,0));ft_reject(c,image_morphology(c,i,4,0));
    ft_reject(c,image_morphology(c,i,0,-1));ft_reject(c,image_morphology(c,i,1,64));
    ft_reject(c,image_gaussian(c,i,-1));ft_reject(c,image_gaussian(c,i,12));
    ft_reject(c,image_box_blur(c,i,-1));ft_reject(c,image_box_blur(c,i,64));
    ft_reject(c,image_median(c,i,-1));ft_reject(c,image_median(c,i,8));
    ft_reject(c,image_bilateral(c,i,-1,1,1));ft_reject(c,image_bilateral(c,i,8,1,1));
    ft_reject(c,image_bilateral(c,i,0,0,1));ft_reject(c,image_bilateral(c,i,0,256,1));
    ft_reject(c,image_bilateral(c,i,1,1,0));ft_reject(c,image_bilateral(c,i,1,1,256));
    ft_reject(c,image_unsharp_mask(c,i,12,0,0));ft_reject(c,image_unsharp_mask(c,i,1,1025,0));
    ft_reject(c,image_unsharp_mask(c,i,1,-1,0));ft_reject(c,image_unsharp_mask(c,i,1,0,256));
    ft_reject(c,image_unsharp_mask(c,i,1,0,-1));
    h_assert(!image_threshold(c,i,999) && image_error(c),"set stale error");
    ft_copy(c,i,image_sharpen(c,i,0));ft_copy(c,i,image_gaussian(c,i,0));
    ft_copy(c,i,image_box_blur(c,i,0));ft_copy(c,i,image_median(c,i,0));
    ft_copy(c,i,image_bilateral(c,i,0,1,1));ft_copy(c,i,image_unsharp_mask(c,i,4,0,0));
    let op=0;
    while op<=3 {ft_copy(c,i,image_morphology(c,i,op,0));op=op+1;}
    h_assert(load64(src)==0x0405060700010203,"validation never writes input");
    return image_free(i);
}
fn ft_tone(c) {
    let i=image_create(c,4,1,1);h_assert(i,"tone fixture");
    let src=image_pixels(i);
    bytes_store32(src,0x000000ff);bytes_store32(src+4,0x6400ff00);
    bytes_store32(src+8,0x80ff0000);bytes_store32(src+12,0xffffffff);
    let out=ft_owned(c,i,image_grayscale(c,i));let p=image_pixels(out);
    h_assert(bytes_load32(p)==0x004d4d4d && bytes_load32(p+4)==0x64959595 &&
             bytes_load32(p+8)==0x801d1d1d && bytes_load32(p+12)==0xffffffff,
             "grayscale primary colours, including transparent red");
    image_free(out);
    out=ft_owned(c,i,image_threshold(c,i,77));p=image_pixels(out);
    h_assert(bytes_load32(p)==0x00ffffff && bytes_load32(p+8)==0x80000000,
             "threshold is inclusive");
    image_free(out);
    let bins=h_take(2048+96);bytes_fill(bins,255,2048);
    h_assert(image_histogram(i,IMAGE_LUMA,bins) && load64(bins)==0 && load64(bins+77*8)==1 &&
             load64(bins+149*8)==1 && load64(bins+29*8)==1 && load64(bins+255*8)==1,
             "luma histogram overwrites all bins");
    h_assert(image_histogram(i,IMAGE_RED,bins) && load64(bins)==2 && load64(bins+255*8)==2,
             "red histogram");
    h_assert(image_histogram(i,IMAGE_ALPHA,bins) && load64(bins)==1 && load64(bins+100*8)==1,
             "alpha histogram");
    bytes_fill(src,10,8);bytes_fill(src+8,20,4);bytes_fill(src+12,30,4);
    out=ft_owned(c,i,image_equalize(c,i));p=image_pixels(out);
    h_assert(load8(p)==0 && load8(p+4)==0 && load8(p+8)==128 && load8(p+12)==255,
             "CDF_min and half-up equalization");
    image_free(out);
    h_assert(image_otsu_level(c,i)==11,"Otsu first optimal threshold");
    bytes_fill(src,37,16);
    h_assert(image_otsu_level(c,i)==128,"flat image Otsu fallback");
    ft_copy(c,i,image_equalize(c,i));
    // Synthetic 40-megapixel histograms exercise scores beyond 64 bits.
    bytes_fill(bins,0,2048);
    store64(bins,19999999);store64(bins+127*8,1);store64(bins+128*8,1);store64(bins+255*8,19999999);
    h_assert(im_filter_otsu(bins,40000000,bins+2048)==128,"wide Otsu products");
    store64(bins,19000000);store64(bins+127*8,1000000);
    store64(bins+128*8,1000000);store64(bins+255*8,19000000);
    h_assert(im_filter_otsu(bins,40000000,bins+2048)==1,"wide Otsu exact tie");
    // At levels 1 and 128 the scores round to the same binary64 number.
    // The second score is larger by exactly 32258/20000001.
    bytes_fill(bins,0,2048);
    store64(bins,19999999);store64(bins+127*8,1);store64(bins+254*8,20000000);
    h_assert(im_filter_otsu(bins,40000000,bins+2048)==128,"Otsu near tie");
    return image_free(i);
}
fn ft_spatial(c) {
    let i=image_create(c,2,1,1);h_assert(i,"convolution fixture");
    let src=image_pixels(i);
    bytes_store32(src,0x01050505);bytes_store32(src+4,0x02060606);
    let k=h_take(72);bytes_fill(k,0,72);store64(k+5*8,1);
    let out=ft_owned(c,i,image_convolve(c,i,k,3,1,0));
    h_assert(load8(image_pixels(out))==6 && load8(image_pixels(out)+4)==6 && load64(k+5*8)==1,
             "correlation direction, clamped border and immutable kernel");
    image_free(out);store64(k,-1);
    out=ft_owned(c,i,image_convolve(c,i,k,1,2,50));
    h_assert(load8(image_pixels(out))==47,"negative half tie rounds away before bias");
    image_free(out);store64(k,1);
    out=ft_owned(c,i,image_convolve(c,i,k,1,2,50));
    h_assert(load8(image_pixels(out))==53,"positive half tie rounds away before bias");
    image_free(out);
    out=ft_owned(c,i,image_sharpen(c,i,128));
    h_assert(load8(image_pixels(out))==5 && load8(image_pixels(out)+4)==7,"Q8 cross response");
    image_free(out);image_free(i);
    i=image_create(c,3,3,1);h_assert(i,"impulse fixture");
    src=image_pixels(i);bytes_store32(src+16,0x7fffffff);
    out=ft_owned(c,i,image_gaussian(c,i,1));let p=image_pixels(out);
    h_assert(load8(p)==16 && load8(p+4)==32 && load8(p+16)==64,"binomial impulse");
    image_free(out);
    out=ft_owned(c,i,image_box_blur(c,i,1));
    h_assert(load8(image_pixels(out))==28 && load8(image_pixels(out)+16)==28,"box impulse");
    image_free(out);
    ft_copy(c,i,image_adaptive_threshold(c,i,1,0));
    out=ft_owned(c,i,image_median(c,i,1));
    h_assert(bytes_load32(image_pixels(out)+16)==0x7f000000,"median removes impulse");
    image_free(out);
    ft_copy(c,i,image_bilateral(c,i,1,1,10));
    let op=0;
    while op<4 {
        out=ft_owned(c,i,image_morphology(c,i,op,1));
        let j=0;
        while j<9 {
            h_assert((bytes_load32(image_pixels(out)+4*j)&0xffffff)==(op&1)*0xffffff,
                     "square erosion, dilation, opening and closing");
            j=j+1;
        }
        image_free(out);op=op+1;
    }
    h_assert(bytes_load32(src+16)==0x7fffffff && !bytes_load32(src),"unchanged impulse");
    return image_free(i);
}

// Count the whole address space, including untouched leaked mmap pages.
// The probe itself uses a preallocated buffer and makes no allocations.
fn ft_pages(buffer) {
    let fd=syscall(2,"/proc/self/statm",0,0,0,0,0);
    h_assert(fd>=0,"cannot open process memory statistics");
    let n=syscall(0,fd,buffer,64,0,0,0);h_close(fd);
    let pages=0;let j=0;
    while j<n && load8(buffer+j)>=48 && load8(buffer+j)<=57 {
        pages=pages*10+load8(buffer+j)-48;j=j+1;
    }
    h_assert(pages>0,"invalid process memory statistics");
    return pages;
}
fn ft_workspace(c) {
    let i=image_create(c,256,128,0);h_assert(i,"workspace fixture");
    bytes_fill(image_pixels(i),255,256*128*4);
    let buffer=h_take(64);let saved=h_take(16);let limit=h_take(16);
    let k=h_take(8);store64(k,1);
    let before=ft_pages(buffer);
    // On Linux x86-64, leave space for the first 128 KiB scratch image
    // and its tables, then force allocation of the result pixels to fail.
    h_assert(syscall(97,9,saved,0,0,0,0)==0,"read soft address-space limit");
    store64(limit,before*4096+147456);store64(limit+8,load64(saved+8));
    h_assert(syscall(160,9,limit,0,0,0,0)==0,"limit address space");
    ft_reject(c,image_gaussian(c,i,11));ft_reject(c,image_morphology(c,i,IMAGE_CLOSE,63));
    h_assert(ft_pages(buffer)==before,"release workspace after output allocation failure");
    store64(limit,before*4096);
    h_assert(syscall(160,9,limit,0,0,0,0)==0,"deny new allocations");
    ft_reject(c,image_grayscale(c,i));ft_reject(c,image_equalize(c,i));
    ft_reject(c,image_median(c,i,2));ft_reject(c,image_gaussian(c,i,2));
    ft_reject(c,image_convolve(c,i,k,1,1,0));ft_reject(c,image_box_blur(c,i,2));
    ft_reject(c,image_bilateral(c,i,1,1,1));ft_reject(c,image_otsu(c,i));
    h_assert(syscall(160,9,saved,0,0,0,0)==0,"restore address-space limit");
    let repeat=0;
    while repeat<3 {
        ft_copy(c,i,image_gaussian(c,i,11));ft_copy(c,i,image_box_blur(c,i,63));
        ft_copy(c,i,image_morphology(c,i,IMAGE_OPEN,63));ft_copy(c,i,image_median(c,i,7));
        ft_copy(c,i,image_bilateral(c,i,2,10,20));ft_copy(c,i,image_convolve(c,i,k,1,1,0));
        ft_copy(c,i,image_equalize(c,i));ft_copy(c,i,image_otsu(c,i));
        ft_copy(c,i,image_unsharp_mask(c,i,2,128,10));repeat=repeat+1;
    }
    h_assert(ft_pages(buffer)==before,"release output pixels and temporary storage");
    return image_free(i);
}
// A row at the full pixel limit exercises large counts, clamped duplicated
// rows, transposed column sums and many wraps of the monotone queue.
fn ft_large(c) {
    let i=image_create(c,40000000,1,1);h_assert(i,"40 MP fixture");
    let src=image_pixels(i);bytes_fill(src+80000000,255,80000000);
    h_assert(image_otsu_level(c,i)==1,"40 MP Otsu");
    let bins=h_take(2048);
    h_assert(image_histogram(i,IMAGE_ALPHA,bins) && load64(bins)==20000000 &&
             load64(bins+2040)==20000000,"40 MP histogram");
    ft_copy(c,i,image_equalize(c,i));
    let out=image_box_blur(c,i,63);h_assert(out,image_error(c));
    let edge=image_pixels(out)+80000000;
    h_assert(bytes_load32(edge-4)==0x007e7e7e && bytes_load32(edge)==0xff818181,
             "40 MP box mean on either side of the step");
    image_free(out);
    out=image_morphology(c,i,IMAGE_DILATE,63);h_assert(out,image_error(c));
    edge=image_pixels(out)+80000000;
    h_assert(bytes_load32(edge-63*4)==0x00ffffff && bytes_load32(edge-64*4)==0,
             "40 MP dilation stops at radius 63");
    image_free(out);return image_free(i);
}

fn ft_signed(s) {
    if load8(s)==45 {return -h_number(s+1);}
    return h_number(s);
}
// Alternate left and right alignment so out-of-bounds reads cross an
// inaccessible page at either end. Both pixels and kernels are read-only.
fn ft_guard(data,n,right) {
    let size=(n+4095)/4096*4096;let base=alloc(size+8192);
    h_assert(base>0 && syscall(10,base,4096,0,0,0,0)==0 &&
             syscall(10,base+4096+size,4096,0,0,0,0)==0,"guard pages");
    let p=base+4096+right*(size-n);bytes_copy(p,data,n);
    h_assert(syscall(10,base+4096,size,1,0,0,0)==0,"protect read-only input");
    return p;
}
fn ft_unguard(p,n) {
    let base=(p& -4096)-4096;
    return syscall(11,base,(n+4095)/4096*4096+8192,0,0,0,0);
}
fn ft_probe(c,argv) {
    let op=load64(argv+8);let w=h_number(load64(argv+16));let h=h_number(load64(argv+24));
    let alpha=h_number(load64(argv+32));let a=ft_signed(load64(argv+40));
    let b=ft_signed(load64(argv+48));let d=ft_signed(load64(argv+56));
    let raw=h_read(load64(argv+64));let n=w*h*4;
    h_assert(im_valid(w,h) && h_file_size>=n,"raw filter input");
    let i=image_create(c,w,h,alpha);h_assert(i,image_error(c));
    let original=image_pixels(i);let guarded=ft_guard(raw,n,w&1);
    store64(i+24,guarded);
    h_assert(syscall(10,i,48,1,0,0,0)==0,"protect source descriptor");
    let out=0;let result=0;let size=0;
    if h_equal(op,"grayscale") {out=image_grayscale(c,i);}
    else if h_equal(op,"threshold") {out=image_threshold(c,i,a);}
    else if h_equal(op,"adaptive") {out=image_adaptive_threshold(c,i,a,b);}
    else if h_equal(op,"otsu") {out=image_otsu(c,i);}
    else if h_equal(op,"level") {
        size=8;result=h_take(size);store64(result,image_otsu_level(c,i));
    }else if h_equal(op,"histogram") {
        size=2048;result=h_take(size);bytes_fill(result,73,size);
        h_assert(image_histogram(i,a,result),"histogram probe");
    }else if h_equal(op,"equalize") {out=image_equalize(c,i);}
    else if h_equal(op,"convolve") {
        h_assert(a>0 && a<=15 && h_file_size==n+8*a*a,"kernel data");
        let k=ft_guard(raw+n,8*a*a,w&1);
        out=image_convolve(c,i,k,a,b,d);
        h_assert(bytes_common_prefix(k,raw+n,8*a*a)==8*a*a,"kernel is immutable");
        ft_unguard(k,8*a*a);
    }else if h_equal(op,"sharpen") {out=image_sharpen(c,i,a);}
    else if h_equal(op,"gaussian") {out=image_gaussian(c,i,a);}
    else if h_equal(op,"box") {out=image_box_blur(c,i,a);}
    else if h_equal(op,"unsharp") {out=image_unsharp_mask(c,i,a,b,d);}
    else if h_equal(op,"bilateral") {out=image_bilateral(c,i,a,b,d);}
    else if h_equal(op,"median") {out=image_median(c,i,a);}
    else if h_equal(op,"morphology") {out=image_morphology(c,i,a,b);}
    else {h_die("unknown filter probe");}
    if !result {
        ft_owned(c,i,out);
        result=image_pixels(out);size=n;
    }
    h_assert(bytes_common_prefix(image_pixels(i),raw,n)==n,"immutable input image");
    h_assert(syscall(10,i,48,3,0,0,0)==0,"restore source descriptor");
    store64(i+24,original);ft_unguard(guarded,n);
    image_free(i);
    h_assert(h_write(1,result,size)==size,"filter result after input release");
    image_free(out);
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let c=image_context_scalar();h_assert(c,"image context");
    if argc==9 {ft_probe(c,argv);}
    else if argc==2 && h_equal(load64(argv+8),"--memory") {
        ft_workspace(c);
        h_print(1,"PASS image filter allocation failures and repeated workspace cleanup\n");
    }else if argc==2 && h_equal(load64(argv+8),"--large") {
        ft_large(c);
        h_print(1,"PASS image filters at the 40-megapixel limit\n");
    }else {
        h_assert(argc==1,"filters [--memory | --large | OP WIDTH HEIGHT ALPHA A B D RAW]");
        ft_validation(c);ft_tone(c);ft_spatial(c);
        h_print(1,"PASS native image filter bounds, ownership, alpha and known outputs\n");
    }
    image_context_free(c);h_reset(0);return 0;
}
