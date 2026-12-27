import "../transport.flex";

// Check the rekey triggers against the six high octets of the actual
// counter, independently of the two uint32 loads in the implementation.
requires readable_bytes(d,64);
requires limit>=16384 && limit<=1073741824;
reads bytes(d,64);
modifies nothing;
ensures result==(load64(d+32)>=limit || load64(d+40)>=8388608 ||
    (load8(d+20)==255 && load8(d+21)==255 && load8(d+22)==255 &&
     load8(d+23)==255 && load8(d+24)==255 && load8(d+25)==255));
fn st_prove_due(d,limit) {return st_due(d,limit);}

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
