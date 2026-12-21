import "../../libs/render/learned/learned.flex";
import "../../libs/render/rdna_film/device.flex";

fn check_pattern(model,w,h,mode) {
    let n=w*h;let bytes=n*8;let mark=h_mark();
    let input=h_take(bytes);let guides=h_zero(h_take(5*bytes),5*bytes);
    let output=h_take(bytes+16);let verify=h_take(5*bytes);
    let i=0;
    while i<n {
        let c=0xffff0000ffff;let id=1;let normal=16384<<32;let mat=0x100010001000;
        let depth=200000;
        if i%w>=w/2 {
            c=0x0000ffff0000;
            if mode==1 {id=2;}
            if mode==2 {normal=49152<<32;}
            if mode==3 {mat=0;}
            if mode==4 {depth=600000;}
        }
        if mode==5 || mode==6 {
            let hash=(i*6364136223846793005+1442695040888963407);
            c=(hash^(hash>>19))&0xffffffffffff;
            if i%13==0 || mode==5 {depth=0;}
            if i%17==0 {id=3;}
            if i%7==0 {normal=(16300<<32)|65500;}
        }
        let p=guides+i*8;
        store64(input+i*8,c);
        store64(p,depth);store64(p+bytes,normal);store64(p+2*bytes,mat);
        store64(p+3*bytes,id);store64(p+4*bytes,0x87654321+i);
        i=i+1;
    }
    let in=film_upload(input,bytes);let gpu=film_upload(guides,5*bytes);
    h_zero(output,bytes+16);
    store64(output,0x76543210);store64(output+bytes+8,0x12345678);
    let dst=film_upload(output,bytes+16);
    h_assert(!learned_apply(model,in,in,gpu,w,h),"in-place must fail");
    if n>1 {h_assert(!learned_apply(model,in,in+8,gpu,w,h),"partial overlap must fail");}
    h_assert(!learned_apply(model,in,gpu+bytes,gpu,w,h),"guide overlap must fail");
    h_assert(!learned_apply(model,in,dst,gpu,0,h),"empty image must fail");
    h_assert(!learned_apply(model,in,dst,gpu,8193,1),"row too wide");
    h_assert(!learned_apply(model,in,dst,gpu,8192,8192),"oversized image must fail");
    h_assert(!learned_apply(model,in,dst,0,w,h),"missing guides must fail");
    h_assert(learned_apply(model,in,dst+8,gpu,w,h),"GPU inference");
    film_check(hsa_download(output,dst,bytes+16));
    h_assert(load64(output)==0x76543210 && load64(output+bytes+8)==0x12345678,"output guard");
    film_check(hsa_download(verify,in,bytes));h_assert(h_bytes(input,verify,bytes),"input changed");
    film_check(hsa_download(verify,gpu,5*bytes));h_assert(h_bytes(guides,verify,5*bytes),"AOV changed");
    let weights=ld_trained_weights(h_take(ld_weight_bytes()));let row=h_take(ld_row_bytes());
    i=0;let changed=0;
    while i<n {
        ld_features(row,input,guides,w,h,i);
        let expected=ld_predict(row,weights);let result=load64(output+8+i*8);
        if expected!=result {
            h_print(2,h_cat3("CPU ",h_int(expected),h_cat3(" GPU ",h_int(result),"\n")));
            h_die(h_cat("mismatch at ",h_int(i)));
        }
        if result!=load64(input+i*8) {changed=changed+1;}
        i=i+1;
    }
    if mode==6 {h_assert(changed>n/2,"inactive model");}
    else {h_assert(!changed,"edge or miss was changed");}
    film_check(hsa_free(in));film_check(hsa_free(gpu));film_check(hsa_free(dst));
    h_reset(mark);return n;
}
fn main() {
    let dir="build/learned-test";
    h_assert(ld_softmax(0,0,0,0)==0x2000200020002000,"equal mixture");
    h_assert(ld_softmax(0,-70000,-70000,-70000)==32768,"center selection");
    h_assert(!learned_create(dir),"closed HSA");
    h_assert(hsa_open(),"HSA");
    h_assert(!learned_create("build/learned-test/absent"),"missing kernels");
    let model=learned_create(dir);h_assert(model,"learned_create");
    let pixels=check_pattern(model,1,1,0);let i=1;
    while i<=6 {pixels=pixels+check_pattern(model,13,11,i);i=i+1;}
    pixels=pixels+check_pattern(model,257,129,6);
    learned_destroy(model);learned_destroy(0);
    h_assert(hsa_is_open,"model closed caller session");
    model=learned_create("build/learned-test/");h_assert(model,"reload");
    pixels=pixels+check_pattern(model,1,127,6);pixels=pixels+check_pattern(model,128,1,6);
    learned_destroy(model);hsa_close();
    h_print(1,h_cat3("Exact CPU/GPU parity on ",h_int(pixels)," test pixels\n"));return 0;
}
