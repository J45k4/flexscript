import "../channel.flex";

// The peer cannot inflate a uint32 window through wraparound.
ensures result>= -1 && result<=0xffffffff;
ensures (result>=0)==(window>=0 && window<=0xffffffff && delta>=0 && delta<=0xffffffff-window);
ensures result<0 || (result==window+delta && result>=window);
fn sc_prove_credit(window,delta) {return sc_credit(window,delta);}

// Given an accepted packet, the buffered count plus remaining credit
// cannot exceed the allocation. Include negative or oversized arguments.
ensures !result || (n>=0 && n<=32768 && used>=0 && used+n<=262144);
ensures !result || (window>=n && window<=262144 && window-n>=0);
ensures !result || used<=262144-window;
fn sc_prove_receive(window,used,n) {return sc_can_receive(window,used,n);}

requires head>=0 && head<262144 && used>=0 && used<=262144;
ensures result>=0 && result<262144;
ensures head+used>=262144 || result==head+used;
ensures head+used<262144 || result==head+used-262144;
fn sc_prove_index(head,used) {return sc_index(head,used);}

requires at>=0 && at<262144 && n>=0 && n<=262144;
ensures result>=0 && result<=n && at+result<=262144;
ensures result==n || at+result==262144;
ensures n-result<=at;
ensures result!=0 || n==0;
fn sc_prove_split(at,n) {return sc_part(at,n);}

requires writable_bytes(q,40);
reads bytes(q,40);
modifies bytes(q+8,32);
ensures result==(!old(load64(q+16)) && max!=0);
ensures !result || (load64(q+8)==id && load64(q+16)==1 && load64(q+24)==credit && load64(q+32)==max);
ensures result || (load64(q+8)==old(load64(q+8)) && load64(q+16)==old(load64(q+16))
    && load64(q+24)==old(load64(q+24)) && load64(q+32)==old(load64(q+32)));
fn sc_prove_establish(q,id,credit,max) {return sc_establish(q,id,credit,max);}

// Prove against the actual session layout. No send credit before login,
// after either CLOSE, after local EOF, or pending server authorization.
requires writable_bytes(4096,120) && writable_bytes(8192,184);
requires credit>=0 && credit<=0xffffffff && packet>0 && packet<=0xffffffff;
reads bytes(4096,120),bytes(8192,184);
modifies bytes(4208,8),bytes(8216,16);
ensures result>=0 && result<=32768;
ensures !result || (load64(4120)==0 && load64(4128)==3 && load64(8208)==1);
ensures !result || (!load64(8264) && !load64(8280) && !load64(8288) && !load64(8368));
ensures result<=credit;
ensures result<=packet;
fn sc_prove_send_policy(credit,packet) {
    store64(4208,8192);store64(8216,credit);store64(8224,packet);
    return ssh_channel_capacity(4096);
}

// The channel accessor can return a pointer only for an authenticated,
// live session. Check an arbitrary phase, failure state and channel slot.
requires s>0 && readable_bytes(s,120);
reads bytes(s,120);
modifies nothing;
ensures !result || (!load64(s+24) && load64(s+32)==3 && result==load64(s+112));
ensures load64(s+24) || load64(s+32)!=3 || result==load64(s+112);
fn sc_prove_access(s) {return sc_get(s);}

// Model the point after the client has matched its host pin, before
// login. No channel pointer, data buffer, stream tag, allocation or
// transport operation is needed to reject the calls.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8),bytes(4120,16);
ensures result==0;
fn sc_prove_no_channel(p,n,stream) {
    store64(4104,0);store64(4120,0);store64(4128,2);
    let a=sc_allocate(4096,0);let b=sc_allocate(4096,1);
    let sent=ssh_channel_write(4096,p,n);
    let received=ssh_channel_read(4096,p,n,stream);
    let eof=ssh_channel_send_eof(4096);
    let pump=ssh_channel_pump(4096);
    let rekey=ssh_rekey(4096);
    assert received== -1;
    return a|b|sent|eof|pump|rekey;
}

ensures result==(cols>0 && rows>0 && cols<65536 && rows<65536);
fn sc_prove_dimensions(cols,rows) {return sc_size_ok(cols,rows);}

// For an arbitrary window-change, zero leaves that dimension unchanged.
// A suffix invalidates the entire request without altering either value.
requires writable_bytes(4096,160) && writable_bytes(8192,32);
requires readable_bytes(12288,17);
requires size==16 || size==17;
reads bytes(4096,160),bytes(8192,32),bytes(12288,17);
modifies bytes(4240,16),bytes(8192,32);
ensures result==(size==16);
ensures result || (load64(4240)==old(load64(4240)) && load64(4248)==old(load64(4248)));
fn sc_prove_resize(size) {
    let cols=cr_load32be(12288);let rows=cr_load32be(12292);
    let before=load64(4240);let height=load64(4248);
    let c=sw_begin(8192,12288,size);
    let ok=sc_dimensions(4096,c,0);
    assert !ok || (cols && load64(4240)==cols) || (!cols && load64(4240)==before);
    assert !ok || (rows && load64(4248)==rows) || (!rows && load64(4248)==height);
    return ok;
}
