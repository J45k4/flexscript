// Full CLI with optional ROCr recording and TCP using the system resolver.
import "lib/video_cli.flex";
import "../libs/video/rdna_export.flex";

fn fv_device(x,dir,a,b,c,d) {
    if !x {return hsa_close();}
    return hsa_open() && video_export_rdna(x,dir);
}
fn fv_connect(x,host,port,fragment,timeout,unused) {
    return video_export_connect(x,host,port,fragment,timeout);
}
fn fv_listen(host,port,a,b,c,d) {return tcp_listen(host,port,1);}
fn main(argc,argv) {
    return fv_main(argc,argv,native_callback(fv_device),native_callback(fv_connect),native_callback(fv_listen));
}
