// Resolve the entire route before connecting. The last configuration is
// caller-owned. A route owns only its gateway configurations, the current
// session and, in reverse order of creation, each direct-tcpip relay.
import "jump.flex";

fn sj_until(p,n,b) {
    let i=0;
    while i<n && load8(p+i)!=b {i=i+1;}
    return i;
}
// Parse each destination independently. Jump settings always come
// from that alias, never from the destination's -p, -i or host key.
fn sj_resolve_target(c,spec,file,jump,buf) {
    let n=scfg_len(spec,518);if n<1 {return 0;}
    scfg_save(buf,spec,n);
    let at=sj_until(buf,n,64);
    if at<n {
        if !at || at>255 {return 0;}
        store8(buf+at,0);
        if !ssh_config_set(c,"User",buf) {return 0;}
        buf=buf+at+1;n=n-at-1;
    }
    if !n {return 0;}
    if jump {
        let stop=sj_until(buf,n,58);
        if load8(buf)==91 {
            stop=sj_until(buf,n,93);
            if stop==n {return 0;}
            stop=stop+1;
        }
        if stop<n {
            if load8(buf+stop)!=58 || !ssh_config_set(c,"Port",buf+stop+1) {return 0;}
            store8(buf+stop,0);
        }
    }
    return ssh_config_resolve(c,buf,file);
}
// 0 borrowed destination, 8 gateway count, 16 current endpoint (-1 new),
// 24 current session, 32..95 configs, 96..159 relay owners, 160/704
// scratch for one NUL-terminated gateway and its parsed user/host/port.
fn sj_route_size() {return 1248;}
fn sj_max_hops() {return 8;}
fn sj_config_slot(r,i) {return r+32+i*8;}
fn sj_relay_slot(r,i) {return r+96+i*8;}
fn sj_room(count,depth) {
    return count>=0 && count<sj_max_hops() && depth>=0 && depth<sj_max_hops()-count;
}
fn sj_step(index,count) {
    return count>=1 && count<=sj_max_hops() && index>=0 && index<count;
}
fn ssh_route_count(r) {if r<=0 {return -1;}return load64(r+8);}
fn ssh_route_config(r,i) {
    let count=ssh_route_count(r);
    if i<0 || i>count {return 0;}
    if i==count {return load64(r);}
    return load64(sj_config_slot(r,i));
}
fn ssh_route_session(r) {if r<=0 {return 0;}return load64(r+24);}
fn sj_same(a,b) {
    let name=ssh_config_host(a);
    return ssh_config_port(a)==ssh_config_port(b) && sw_eq(name,sw_len(name),ssh_config_host(b));
}
fn sj_append(r,c) {
    let count=ssh_route_count(r);
    if !sj_room(count,0) || sj_same(c,load64(r)) {return 0;}
    let i=0;
    while i<count {
        if sj_same(c,ssh_route_config(r,i)) {return 0;}
        i=i+1;
    }
    store64(sj_config_slot(r,count),c);store64(r+8,count+1);
    return 1;
}
// Each gateway can itself specify a route. Recursion is bounded even
// before any entries have been appended, including cyclic alias graphs.
fn sj_collect(r,c,home,user,file,depth) {
    let list=ssh_config_jump(c);
    if !list {return 1;}
    let n=sw_len(list);let at=0;
    while at<n {
        if !sj_room(ssh_route_count(r),depth) {return 0;}
        let size=scfg_hop_size(list+at,n-at);
        if size<1 || size>517 {return 0;}
        scfg_save(r+160,list+at,size);
        let other=ssh_config_new(home,user);
        if !other {return 0;}
        if (ssh_config_batch(c) && !ssh_config_set(other,"BatchMode","yes"))
            || !sj_resolve_target(other,r+160,file,1,r+704)
            || (ssh_config_control(other) && !ssh_config_master(other))
            || !sj_collect(r,other,home,user,file,depth+1) || !sj_append(r,other) {
            ssh_config_free(other);return 0;
        }
        at=at+size+1;
    }
    return at==n+1;
}
fn ssh_route_free(r) {
    if r<=0 {return 0;}
    let at=load64(r+16);let ok=1;
    // The top jump owns its session. Every previous holder relinquished
    // its socket before forking the next helper and only owns a PID.
    if !at {ssh_close(load64(r+24));}
    while at>0 {
        at=at-1;
        if !ssh_jump_close(load64(sj_relay_slot(r,at))) {ok=0;}
    }
    let i=0;
    while i<ssh_route_count(r) {ssh_config_free(ssh_route_config(r,i));i=i+1;}
    cr_free(r,sj_route_size());return ok;
}
fn ssh_route_new(c,home,local_user,file) {
    if !ssh_config_host(c) {return 0;}
    let r=cr_alloc(sj_route_size());if !r {return 0;}
    store64(r,c);store64(r+16,-1);
    if !sj_collect(r,c,home,local_user,file,0) {ssh_route_free(r);return 0;}
    return r;
}
// All session pointers are borrowed. Verify and authenticate each one
// against the matching configuration before advancing to the next.
fn ssh_route_open(r) {
    if r<=0 || load64(r+16)!= -1 {return 0;}
    let s=ssh_connect_config(ssh_route_config(r,0));
    store64(r+16,0);store64(r+24,s);return s;
}
fn sj_route_ready(r) {
    let s=ssh_route_session(r);
    if !s || !ssh_authenticated(s) || st_server(s) {return 0;}
    return sj_step(load64(r+16),ssh_route_count(r));
}
// ssh_jump_open_config consumes s unconditionally. On failure all
// remaining owners still belong to r and the session cannot be reused.
fn sj_take_session(r,i) {
    let s=ssh_route_session(r);
    if i {store64(load64(sj_relay_slot(r,i-1)),0);}
    store64(r+24,0);
    return s;
}
fn ssh_route_next(r) {
    if !sj_route_ready(r) {return 0;}
    let i=load64(r+16);
    let user=ssh_authenticated_user(ssh_route_session(r));
    if !user || !sw_eq(user,sw_len(user),ssh_config_user(ssh_route_config(r,i))) {return 0;}
    let j=ssh_jump_open_config(sj_take_session(r,i),ssh_route_config(r,i+1));
    if !j {return 0;}
    store64(sj_relay_slot(r,i),j);store64(r+16,i+1);
    let dest=ssh_jump_session(j);store64(r+24,dest);
    return dest;
}
