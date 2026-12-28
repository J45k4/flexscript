// Trusted launcher. Build its sibling worker.flex with the exact grants
// documented in ../sandbox.md. No PATH search, shell, agent or key discovery.
import "../sandbox-broker.flex";
import "io.flex";

fn sb_usage() {
    demo_text(2,"Usage: flexssh-sandbox HOST PORT KNOWN_HOSTS USER key|protected FILE exec COMMAND\n");
    demo_text(2,"       flexssh-sandbox HOST PORT KNOWN_HOSTS USER key|protected FILE shell [TERM]\n");
    demo_text(2,"  protected reads the passphrase from descriptor 3, ending at EOF or LF.\n");
    return 2;
}
fn main(argc,argv) {
    if argc<8 || argc>9 {return sb_usage();}
    let host=load64(argv+8);let port=demo_port(load64(argv+16));
    let user=load64(argv+32);let mode=load64(argv+40);let action=load64(argv+56);
    let protected=demo_match(mode,"protected");let shell=demo_match(action,"shell");
    if (!protected && !demo_match(mode,"key"))
       || (!shell && (!demo_match(action,"exec") || argc!=9)) {return sb_usage();}
    let text="xterm-256color";if argc==9 {text=load64(argv+64);}
    let result=sb_launch(host,port,load64(argv+24),user,load64(argv+48),protected,shell,text);
    if result>=0 {return result;}
    if result== -6 {return sb_usage();}
    if result== -2 {return demo_error(0,"SSH connection or key exchange failed");}
    if result== -3 {return demo_error(0,"Untrusted host or unsafe known_hosts");}
    if result== -4 {return demo_error(0,"Login failed");}
    if result== -5 {return demo_error(0,"SSH operation failed");}
    return demo_error(0,"SSH sandbox setup or worker failed");
}
