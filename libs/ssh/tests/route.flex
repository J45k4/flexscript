// Resolve complete gateway lists without opening a socket or reading
// either the user's or the system's configuration.
import "../route.flex";

fn rt_eq(p,want) {return p && sw_eq(p,sw_len(p),want);}
fn rt_target(list) {
    let c=ssh_config_new("/home/test","local");
    if !c || !ssh_config_set(c,"User","remote") || !ssh_config_set(c,"Port","2222")
        || !ssh_config_set(c,"BatchMode","yes") || !ssh_config_set(c,"Compression","yes")
        || !ssh_config_set(c,"IdentityFile","~/destination")
        || !ssh_config_set(c,"ProxyJump",list) || !ssh_config_resolve(c,"DEST","none") {
        return ssh_config_free(c);
    }
    return c;
}
fn rt_check(c,r,n) {
    if !r || ssh_route_count(r)!=n || ssh_route_config(r,n)!=c || ssh_route_config(r,-1)
        || ssh_route_config(r,n+1) || ssh_route_session(r) || ssh_route_next(r) {return 1;}
    let i=0;
    while i<n {
        let hop=ssh_route_config(r,i);
        if !hop || !ssh_config_batch(hop) || ssh_config_compression(hop)
            || ssh_config_explicit_identities(hop) || ssh_config_jump(hop) {return 2;}
        if !i {
            if !rt_eq(ssh_config_host(hop),"2001:db8::1") || ssh_config_port(hop)!=2201
                || !rt_eq(ssh_config_user(hop),"alice") {return 3;}
        }else {
            if !rt_eq(ssh_config_user(hop),"local") || ssh_config_port(hop)!=22
                || sw_len(ssh_config_host(hop))!=1 || load8(ssh_config_host(hop))!=96+i {return 4;}
        }
        i=i+1;
    }
    return 0;
}
fn rt_resolve(list,n) {
    let c=rt_target(list);
    if !c {return 5;}
    let r=ssh_route_new(c,"/home/test","local","none");
    let rc=rt_check(c,r,n);
    if !ssh_route_free(r) {return 6;}
    // The destination is still owned by the caller, even on a direct route.
    if !rt_eq(ssh_config_host(c),"dest") || ssh_config_port(c)!=2222
        || !rt_eq(ssh_config_user(c),"remote") || !ssh_config_compression(c)
        || !rt_eq(ssh_config_identity(c,0),"/home/test/destination") {return 7;}
    ssh_config_free(c);
    return rc;
}
fn rt_rejected(list) {
    let c=rt_target(list);
    if !c {return 0;}
    let r=ssh_route_new(c,"/home/test","local","none");
    if r {ssh_route_free(r);}
    let ok=!r && rt_eq(ssh_config_host(c),"dest");
    ssh_config_free(c);
    return ok;
}
fn main() {
    if ssh_route_new(0,0,0,0) || ssh_route_count(0)!= -1 || ssh_route_config(0,0)
        || ssh_route_open(0) || ssh_route_next(0) || ssh_route_free(0) {return 8;}
    let rc=rt_resolve("none",0);
    if !rc {rc=rt_resolve("alice@[2001:DB8::1]:2201",1);}
    if !rc {rc=rt_resolve("alice@[2001:DB8::1]:2201,a,b,c,d,e,f,g",8);}
    if rc {return rc;}
    if rt_target("a,b,c,d,e,f,g,h,i") || rt_target("a,,b") || rt_target("a,") {return 9;}
    if !rt_rejected("a,b,A:22") || !rt_rejected("a,b,other@dest:2222") {return 10;}
    return 0;
}
