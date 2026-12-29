// Optional island removal happens after joining overlapping same-net pours.
// Keep a group if any of its islands reaches a pad, track or via. This also
// preserves orphan routes so the separate connectivity review can flag them.
fn pcz_compact_runs(zone) {
    let offsets=j_integer(zone,"row_offsets");let height=j_integer(zone,"grid_height");
    let runs=j_integer(zone,"runs");let kept=cg_array();let y=0;
    while y<height && !cg_error {
        let i=load64(offsets+y*8);let end=load64(offsets+(y+1)*8);store64(offsets+y*8,cg_count(kept));
        while i<end && !cg_error {
            let run=cg_at(runs,i);let island=load64(pcz_find(run)+32);
            if load64(island+24)>=0 {cg_push_limit(kept,run,131072);}
            i=i+1;
        }
        y=y+1;
    }
    store64(offsets+height*8,cg_count(kept));cg_j_int(zone,"runs",kept);
    return !cg_error;
}
fn pcz_prune(board,parents,links,count) {
    let live=cg_zero_words(count);let mapped=cg_zero_words(count);let zones=j_get(board,"zones");
    let zone=er_first(zones);let step=0;
    while step<2 && !cg_error {
        let total=0;zone=er_first(zones);
        while zone && !cg_error {
            let items=j_integer(zone,"islands");let kept=cg_array();let i=0;
            while i<cg_count(items) && !cg_error {
                let island=cg_at(items,i);let old=load64(island+24);
                let root=pcz_find(parents+old*8)-parents;
                if !step {
                    if cg_count(load64(island+8)) {store64(live+root,1);}
                }else if load64(live+root) {
                    store64(island+24,total);store64(mapped+old*8,total+1);total=total+1;
                    cg_push(kept,island);
                }else {store64(island+24,-1);}
                i=i+1;
            }
            if step && cg_count(items)!=cg_count(kept) {
                cg_j_int(zone,"removed_islands",cg_count(items)-cg_count(kept));
                cg_j_int(zone,"islands",kept);pcz_compact_runs(zone);
            }
            zone=load64(zone+24);
        }
        if step {cg_j_int(board,"zone_island_count",total);}
        step=step+1;
    }
    let out=j_array();let link=er_first(links);
    while link && !cg_error {
        let first=er_first(link);let a=load64(mapped+j_value(first)*8);let b=load64(mapped+j_value(load64(first+24))*8);
        if a && b {
            let pair=j_array();j_add(pair,0,j_number(a-1));j_add(pair,0,j_number(b-1));j_add(out,0,pair);
        }
        link=load64(link+24);
    }
    return out;
}
