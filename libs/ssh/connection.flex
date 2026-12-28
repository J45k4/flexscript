// Configuration-aware constructors keep the host trust decision explicit.
// An existing socket may come from a direct connection or an authenticated
// jump. Its ownership always transfers, even on negotiation failure.
import "config.flex";
import "transport.flex";

fn ssh_client_fd_config(fd,c) {
    return ssh_client_fd_options(fd,ssh_config_host(c),ssh_config_port(c),ssh_config_timeout(c),
        ssh_config_kex(c),ssh_config_hostkeys(c),ssh_config_compression(c));
}
// A configured jump must be opened by the routing layer. Refuse to
// silently make a direct connection when the caller supplied a gateway.
fn ssh_connect_config(c) {
    if !ssh_config_host(c) || ssh_config_jump(c) {return 0;}
    let fd=ssh_tcp_connect(ssh_config_host(c),ssh_config_port(c),ssh_config_timeout(c));
    return ssh_client_fd_config(fd,c);
}
