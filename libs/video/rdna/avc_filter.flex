import "../../../lib/gpu.flex";
import "../avc_filter_math.flex";

// Only a four-sample strip is needed from the previous block. In luma,
// the last weak edge (x=12) reads x>=9. At x=9, the weak q1 update at
// edge 8 depends on samples 6..10. Earlier edges can change at most
// sample 5. In chroma, the last edge reads x>=2 and edge 0 changes only
// x=0. Thus edges 2 and 3 alone give the exact last four samples. The
// same argument applies to rows in the horizontal pass.
//
// A is scratch (output), B will hold the result. One wave owns a block,
// with 16 luma lines and eight lines per chroma plane. All 32 lanes take
// part in each shuffle, even when only a strip needs filtering.
fn avcg_copy_inner(dst,src,chroma) {
    if !chroma {
        store64(dst,gpu_load_u64(src));
        dst=dst+8;src=src+8;
    }
    gpu_store_u32(dst,gpu_load_u32(src));
    return 0;
}
fn kernel(index,input,output,count) {
    let pass=gpu_launch_word(2);
    if pass==7 {
        store64(output+index*8,gpu_load_u64(input+index*8));return 0;
    }
    let lane=gpu_lane();let cols=gpu_grid_dim_x();
    let x=gpu_block_x();let row=gpu_block_y()*cols;
    let word=gpu_load_u64(input+index*8);
    let active=gpu_ballot(word,4294967295);
    let horizontal=(pass&1) || pass==6;
    if horizontal {active=active>>16;}
    if !(active&65535) {return 0;}
    let chroma=lane>>4;let line=lane;let shift=0;
    // count is the number of threads, 32 per macroblock.
    let base=row*256+x*16;let stride=cols*16;
    if chroma {
        line=lane&7;shift=20;stride=cols*8;
        base=count*8+row*64+x*8;
        if lane>=24 {shift=40;base=base+count*2;}
    }
    let segment=line>>(2-chroma);
    let off=base+line*stride;let d=1;
    let b=gpu_launch_word(1);
    let tail=(16>>chroma)-4;
    let start=output;let prev=b;
    let edge=0;let end=4;
    let use=1;
    if !pass {
        // 0. Save vertical right strips in B before filtering corners in A.
        edge=2;
    }else if pass==1 {
        // 1. Compute the bottom-right corner in A.
        edge=2;use=line>=tail;
    }else if pass==2 {
        // 2. Apply the right neighbour's vertical correction to that
        //    corner. Its q-side inputs are still original in A.
        prev=output;end=1;use=line>=tail;
    }else if pass==3 {
        // 3. Finish the right strip using the corrected corner above.
        start=b;prev=output;use=line>=tail;
    }else if pass==5 {
        // 5. Complete B's bottom strip outside the updated right strip.
        start=b;edge=2;use=line<tail;
    }
    // Passes 4 and 6 filter the entire block. Pass 4 starts with fresh A
    // and uses B on the left. Pass 6 uses the completed B strip above.
    let coord=off;
    if horizontal {coord=base+line;d=stride;}
    active=active>>(edge*4);
    while edge<end {
        if active&15 {
            let packed=gpu_shuffle(word,horizontal*16+edge*4+segment,4294967295);
            let v=(packed>>shift)&0xfffff;
            if use && v {
                let q=start+coord+(edge<<(2-chroma))*d;
                let p=q-d;
                if !edge {p=prev+coord-d;}
                avc_db_line(p,q,d,v&255,(v>>8)&31,(v>>16)&4,(v>>13)&31,chroma);
            }
            gpu_warp_sync(4294967295);
        }
        active=active>>4;edge=edge+1;
    }
    // 6. Horizontal filtering consumes B above and writes back its p
    //    samples. Copy the remaining interior from A. No two workgroups
    //    can write the same byte, including at the bottom-right corner.
    if !pass {
        gpu_store_u32(b+off+tail,gpu_load_u32(output+off+tail));
    }else if pass==4 || (pass==6 && line<tail) {
        avcg_copy_inner(b+off,output+off,chroma);
    }
    return 0;
}
