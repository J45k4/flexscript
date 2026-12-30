// The SSH transport shares its deadline between name lookup and TCP.
// Check the system resolver directly, since public SSH APIs short-circuit
// localhost and numeric addresses before consulting any resolver.
import "../../libs/ssh/net.flex";

fn test_ssh_stream(listener,client,clock) {
    if client<0 {return 1;}
    let peer=ssh_tcp_accept(listener,2000);
    if peer<0 {return 2;}
    if syscall(72,client,1,0,0,0,0)!=1 || syscall(72,peer,1,0,0,0,0)!=1 {return 3;}
    if syscall(72,peer,2,0,0,0,0) || syscall(72,peer,1,0,0,0,0) {return 4;}
    if syscall(72,peer,2,1,0,0,0) || syscall(72,peer,1,0,0,0,0)!=1 {return 5;}
    let end=sn_now()+2000;
    if !sn_write(client,"stream",6,end) || !sn_exact(peer,clock+16,6,end,clock)
        || !crypto_equal(clock+16,"stream",6) {return 6;}
    if syscall(48,client,1,0,0,0,0) || sn_read(peer,clock+16,1,end) {return 7;}
    if sn_close(client) || sn_close(peer) {return 8;}
    return 0;
}

fn main() {
    let rows=cr_alloc(544);
    if !rows || !sn_windows() {return 1;}
    let clock=rows+512;
    let listener=ssh_tcp_listen(0,4);
    let port=ssh_tcp_port(listener);
    if port<=0 || ssh_tcp_listen(port,4)!= -1 {return 2;}
    if sn_win_lookup("localhost",port,rows,sn_now(),clock) {return 3;}
    let end=sn_now()+3000;
    let count=sn_win_lookup("127.0.0.1",port,rows,end,clock);
    if count<1 || count>16 {return 4;}
    let rc=test_ssh_stream(listener,sn_dial(rows,count,end,clock),clock);
    if rc {return 10+rc;}
    rc=test_ssh_stream(listener,ssh_tcp_connect("LoCalHost.",port,2000),clock);
    if rc {return 20+rc;}
    cr_free(rows,544);
    return sn_close(listener);
}
