// Linux DRM render node and VA-API display for AMD's fixed-function video
// engines. Only the optional hardware backends import this file. No C shim.
import "rdna/queue.flex";
import "encoder.flex";
import "hdr10_transfer.flex";

// 0 libva-drm, 8 display, 16 fd plus one, 24 initialized,
// 32 optional NV12 kernel, 40 optional P010 kernel, 48 its transfer LUT,
// 56 vendor string, 64..143 entry point and size limits per profile.
// 144 AV1 tile limit. The remaining scratch is used only during discovery.
fn vcn_va(device,name,a,b,c,d,e) {
    let f=ffi_symbol(load64(device),name);
    if !f {return -1;}
    return ffi_call_i32(f,load64(device+8),a,b,c,d,e);
}
fn video_vcn_close(device) {
    if device>0 {
        hsa_free(load64(device+48));hsa_unload_module(load64(device+40));
        hsa_unload_module(load64(device+32));
        if load64(device+24) {vcn_va(device,"vaTerminate",0,0,0,0,0);}
        if load64(device+16) {syscall(3,load64(device+16)-1,0,0,0,0,0);}
        if load64(device) {ffi_close(load64(device));}
        syscall(11,device,512,0,0,0,0);
    }
    return 0;
}
fn video_vcn_vendor(device) {if device<=0 {return 0;}return load64(device+56);}
fn vcn_peer(fd,p,gpu) {
    // Linux x86-64 stat.st_rdev. Check the opened fd, including if the
    // selected path was a symlink. Never use a primary/KMS device node.
    if syscall(5,fd,p,0,0,0,0) || (bytes_load32(p+24)&61440)!=8192 {return 0;}
    let minor=load64(p+40)-(226<<8);if minor<128 || minor>=192 {return 0;}
    if !gpu {return 1;}
    // A render node and an HSA agent can belong to different AMD cards.
    // Match their PCI domain, bus, device and function before DMA-BUF import.
    bytes_copy(p,"/sys/dev/char/226:128/device",29);
    store8(p+19,48+(minor/10)%10);store8(p+20,48+minor%10);
    let n=syscall(89,p,p+32,128,0,0,0);if n<12 || n>=128 {return 0;}
    if hsa_call("hsa_agent_get_info",hsa_gpu_agent,0xa006,p,0,0,0) ||
       hsa_call("hsa_agent_get_info",hsa_gpu_agent,0xa00f,p+4,0,0,0) {return 0;}
    let bdf=bytes_load32(p);let domain=bytes_load32(p+4);
    let q=p+32+n-12;let value=0;let i=0;
    while i<12 {
        let c=load8(q+i);
        if i==4 || i==7 {if c!=58 {return 0;}}
        else if i==10 {if c!=46 {return 0;}}
        else {
            if c>=97 && c<=102 {c=c-87;}else if c>=48 && c<=57 {c=c-48;}else {return 0;}
            value=(value<<4)|c;
        }
        i=i+1;
    }
    return value==((domain<<20)|((bdf>>8)<<12)|(((bdf>>3)&31)<<4)|(bdf&7));
}
fn vcn_node(path,p,gpu) {
    // O_RDWR | O_CLOEXEC | O_NONBLOCK. Check DRM_IOCTL_VERSION before
    // opening a VA display so another GPU cannot be mistaken for VCN.
    let fd=syscall(2,path,526338,0,0,0,0);if fd<0 {return -1;}
    bytes_fill(p,0,80);store64(p+16,15);store64(p+24,p+64);
    if !syscall(16,fd,0xc0406400,p,0,0,0) && load64(p+16)==6 &&
       bytes_common_prefix(p+64,"amdgpu",6)==6 && vcn_peer(fd,p+104,gpu) {return fd;}
    syscall(3,fd,0,0,0,0,0);return -1;
}
fn vcn_select(path,p,gpu) {
    if path {return vcn_node(path,p,gpu);}
    bytes_copy(p+80,"/dev/dri/renderD128",20);
    let i=128;
    while i<192 {
        store8(p+97,48+(i/10)%10);store8(p+98,48+i%10);
        let fd=vcn_node(p+80,p,gpu);if fd>=0 {return fd;}
        i=i+1;
    }
    return -1;
}
fn vcn_profile(codec) {
    if codec==VIDEO_AVC {return 13;}
    if codec==VIDEO_HIGH {return 7;}
    if codec==VIDEO_HEVC {return 17;}
    if codec==VIDEO_HEVC10 {return 18;}
    if codec==VIDEO_AV1 {return 32;}
    return 0;
}
fn vcn_profile_info(device,codec) {
    if codec==VIDEO_AVC {return device+64;}
    if codec==VIDEO_HIGH {return device+80;}
    if codec==VIDEO_HEVC {return device+96;}
    if codec==VIDEO_HEVC10 {return device+112;}
    return device+128;
}
fn vcn_rt(codec) {if codec==VIDEO_HEVC10 {return 256;}return 1;}
fn vcn_headers(codec) {if codec==VIDEO_AV1 {return 3;}return 7;}
fn vcn_entry(device,codec) {
    // VAConfigAttribRTFormat, RateControl, EncPackedHeaders, max width/height.
    let p=device+160;let entry=6;let info=vcn_profile_info(device,codec);
    let profile=vcn_profile(codec);let packed=vcn_headers(codec);
    store64(info,0);
    while entry<=8 {
        store64(p,0);store64(p+8,5);store64(p+16,10);
        store64(p+24,18);store64(p+32,19);
        let count=5;
        if codec==VIDEO_AV1 {store64(p+40,54);count=6;}
        if !vcn_va(device,"vaGetConfigAttributes",profile,entry,p,count,0) &&
           (bytes_load32(p+4)&vcn_rt(codec)) && (bytes_load32(p+12)&16) && (bytes_load32(p+20)&packed)==packed {
            // The AV1 packed frame header uses four-byte tile sizes,
            // two-byte OBU size placeholders and TX_MODE_SELECT.
            let ext=bytes_load32(p+44);
            if codec!=VIDEO_AV1 || (ext&79)==71 {
                if codec==VIDEO_AV1 {store64(device+144,1+((ext>>7)&8191));}
                store64(info,entry);
                bytes_store32(info+8,vid_min(4096,bytes_load32(p+28)));
                bytes_store32(info+12,vid_min(4096,bytes_load32(p+36)));return entry;
            }
        }
        entry=entry+2;
    }
    return 0;
}
// Display discovery is independent of encode profile and kernel support.
fn vcn_display(path,gpu) {
    if gpu && (!hsa_is_open || hsa_pending_sync ||
       bytes_common_prefix(hsa_device_name(),"gfx1201",8)!=8) {return 0;}
    let device=alloc(512);if device<=0 {return 0;}
    let fd=vcn_select(path,device+64,gpu);if fd<0 {return video_vcn_close(device);}
    store64(device+16,fd+1);
    let lib=ffi_open("libva-drm.so.2");store64(device,lib);
    if !lib {return video_vcn_close(device);}
    let display=ffi_symbol(lib,"vaGetDisplayDRM");let vendor=ffi_symbol(lib,"vaQueryVendorString");
    if !display || !vendor {return video_vcn_close(device);}
    let dpy=ffi_call(display,fd,0,0,0,0,0);if !dpy {return video_vcn_close(device);}
    store64(device+8,dpy);
    let info=ffi_symbol(lib,"vaSetInfoCallback");
    if info {ffi_call(info,dpy,0,0,0,0,0);}
    if vcn_va(device,"vaInitialize",device+64,device+68,0,0,0) {return video_vcn_close(device);}
    store64(device+24,1);store64(device+56,ffi_call(vendor,dpy,0,0,0,0,0));
    if bytes_load32(device+64)!=1 {return video_vcn_close(device);}
    return device;
}
// Pass zero for automatic render-node selection. Passing a kernel directory
// opts into HSA surface input and requires the caller's open HSA session.
fn video_vcn_open(path,dir) {
    let device=vcn_display(path,dir);if !device {return 0;}
    let support=vcn_entry(device,VIDEO_AVC)|vcn_entry(device,VIDEO_HIGH);
    support=support|vcn_entry(device,VIDEO_HEVC)|vcn_entry(device,VIDEO_HEVC10);
    support=support|vcn_entry(device,VIDEO_AV1);
    if !support {return video_vcn_close(device);}
    if dir {
        store64(device+32,vid_gpu_module(dir,"vcn_nv12.hsaco"));
        if !load64(device+32) {return video_vcn_close(device);}
        // The extra kernel is optional for clients shipping only SDR.
        if load64(vcn_profile_info(device,VIDEO_HEVC10)) {
            let kernel=vid_gpu_module(dir,"vcn_p010.hsaco");
            if kernel {
                let bytes=5*4097*8;let tmp=alloc(bytes);let table=hsa_alloc_gpu(bytes);
                let ok=tmp>0 && table && vh_forward_table(tmp) && !hsa_upload(table,tmp,bytes);
                if tmp>0 {syscall(11,tmp,bytes,0,0,0,0);}
                if ok {store64(device+40,kernel);store64(device+48,table);}
                else {hsa_free(table);hsa_unload_module(kernel);}
            }
        }
    }
    return device;
}
