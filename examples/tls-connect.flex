// Authenticate a TLS server without sending any application data.
import "tls";

fn example_port(p) {
    let port=0;
    while load8(p) {
        let c=load8(p);
        if c<48 || c>57 {return 0;}
        port=port*10+c-48;
        if port>65535 {return 0;}
        p=p+1;
    }
    return port;
}
fn main(argc,argv) {
    if argc<2 || argc>4 {
        let text="Usage: tls-connect HOST [PORT [CA-PATH]]\n";
        syscall(1,2,text,snd_len(text),0,0,0);
        return 2;
    }
    let host=load64(argv+8);let port=443;
    if argc>=3 {port=example_port(load64(argv+16));if !port {return 2;}}
    let stream=0;let trust=0;
    if argc==4 {
        trust=tls_trust_file(load64(argv+24));
        if trust {stream=tls_open_with(host,port,trust,10000,0);}
    }else {
        stream=tls_open(host,port,10000);
    }
    let version=tls_stream_version(stream);
    tls_stream_close(stream);
    tls_trust_free(trust);
    if !version {
        let text="TLS connection or authentication failed\n";
        syscall(1,2,text,snd_len(text),0,0,0);
        return 1;
    }
    let label="TLS 1.2\n";
    if version==0x0304 {label="TLS 1.3\n";}
    return syscall(1,1,label,8,0,0,0)!=8;
}
