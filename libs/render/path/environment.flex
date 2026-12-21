import "host.flex";
import "../../assets/hdri.flex";
// An environment handle owns its uploaded, linear RGB texels. The map
// can be shared between many worlds and both renderers in one HSA session.
fn path_hdr_channel(v,gain) {
    if v<=0 {return 0;}
    if v>4294967295 {return 65535;}
    let c=(v*gain+32768)>>16;if c>65535 {return 65535;}return c;
}
fn path_hdr(h,gain) {
    if !h || gain<0 || gain>1048576 {return 0;}
    let width=asset_hdr_width(h);let height=asset_hdr_height(h);
    let n=width*height;let tmp=alloc(n*8);if tmp<=0 {return 0;}
    let j=0;
    while j<n {
        let v=asset_hdr_pixels(h)+24*j;
        store64(tmp+8*j,sc_rgb(path_hdr_channel(load64(v),gain),path_hdr_channel(load64(v+8),gain),path_hdr_channel(load64(v+16),gain)));
        j=j+1;
    }
    let handle=alloc(24);
    if handle>0 {sc_v(handle,film_upload(tmp,n*8),width,height);}else {handle=0;}
    syscall(11,tmp,n*8,0,0,0,0);return handle;
}
fn path_hdr_open(path,gain) {
    let h=asset_hdr_read(path);if !h {return 0;}
    let result=path_hdr(h,gain);asset_hdr_free(h);return result;
}
fn path_hdr_bind(w,map) {
    if !w || !map {return 0;}
    sc_words(w+336,map,24);scene_environment(w,0,sc_rgb(4096,4096,4096));return 1;
}
fn path_hdr_drop(map) {
    if map {film_check(hsa_free(load64(map)));syscall(11,map,24,0,0,0,0);}
    return 0;
}
