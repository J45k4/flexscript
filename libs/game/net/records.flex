// Portable game networking. Little-endian, signed 64-bit words. Public handles
// own their buffers. Only transient records (never pointers) cross the wire.
// Magic "GM", protocol version 1, packet type 1/2/3.
fn gnet_input_tag() {return 0x474d0101;}
fn gnet_state_tag() {return 0x474d0102;}
fn gnet_edit_tag() {return 0x474d0103;}
fn game_net_input_bytes() {return 40;}
fn game_net_snapshot_bytes(count) {
    if count<1 || count>256 {return 0;}
    return 48+count*72;
}
fn gnet_zero(p,n) {
    let i=0;
    while i<n {store64(p+i,0);i=i+8;}
    return p;
}
fn game_copy_snapshot(dst,src,words) {
    let i=0;
    while i<words {store64(dst+i*8,load64(src+i*8));i=i+1;}
    return words;
}
fn gnet_id(id) {return id>0 && id<=2147483647;}
fn gnet_xyz(x) {return x>= -4000000000000 && x<=4000000000000;}
fn gnet_angles(yaw,pitch) {
    return yaw>= -1000000000 && yaw<=1000000000 && pitch>= -90000 && pitch<=90000;
}
fn gnet_controls(keys,yaw,pitch) {
    return keys>=0 && keys<=65535 && gnet_angles(yaw,pitch);
}
// Input views are valid through the next dequeue or send. Input never
// includes a target player, position, time delta or client-provided tick.
fn game_input_seq(p) {return load64(p+8);}
fn game_input_buttons(p) {return load64(p+16);}
fn game_input_yaw(p) {return load64(p+24);}
fn game_input_pitch(p) {return load64(p+32);}

// Entity: unique id, kind (1 = player), xyz in mm, angles in millidegrees,
// and two game-defined public values. Never store private state in these.
fn game_entity_id(e) {if !e {return 0;}return load64(e);}
fn game_entity_kind(e) {return load64(e+8);}
fn game_entity_x(e) {return load64(e+16);}
fn game_entity_y(e) {return load64(e+24);}
fn game_entity_z(e) {return load64(e+32);}
fn game_entity_yaw(e) {return load64(e+40);}
fn game_entity_pitch(e) {return load64(e+48);}
fn game_entity_flags(e) {return load64(e+56);}
fn game_entity_value(e) {return load64(e+64);}
fn game_entity_place(e,x,y,z) {
    if !e || !gnet_xyz(x) || !gnet_xyz(y) || !gnet_xyz(z) {return 0;}
    store64(e+16,x);store64(e+24,y);store64(e+32,z);return 1;
}
fn game_entity_look(e,yaw,pitch) {
    if !e || !gnet_angles(yaw,pitch) {return 0;}
    store64(e+40,yaw);store64(e+48,pitch);return 1;
}
fn game_entity_state(e,flags,value) {
    if !e {return 0;}
    store64(e+56,flags);store64(e+64,value);return 1;
}
fn gnet_valid_entity(e) {
    return gnet_id(game_entity_id(e)) && game_entity_kind(e)>0 && game_entity_kind(e)<=65535 &&
        gnet_xyz(game_entity_x(e)) && gnet_xyz(game_entity_y(e)) && gnet_xyz(game_entity_z(e)) &&
        gnet_angles(game_entity_yaw(e),game_entity_pitch(e));
}

// Shared handle prefix: world key, visibility limit, edit limit, revision,
// journal, transport scratch, scratch size, simulation tick.
fn game_net_world(h) {return load64(h);}
fn game_net_limit(h) {return load64(h+8);}
fn game_net_revision(h) {return load64(h+24);}
fn game_net_buffer(h) {return load64(h+40);}
fn game_net_capacity(h) {return load64(h+48);}
fn game_net_tick(h) {return load64(h+56);}
fn gnet_create(size,world,visible,edits) {
    let bytes=game_net_snapshot_bytes(visible);
    if !bytes || world<=0 || edits<0 || edits>65536 {return 0;}
    let batch=edits;if batch>64 {batch=64;}
    if bytes<32+batch*40 {bytes=32+batch*40;}
    let h=gnet_zero(alloc(size+bytes+edits*40),size);
    store64(h,world);store64(h+8,visible);store64(h+16,edits);
    store64(h+32,h+size+bytes);store64(h+40,h+size);store64(h+48,bytes);
    return h;
}

// Optional append-only, session-scoped world edits. Revision 1 is the
// first record. Stop at capacity rather than overwriting a late joiner's
// history. Each operation has a positive kind and four opaque game words.
fn game_net_edit(h,revision) {
    if revision<1 || revision>game_net_revision(h) {return 0;}
    return load64(h+32)+(revision-1)*40;
}
fn game_edit_kind(edit) {return load64(edit);}
fn game_edit_word(edit,index) {
    if index<0 || index>=4 {return 0;}
    return load64(edit+8+index*8);
}
fn game_server_edit(s,kind,a,b,c,d) {
    let last=game_net_revision(s);
    if kind<1 || kind>65535 || last>=load64(s+16) {return 0;}
    let e=load64(s+32)+last*40;
    store64(e,kind);store64(e+8,a);store64(e+16,b);store64(e+24,c);store64(e+32,d);
    store64(s+24,last+1);return last+1;
}
fn gnet_accept_edits(c,p,n) {
    if n<72 || load64(p+8)!=game_net_world(c) {return 0;}
    let last=game_net_revision(c);let count=load64(p+24);
    if load64(p+16)!=last || count<1 || count>64 || n!=32+count*40 || last+count>load64(c+16) {return 0;}
    let i=0;
    while i<count {
        let kind=load64(p+32+i*40);
        if kind<=0 || kind>65535 {return 0;}
        i=i+1;
    }
    game_copy_snapshot(load64(c+32)+last*40,p+32,count*5);
    store64(c+24,last+count);return 2;
}
