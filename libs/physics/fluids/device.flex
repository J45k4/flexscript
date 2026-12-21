import "../../../lib/hsa.flex";
import "fields.flex";

// Host record, in bytes. 0..120 describe the arena and queue, 128..232 are
// solver settings, 240..312 hold time and counters, 320..383 launch words,
// and 384..511 the ordered module table. No per-frame host allocation.
//  0 n, 8 bytes/field, 16 arena, 24 cached speed (-1 if dirty)
// 32/40 MAC velocity pair, 48/56 scalar pair, 64 pressure, 72 curl or RHS
// 80 transfer/reduction scratch, 88 occupancy, 96 dilated mask, 104 host peak
// 112 pending dispatches, 120 dispatch status. A launch always puts n in
// word 0. Kernel-specific arguments occupy words 1..7 (offsets 328..376).
fn gas_size(s) {return load64(s);}
fn gas_cells_gpu(s) {return load64(s+48);}
fn gas_velocity_gpu(s) {return load64(s+32);}
fn gas_pressure_gpu(s) {return load64(s+64);}
fn gas_time_us(s) {return load64(s+240);}
fn gas_substeps(s) {return load64(s+248);}
fn gas_error(s) {return load64(s+120);}
fn gas_swap(p) {let a=load64(p);store64(p,load64(p+8));store64(p+8,a);return 0;}

fn gas_program(s,slot,dir,name) {
    if gas_error(s) {return 0;}
    let path=alloc(4096);
    if path<=0 {store64(s+120,-1);return 0;}
    let n=0;
    while n<4050 && load8(dir+n) {store8(path+n,load8(dir+n));n=n+1;}
    if n && load8(path+n-1)!=47 {store8(path+n,47);n=n+1;}
    let i=0;
    while load8(name+i) {store8(path+n+i,load8(name+i));i=i+1;}
    store8(path+n+i,0);
    let mod=0;
    if n<4050 {mod=hsa_load_hsaco_file(path);}
    if !mod {
        hsa_error_text=name;
        store64(s+120,-1);
    }
    store64(s+384+slot*8,mod);
    syscall(11,path,4096,0,0,0,0);
    return mod;
}

fn gas_close(s) {
    if !s {return 0;}
    let i=0;
    while i<16 {hsa_unload_module(load64(s+384+i*8));i=i+1;}
    let rc=hsa_free(load64(s+16));
    let host=hsa_free(load64(s+104));
    syscall(11,s,512,0,0,0,0);
    if rc {return rc;}
    return host;
}

fn gas_launch(s,slot,src,dst,nx,ny,nz,bx,by,bz,sync) {
    if gas_error(s) {return gas_error(s);}
    let gx=(nx+bx-1)/bx;let gy=(ny+by-1)/by;let gz=(nz+bz-1)/bz;
    let pending=load64(s+112)+1;
    // hsa_dispatch_3d copies the eight words before returning. Protect its
    // ring even for a pressure solve set to hundreds of half-sweeps.
    if pending>=hsa_kernarg_slots-1 {sync=1;}
    store64(s+320,gas_size(s));
    let rc=hsa_dispatch_3d(load64(s+384+slot*8),gx,gy,gz,bx,by,bz,0,src,dst,
                           gx*gy*gz*bx*by*bz,s+320,sync);
    if sync {pending=0;}
    store64(s+112,pending);store64(s+120,rc);
    return rc;
}
fn gas_volume(s,slot,src,dst,sync) {
    let n=gas_size(s);
    return gas_launch(s,slot,src,dst,n,n,n,8,4,4,sync);
}
fn gas_vent(s,open) {
    if !s || (open!=0 && open!=1) {return -1;}
    let p=gas_size(s)+4;
    store64(s+328,3);store64(s+336,open);
    return gas_launch(s,0,gas_cells_gpu(s),load64(s+56),p,p,p,8,4,4,1);
}

fn gas_new(n,dir) {
    if !hsa_is_open || !dir || n<4 || n>256 {return 0;}
    let s=alloc(512);
    if s<=0 {return 0;}
    hsa_zero(s,512);store64(s,n);
    let p=n+4;let bytes=p*p*p*8;
    let nx=(n+7)/8;let ny=(n+3)/4;
    let markBytes=(nx+2)*(ny+2)*(ny+2)*8;
    let total=bytes*7+markBytes+nx*ny*ny*8;
    let arena=hsa_alloc_gpu(total);
    if !arena {syscall(11,s,512,0,0,0,0);return 0;}
    store64(s+8,bytes);store64(s+16,arena);
    let i=0;
    while i<8 {store64(s+32+8*i,arena+bytes*i);i=i+1;}
    store64(s+96,arena+bytes*7+markBytes);
    store64(s+104,hsa_alloc_host(8));
    if !load64(s+104) || hsa_zero_gpu(arena,total) {
        let status=hsa_status;gas_close(s);hsa_status=status;
        return 0;
    }
    gas_program(s,0,dir,"gas-transfer.hsaco");
    gas_program(s,1,dir,"gas-source.hsaco");
    gas_program(s,2,dir,"gas-carry.hsaco");
    gas_program(s,3,dir,"gas-curl.hsaco");
    gas_program(s,4,dir,"gas-forces.hsaco");
    gas_program(s,5,dir,"gas-divergence.hsaco");
    gas_program(s,6,dir,"gas-pressure.hsaco");
    gas_program(s,7,dir,"gas-project.hsaco");
    gas_program(s,8,dir,"gas-speed.hsaco");
    gas_program(s,9,dir,"gas-mark.hsaco");
    gas_program(s,10,dir,"gas-expand.hsaco");
    gas_program(s,11,dir,"gas-transport.hsaco");
    gas_program(s,12,dir,"gas-thermal.hsaco");
    gas_program(s,13,dir,"gas-probe.hsaco");
    if gas_error(s) || gas_vent(s,0) {
        let status=hsa_status;gas_close(s);hsa_status=status;
        return 0;
    }
    // Integrator and material defaults, in the same order as the setters.
    store64(s+128,20000);store64(s+136,12);store64(s+144,6758*16);store64(s+152,1);
    store64(s+160,4096);store64(s+168,16384);
    store64(s+176,6144);store64(s+184,384);store64(s+192,512);store64(s+200,24576);
    store64(s+208,12288);store64(s+216,gas_xyz(1024,6144,3072));
    store64(s+224,4096);store64(s+232,512);
    return s;
}

fn gas_transfer(s,host,field,mode) {
    if !s || (!host && mode!=2) {return -1;}
    let n=gas_size(s);let bytes=n*n*n*8;let scratch=load64(s+80);
    store64(s+328,mode);
    if mode==1 {
        let rc=hsa_upload(scratch,host,bytes);
        if rc {return rc;}
        return gas_volume(s,0,scratch,field,1);
    }
    let rc=gas_volume(s,0,field,scratch,1);
    if rc || !host {return rc;}
    return hsa_download(host,scratch,bytes);
}
fn gas_upload_cells(s,src) {
    if !s || !src {return -1;}
    // Ghost tags belong to the solver. Reject invalid material masks before
    // changing any part of the live field.
    let n=gas_size(s);let i=0;
    while i<n*n*n {
        let c=load64(src+8*i);
        if gas_material(c)>2 || (gas_material(c) && (gas_smoke(c) || gas_fuel(c))) {return -1;}
        i=i+1;
    }
    return gas_transfer(s,src,gas_cells_gpu(s),1);
}
fn gas_velocity_changed(s) {
    if !s {return -1;}
    store64(s+24,-1);return 0;
}
fn gas_upload_velocity(s,src) {
    if !s {return -1;}
    store64(s+24,-1);
    return gas_transfer(s,src,gas_velocity_gpu(s),1);
}
fn gas_download_cells(s,dst) {
    if !s {return -1;}
    return gas_transfer(s,dst,gas_cells_gpu(s),0);
}
fn gas_download_velocity(s,dst) {
    if !s {return -1;}
    return gas_transfer(s,dst,gas_velocity_gpu(s),0);
}
fn gas_download_pressure(s,dst) {
    if !s {return -1;}
    return gas_transfer(s,dst,gas_pressure_gpu(s),0);
}
fn gas_snapshot_gpu(s) {
    if !s || gas_transfer(s,0,gas_cells_gpu(s),2) {return 0;}
    return load64(s+80);
}
fn gas_download(s,dst) {
    if !s || !dst {return -1;}
    return gas_transfer(s,dst,gas_cells_gpu(s),2);
}

// The peak reduction uses only the transfer scratch. The final eight bytes
// land in coherent host memory. No field download is required for adaptation.
fn gas_peak_velocity(s) {
    if !s {return -1;}
    if load64(s+24)>=0 {return load64(s+24);}
    let src=gas_velocity_gpu(s);let size=load64(s+8)/8;
    let dst=load64(s+80);let other=dst+((size+255)/256)*8;
    let raw=1;
    while size>1 {
        let groups=(size+255)/256;
        if groups==1 {dst=load64(s+104);}
        store64(s+328,raw);store64(s+336,size);
        if gas_launch(s,8,src,dst,groups*32,1,1,32,1,1,groups==1) {return -1;}
        size=groups;src=dst;dst=other;other=src;raw=0;
    }
    let peak=load64(load64(s+104));store64(s+24,peak);
    return peak;
}
