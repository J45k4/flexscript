import "../route.flex";

// Include unresolved parents in the eight-gateway bound. Arithmetic on
// untrusted caller inputs must not wrap even when the count is negative.
ensures !result || (count>=0 && count<8 && depth>=0 && depth<8);
ensures count<0 || count>=8 || depth<0 || depth>=8 || result==(count+depth<8);
fn sj_prove_room(count,depth) {return sj_room(count,depth);}

ensures result==(count>=1 && count<=8 && index>=0 && index<count);
ensures !result || (index+1>=1 && index+1<=count);
fn sj_prove_step(index,count) {return sj_step(index,count);}

// Forward allocation and reverse cleanup use disjoint entries. The
// largest allowed hop and terminator fit in each parser scratch area.
requires i>=0 && i<8;
ensures result==1248;
fn sj_prove_layout(i) {
    let c=sj_config_slot(0,i);let j=sj_relay_slot(0,i);
    let next=sj_config_slot(0,i+1);let end=sj_relay_slot(0,i+1);
    let size=sj_route_size();
    assert c>=32 && c+8==next && next<=96;
    assert j>=96 && j+8==end && end<=160;
    assert 160+517+1<=704 && 704+517+1<=size;
    return size;
}

requires writable_bytes(4096,32) && readable_bytes(8192,40);
reads bytes(4096,32),bytes(8192,40);
modifies bytes(4120,8);
ensures result==(!load64(8216) && !load64(8200) && load64(8224)==3 &&
    load64(4104)>0 && load64(4104)<=8 && load64(4112)>=0 && load64(4112)<load64(4104));
fn sj_prove_ready() {
    store64(4120,8192);
    return sj_route_ready(4096);
}

// Even a valid route cannot touch another configuration, open a socket,
// or move ownership until a client login has completed on this session.
requires writable_bytes(4096,32) && writable_bytes(8192,40);
reads bytes(4096,32),bytes(8192,40);
modifies bytes(4120,8),bytes(8200,8),bytes(8216,16);
ensures !result;
fn sj_prove_before_login() {
    store64(4120,8192);store64(8216,0);store64(8200,0);
    store64(8224,1);let signed=ssh_route_next(4096);
    store64(8224,2);let trusted=ssh_route_next(4096);
    store64(8224,3);store64(8200,1);let server=ssh_route_next(4096);
    store64(8200,0);store64(8216,1);
    return signed|trusted|server|ssh_route_next(4096);
}

requires writable_bytes(4096,32);
reads bytes(4096,32);
modifies bytes(4120,8);
ensures result==old(load64(4120)) && !load64(4120);
fn sj_prove_first_transfer() {return sj_take_session(4096,0);}

// The previous jump holder loses the borrowed session but retains its
// helper pid. On failure cleanup therefore cannot close the same fd twice.
requires writable_bytes(4096,160) && writable_bytes(8192,16);
requires i>=1 && i<8 && load64(4096+96+(i-1)*8)==8192;
reads bytes(4096,160),bytes(8192,16);
modifies bytes(4120,8),bytes(8192,8);
ensures result==old(load64(4120)) && !load64(4120) && !load64(8192);
ensures load64(8200)==old(load64(8200));
fn sj_prove_transfer(i) {return sj_take_session(4096,i);}
