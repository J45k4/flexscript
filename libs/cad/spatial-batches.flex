// Device and host broad phases. The result always stays in the caller's
// arena, even when another query runs before all rows have been consumed.
import "sections.flex";

fn cg_pair_job(n,frames) {
    if n<2 || n>4096 || frames<1 || frames>1024 || n*frames>262144 {return 0;}
    let words=((n+31)>>5)*n*frames;
    if words>=2097152 {return 0;}
    return cg_compute_prepare(cg_task_pairs,frames*n*(n-1)/2,n*frames*48,words*8);
}
fn cg_pair_run(job,n,frames,margin) {
    let args=cg_zero_words(8);store64(args,n);store64(args+8,margin);
    let masks=cg_compute_run(job,n,n,frames,args);
    if !masks {return 0;}
    let bytes=((n+31)>>5)*n*frames*8;
    let result=m_take(bytes);
    cp_run(cp_copy_job,cg_v(result,masks,0),bytes/8,65536);return result;
}
fn cg_pair_bit(masks,n,frame,i,j) {
    if j<i {let tmp=i;i=j;j=tmp;}
    let row=(frame*n+i)*((n+31)>>5);
    return (load64(masks+(row+(j>>5))*8)>>(j&31))&1;
}
// 'boxes' is a cg_array of frame-major 6-word bounds in nm. This is a
// conservative list of pairs to test, never a solid intersection verdict.
fn cad_overlap_batch(boxes,n,frames,margin) {
    if n<2 || n>4096 || frames<1 || frames>1024 || n*frames>262144
        || ((n+31)>>5)*n*frames>=2097152 || cg_count(boxes)!=n*frames
        || margin<0 || margin>10000000000 {
        return cg_fail("Invalid bounds batch size or margin");
    }
    if !cg_charge(n*frames) {return 0;}
    let data=load64(boxes+16);let i=0;
    while i<n*frames {
        let p=load64(data+i*8);
        if !p {return cg_fail("Missing box in bounds batch");}
        let x=load64(p);let y=load64(p+8);let z=load64(p+16);
        let a=load64(p+24);let b=load64(p+32);let c=load64(p+40);
        if x< -5000000000 || y< -5000000000 || z< -5000000000 || a>5000000000 || b>5000000000
            || c>5000000000 || x>a || y>b || z>c {return cg_fail("Invalid box in bounds batch");}
        i=i+1;
    }
    if !cg_charge(frames*n*(n-1)/2) || !cg_batch_in_time() {return 0;}
    // Use the sweep when the device is cold or unavailable. For batches
    // with several poses, prefer it on a wide host or when the first
    // pose is ordered. Each frame checks its own order independently.
    let job=0;
    if n>=64 && cg_compute_mode==1 && frames>=4 && (cp_width>=4 || cp_sorted(data,n,margin,0)
        || cp_sorted(data,n,margin,8) || cp_sorted(data,n,margin,16)) {
        cg_compute_cpu=cg_compute_cpu+1;
    }
    else {job=cg_pair_job(n,frames);}
    if job {
        let dst=load64(job);i=0;
        while i<n*frames {
            let p=load64(data+i*8);
            store64(dst,load64(p));store64(dst+8,load64(p+8));store64(dst+16,load64(p+16));
            store64(dst+24,load64(p+24));store64(dst+32,load64(p+32));store64(dst+40,load64(p+40));
            dst=dst+48;i=i+1;
        }
        let result=cg_pair_run(job,n,frames,margin);
        if result {
            if !cg_batch_in_time() {return 0;}
            return cg_v(result,n,frames);
        }
    }
    if n>=64 {
        let words=(n+31)>>5;let out=m_take(words*n*frames*8);
        let ctx=m_take(40);store64(ctx,data);store64(ctx+8,out);store64(ctx+16,n);store64(ctx+24,margin);
        store64(ctx+32,m_take(cp_width*56*n));
        cp_run(cp_sweep_job,ctx,frames,2);
        if !cg_batch_in_time() {return 0;}
        return cg_v(out,n,frames);
    }
    let stride=(n+31)>>5;let masks=cg_zero_words(stride*n*frames);let frame=0;
    while frame<frames {
        i=0;
        while i<n {
            if !(i&63) && !cg_batch_in_time() {return 0;}
            let a=load64(data+i*8);let j=i+1;
            let row=masks+(frame*n+i)*stride*8;
            while j<n {
                if cg_box_near(a,load64(data+j*8),margin) {
                    let p=row+(j>>5)*8;store64(p,load64(p)|(1<<(j&31)));
                }
                j=j+1;
            }
            i=i+1;
        }
        data=data+n*8;frame=frame+1;
    }
    if !cg_batch_in_time() {return 0;}
    return cg_v(masks,n,frames);
}
fn cad_pair_candidate(batch,frame,i,j) {
    if !batch || frame<0 || frame>=load64(batch+16) || i<0 || j<0 || i>=load64(batch+8) || j>=load64(batch+8) {
        return cg_fail("Pair or frame outside bounds batch");
    }
    return cg_pair_bit(load64(batch),load64(batch+8),frame,i,j);
}

// One signed 64-bit word per block of 32 consecutive faces per layer.
// Low bits select lo <= z < hi. High bits select a surrounding skin slab.
// The caller has already checked vertex indices and placed the mesh.
fn cg_slice_masks(ranges,n,planes,layers,depth) {
    if n<1 || n>393216 || layers<1 || layers>64 || depth<0 || !ranges || !planes {return 0;}
    let stride=(n+31)>>5;let bytes=stride*layers*8;
    let job=cg_compute_prepare(cg_task_slices,n*layers,n*16+layers*8,bytes);
    if !job {return 0;}
    cg_compute_copy(load64(job),ranges,n*16);
    cg_compute_copy(load64(job)+n*16,planes,layers*8);
    let args=cg_zero_words(8);store64(args,n);store64(args+8,depth);
    let result=cg_compute_run(job,n,layers,1,args);
    if !result {return 0;}
    let masks=m_take(bytes);cg_compute_copy(masks,result,bytes);return masks;
}
