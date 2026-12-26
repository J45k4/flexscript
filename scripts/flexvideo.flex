// Full CLI with optional GPU recording and TCP using the system resolver.
import "lib/video_cli.flex";
import "../libs/video/rdna_export.flex";
import "../libs/video/vcn.flex";

// The full tool owns device startup and shutdown. Drivers are selected
// before opening a mux or writing any output.
fn fv_device(name,dir,opening,node,arg,unused) {
    if h_equal(name,"vcn") {
        if !opening {return video_vcn_close(load64(arg));}
        // stdin is host memory. No HSA or compute kernels are needed.
        let device=video_vcn_open(node,0);if !device {return 0;}
        store64(arg,device);return video_encoder_vcn();
    }
    if !h_equal(name,"rdna") {return 0;}
    if !opening {return hsa_close();}
    if !dir || !hsa_open() {return 0;}
    store64(arg,dir);return video_encoder_rdna();
}
fn fv_connect(x,host,port,fragment,timeout,unused) {
    return video_export_connect(x,host,port,fragment,timeout);
}
fn fv_listen(host,port,a,b,c,d) {return tcp_listen(host,port,1);}
fn main(argc,argv) {
    return fv_main(argc,argv,native_callback(fv_device),native_callback(fv_connect),native_callback(fv_listen));
}
