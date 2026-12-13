// Keep authority work outstanding until the previous transfer has finished.
// Packet validation and the authoritative simulation remain application code.
fn game_authority_batch(busy,pending,limit) {
    if busy || pending<1 || limit<1 {return 0;}
    if pending>limit {return limit;}
    return pending;
}
fn game_copy_snapshot(dst,src,words) {
    let i=0;
    while i<words {store64(dst+i*8,load64(src+i*8));i=i+1;}
    return words;
}
// Framed authority reply: a marker/value pair per tick, an opaque snapshot,
// and a final marker/revision pair. Check the entire envelope before handing
// the payload to the application. Incomplete and malformed frames return 0.
fn game_snapshot_bytes(ticks,words) {
    if ticks<1 || ticks>65536 || words<1 || words>16777216 {return 0;}
    return (ticks*2+words+2)*8;
}
fn game_snapshot_payload(data,bytes,ticks,words,marker) {
    if !data || bytes<=0 || bytes!=game_snapshot_bytes(ticks,words) {return 0;}
    let i=0;
    while i<ticks {
        if load64(data+i*16)!=marker {return 0;}
        i=i+1;
    }
    if load64(data+bytes-16)!=marker {return 0;}
    return data+ticks*16;
}
