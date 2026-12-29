// Match the tessellator's first vertex within 100 nm, including seams
// across occurrence boundaries. Scan solved prototype corners in winding
// order. Only non-identical matches have to outlive the scratch index.
import "assembly.flex";

fn pc_seam_slot(map,v) {
    let h=load64(v)*73856093+load64(v+8)*19349663+load64(v+16)*83492791;
    return load64(map)+((h^(h>>21)^(h>>39))&load64(map+8))*8;
}
fn pc_seam_find(slot,v) {
    let row=load64(slot);
    while row && cg_step() {
        if load64(v)==load64(row) && load64(v+8)==load64(row+8) && load64(v+16)==load64(row+16) {
            return load64(row+24);
        }
        row=load64(row+32);
    }
    return 0;
}
fn pc_seam_insert(slot,v,point) {
    let row=m_take(40);
    store64(row,load64(v));store64(row+8,load64(v+8));store64(row+16,load64(v+16));
    store64(row+24,point);store64(row+32,load64(slot));store64(slot,row);
    return row;
}
fn pc_seam_record(map,v,serial) {
    let p=cg_weld_match(v);if cg_error {return serial;}
    if !p {
        // The weld index uses word 3 as the insertion order. Its size is
        // bounded by the scan's work budget, independently of batch size.
        pc_seam_insert(cg_vertex_bucket(v),v,serial);return serial+1;
    }
    if load64(p)!=load64(v) || load64(p+8)!=load64(v+8) || load64(p+16)!=load64(v+16) {
        let slot=pc_seam_slot(map,v);
        if !pc_seam_find(slot,v) && !cg_error {
            pc_seam_insert(slot,v,p);store64(map+16,load64(map+16)+1);
        }
    }
    return serial;
}
fn pc_seam_scan(map,placed) {
    let v=cg_v(0,0,0);let serial=0;let i=0;
    while i<cg_count(placed) && !cg_error {
        let entry=cg_at(placed,i);let row=load64(entry);let parts=load64(entry+8);
        let scaled=pc_scaled_frame(load64(row+24),load64(row+40));if !scaled {return 0;}
        let pose=load64(scaled);let mirror=load64(scaled+8);let j=0;
        while j<cg_count(parts) && !cg_error {
            let shape=load64(cg_at(parts,j)+24);let f=0;
            while f<cg_count(shape) && !cg_error {
                let ring=load64(cg_at(shape,f));let n=load64(ring);let k=0;
                if !cg_charge(n) {return 0;}
                while k<n && !cg_error {
                    let index=k;if mirror {index=n-1-k;}
                    ca_point_into(pose,cg_at(ring,index),v);
                    serial=pc_seam_record(map,v,serial);k=k+1;
                }
                f=f+1;
            }
            j=j+1;
        }
        i=i+1;
    }
    return !cg_error;
}
fn pc_assembly_seams(placed) {
    let size=0;let i=0;
    while i<cg_count(placed) && size<131072 {
        let parts=load64(cg_at(placed,i)+8);let j=0;
        while j<cg_count(parts) && cg_step() {size=size+cg_count(load64(cg_at(parts,j)+24));j=j+1;}
        if cg_error {return 0;}i=i+1;
    }
    let old_bins=cg_mesh_bins;let old_mask=cg_mesh_bin_mask;
    let saved=m_state();m_fresh();
    let bins=cg_table_size(size*2);
    cg_mesh_bins=cg_zero_words(bins);cg_mesh_bin_mask=bins-1;
    let scratch=cg_v(cg_zero_words(bins),bins-1,0);
    pc_seam_scan(scratch,placed);
    cg_mesh_bins=old_bins;cg_mesh_bin_mask=old_mask;
    let temporary=m_state();m_restore(saved);
    let count=load64(scratch+16);let map=0;
    if cg_error {cg_error=m_slice(cg_error,m_len(cg_error));}
    else if count && cg_charge(count+bins) {
        let n=cg_table_size(count*2);map=cg_v(cg_zero_words(n),n-1,count);
        let at=load64(scratch);let end=at+bins*8;
        while at<end {
            let row=load64(at);
            while row {
                let p=load64(row+24);
                pc_seam_insert(pc_seam_slot(map,row),row,cg_v(load64(p),load64(p+8),load64(p+16)));
                row=load64(row+32);
            }
            at=at+8;
        }
    }
    m_free_state(temporary);return map;
}
// ca_place allocated private rings and already computed their plane normals.
// Replace only the vertex references, leaving every prototype untouched.
fn pc_weld_occurrence(map,polygons) {
    let i=0;
    while i<cg_count(polygons) && !cg_error {
        let ring=load64(cg_at(polygons,i));let at=load64(ring+16);let end=at+8*load64(ring);
        if !cg_charge(load64(ring)) {return 0;}
        while at<end && !cg_error {
            let v=load64(at);let p=pc_seam_find(pc_seam_slot(map,v),v);
            if p {store64(at,p);}
            at=at+8;
        }
        i=i+1;
    }
    return !cg_error;
}
