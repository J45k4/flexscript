// Compare the inverse transform before motion or clipping could hide a
// difference. Test partial CTUs, multiple planes at the same root, and
// intra neighbours cancelling a subset of the jobs before dispatch.
import "../../scripts/lib/host.flex";
import "../../libs/video/rdna/hevc_transform_host.flex";

fn htx_block(b,ref,c,x,y,lg,seed) {
    let n=1<<lg;let p=hevc_res_scratch(b);let stride=hevc_stride(b,c);
    let i=0;
    while i<n*n {
        let value=((seed+i*98731+i*i*797)&65535)-32768;
        if seed%4==0 {value=32767-(i&1)*65535;}
        if seed%4==1 && i {value=0;}
        if seed%4==2 {value=value>>10;}
        store64(p+8*i,value);i=i+1;
    }
    hevc_res_pack(hevc_dst(b,c,x,y),stride,p,n);
    h_assert(hevc_res_queue(b,c,x,y,lg),"queue transform");
    hevc_res_pass(p,p+8192,n,0,7,p+18432);
    hevc_res_pass(p+8192,p,n,0,20-hevc_depth(b),p+18432);
    hevc_res_pack(hevc_sample(b,ref,c,x,y),stride,p,n);
    return 1;
}
fn htx_depth(dir,depth) {
    let w=136;let h=88;let n=w*h;let bytes=4*n+n/2;
    let b=h_zero(h_take(HEVC_STATE_BYTES),HEVC_STATE_BYTES);
    let host=hsa_alloc_host(bytes);let device=hsa_alloc_gpu(bytes);
    h_assert(host && device,"HEVC transform buffers");let ref=h_take(bytes);
    store64(b+48,w);store64(b+56,h);store64(b+64,depth);store64(b+528,n);
    store64(b+1024,host);store64(b+504,host+4*n);
    let q=vid_hevc_tx_open(dir,b);h_assert(q,"HEVC transform module");
    let frame=0;let count=0;
    while frame<16 {
        bytes_fill(host,79,bytes);
        h_assert(hevc_current(b) && vid_hevc_tx_begin(q,b),"begin picture");
        bytes_copy(ref,host,bytes);
        let c=0;
        while c<3 {
            let sub=c!=0;let lg=2+(frame%4)-sub;if lg<2 {lg=2;}
            let size=1<<lg;let y=0;
            while y+size<=(h>>sub) {
                let x=0;
                while x+size<=(w>>sub) {
                    htx_block(b,ref,c,x,y,lg,frame*533+count);
                    count=count+1;x=x+size;
                }
                y=y+size;
            }
            c=c+1;
        }
        if frame%4==0 {h_assert(load64(q)==load64(q+8),"all 4x4 jobs fit");}
        if frame>=4 {
            c=frame%3;
            // These strips cross transform boundaries in both directions.
            hevc_res_border(b,c,2,3,32,1);hevc_res_border(b,c,3,2,1,32);
            hevc_res_border(b,c,2,3,32,1);
            let shift=2*c+(c!=0);let field=7>>(c!=0);
            h_assert(!((load8(hevc_meta(b,0,0)+4)>>shift)&field),"cancelled root");
        }
        bytes_copy(ref+4*n,host+4*n,n/2);
        h_assert(!hsa_call("hsa_memory_copy",device,host,bytes,0,0,0),"upload transforms");
        h_assert(vid_hevc_tx_dispatch(q,device,1) && !hsa_pending_sync,"dispatch transforms");
        h_assert(!hsa_call("hsa_memory_copy",host,device,bytes,0,0,0),"download transforms");
        let i=bytes_common_prefix(host,ref,bytes);
        if i<bytes {
            h_print(2,h_cat3("frame ",h_int(frame),h_cat(" byte ",h_int(i))));
            h_print(2,h_cat(" CPU ",h_int(load8(ref+i))));
            h_die(h_cat(" RDNA ",h_int(load8(host+i))));
        }
        frame=frame+1;
    }
    store64(b+992,0);vid_hevc_tx_close(q);hsa_free(device);hsa_free(host);
    h_print(1,h_cat3("HEVC inverse transforms, bits=",h_int(depth),h_cat(" blocks=",h_int(count))));
    h_print(1," matched\n");return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"rdna_hevc_transform KERNEL_DIR");
    if !hsa_open() {h_die(hsa_error());}
    htx_depth(load64(argv+8),8);htx_depth(load64(argv+8),10);
    hsa_close();return 0;
}
