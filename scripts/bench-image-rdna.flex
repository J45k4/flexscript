// Compare the same denoise -> 2x -> sharpen chain with and without
// host transfers. All file I/O, setup and validation are outside the clock.
import "../libs/image/io.flex";
import "../libs/image/rdna.flex";
import "lib/host.flex";

fn ib_time(t) {
    h_assert(!syscall(228,1,t,0,0,0,0),"monotonic clock");
    return load64(t)*1000000000+load64(t+8);
}
fn ib_cpu(c,i) {
    let clean=image_denoise(c,i,10);h_assert(clean,image_error(c));
    let big=image_super_resolution(c,clean);image_free(clean);h_assert(big,image_error(c));
    let out=image_sharpen(c,big,20);image_free(big);h_assert(out,image_error(c));return out;
}
fn ib_device(g,out) {
    return image_rdna_denoise(g,10) && image_rdna_super_resolution(g,out) && image_rdna_sharpen(out,20);
}
fn ib_batch(c,i,g,out,src,mode,t,reference) {
    let start=0;let j=0;let result=0;
    // Let GPU clocks recover from the preceding CPU work. Average over
    // five consecutive frames, then verify the last output off the clock.
    while j<7 {
        image_free(result);result=0;
        if j==2 {start=ib_time(t);}
        if !mode {result=ib_cpu(c,i);}
        else {
            if mode==1 {h_assert(image_rdna_bind(g,src,image_rdna_bytes(g),image_has_alpha(i)),"Bind");}
            else {h_assert(image_rdna_upload(g,i),"Upload");}
            h_assert(ib_device(g,out),"Device filters");
            if mode==2 {result=image_rdna_read(c,out);h_assert(result,image_error(c));}
        }
        j=j+1;
    }
    let elapsed=ib_time(t)-start;
    if mode==1 {result=image_rdna_read(c,out);}
    h_assert(result && image_has_alpha(result)==image_has_alpha(reference) &&
             h_bytes(image_pixels(result),image_pixels(reference),image_rdna_bytes(out)),
             "Restoration mismatch");
    image_free(result);return elapsed/5;
}
fn ib_report(label,a,n) {
    let i=0;
    while i<n {
        let value=load64(a+8*i);let j=i;
        while j && load64(a+8*j-8)>value {store64(a+8*j,load64(a+8*j-8));j=j-1;}
        store64(a+8*j,value);i=i+1;
    }
    h_print(1,h_cat(label,h_int((load64(a+8*(n/2))+500)/1000)));return 0;
}
fn main(argc,argv) {
    h_assert(argc==3 || argc==4,"bench-image-rdna KERNELS IMAGE [ODD_RUN_COUNT]");
    let n=9;if argc==4 {n=h_number(load64(argv+24));}
    h_assert(n>=3 && n<=101 && (n&1),"Use an odd count from 3 to 101");
    let c=image_context_scalar();let i=image_load(c,load64(argv+16));h_assert(i,image_error(c));
    let w=image_width(i);let h=image_height(i);let dir=load64(argv+8);
    if !hsa_open() {h_die(hsa_error());}
    let g=image_rdna_open(dir,w,h);let out=image_rdna_open(dir,2*w,2*h);
    h_assert(g && out,"Both image sizes must fit the RDNA kernels");
    let bytes=image_rdna_bytes(g);let src=hsa_alloc_gpu(bytes);
    h_assert(src && !hsa_upload(src,image_pixels(i),bytes),"Upload resident image");
    let reference=ib_cpu(c,i);let t=h_take(16);let times=h_take(24*n);
    // Rotate batch order between rounds.
    let round=0;
    while round<n {
        let j=0;
        while j<3 {
            let mode=(round+j)%3;
            let elapsed=ib_batch(c,i,g,out,src,mode,t,reference);
            store64(times+8*(mode*n+round),elapsed);
            j=j+1;
        }
        round=round+1;
    }
    h_print(1,h_cat3("{\"device\":\"",hsa_device_name(),"\",\"width\":"));
    h_print(1,h_cat3(h_int(w),",\"height\":",h_int(h)));
    h_print(1,h_cat(",\"frames_per_batch\":5,\"batches\":",h_int(n)));
    ib_report(",\"cpu_median_us\":",times,n);
    ib_report(",\"resident_median_us\":",times+8*n,n);
    ib_report(",\"round_trip_median_us\":",times+16*n,n);h_print(1,"}\n");
    image_free(reference);image_free(i);image_context_free(c);
    hsa_free(src);image_rdna_close(out);image_rdna_close(g);hsa_close();return h_reset(0);
}
