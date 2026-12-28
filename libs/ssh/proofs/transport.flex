import "../transport.flex";

// The GCM boundary is expressed as six high octets, independently of
// the implementation's two uint32 loads. ChaCha uses the SSH sequence.
requires readable_bytes(d,64);
requires limit>=16384 && limit<=1073741824;
reads bytes(d,64);
modifies nothing;
ensures result==(load64(d+32)>=limit || load64(d+40)>=8388608 ||
    (load64(d+56)==3 && load64(d+48)>=0x100000000-65536) ||
    (load64(d+56)!=3 && load8(d+20)==255 && load8(d+21)==255 && load8(d+22)==255 &&
     load8(d+23)==255 && load8(d+24)==255 && load8(d+25)==255));
fn st_prove_due(d,limit) {return st_due(d,limit);}

// Each traffic state and both pending choices are disjoint from the
// application send buffer, retained signature and multi-channel table.
ensures result==633856;
fn st_prove_layout() {
    let s=4096;let end=s+st_size();
    let tx=st_tx(s);let rx=st_rx(s);
    let first=st_pending(s,0);let second=st_pending(s,1);
    let signature=st_host_signature(s);let data=st_out(s);
    let channels=sc_table(s);let count=sc_limit();
    assert data+65536<=tx && tx+128<=rx && rx+128<=first;
    assert first+8<=second && second+8<=signature && signature+64<=channels;
    assert channels+count*8<=s+595200;
    let kex=st_kex_list(s);let names=st_host_list(s);let blob=st_host_blob(s);
    let sig=st_signature_blob(s);let bn=st_host_max();let sn=st_signature_max();
    assert s+598016<=kex && kex+128<=names;
    assert names+512<=blob && blob+bn<=sig && sig+sn<=end;
    return end-s;
}

requires writable_bytes(s,72);
requires s>0;
reads bytes(s,72);
modifies bytes(s+64,8);
ensures result==(!load64(s+24) && bytes>=16384 && bytes<=1073741824);
ensures !result || load64(s+64)==bytes;
ensures result || load64(s+64)==old(load64(s+64));
fn st_prove_limit(s,bytes) {return ssh_set_rekey_limit(s,bytes);}

// Polling must notice both complete authenticated messages deferred
// by KEX and raw bytes taken from the socket during a blocked write.
requires s>0 && readable_bytes(s,984);
reads bytes(s,984);
modifies nothing;
ensures result==(!load64(s+24) &&
    (load64(s+80)<load64(s+88) || load64(s+968)<load64(s+976)));
fn st_prove_queued(s) {return ssh_channel_queued(s);}

// A queued authenticated packet must fit the input buffer when restored.
// The four-byte length and its body fit together, even for signed inputs
// at the word boundaries.
ensures (result>=0)==(end>=0 && n>=1 && n<=262139 && end<=2097148-n);
ensures result== -1 || (result==end+n+4 && result>end && result<=2097152 && n+5<=262144);
fn st_prove_queue(end,n) {return st_queue_end(end,n);}
