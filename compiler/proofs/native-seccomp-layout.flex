// The four descriptor layouts include their header, every comparison
// and both terminal actions. Use disjoint fixed buffers with symbolic
// counts and unconstrained table contents, including empty grants.
import "../seccomp-filter.flex";

requires n>=0 && n<=128;
requires readable_bytes(16384,1032);
requires writable_bytes(4096,1080);
modifies bytes(4096,1080);
ensures n || result==4096;
ensures !n || result==4096+(7+n)*8;
fn sc_prove_io_rule(n) {return ns_rule(4096,0,16384,n);}

requires n>=0 && n<=128;
requires readable_bytes(16384,1032);
requires writable_bytes(4096,1224);
modifies bytes(4096,1224);
ensures n || result==4096;
ensures !n || result==4096+(25+n)*8;
fn sc_prove_connected_rule(n) {return ns_rule(4096,44,16384,n);}

requires n>=0 && n<=128;
requires readable_bytes(16384,1032);
requires writable_bytes(4096,1128);
modifies bytes(4096,1128);
ensures n || result==4096;
ensures !n || result==4096+(13+n)*8;
fn sc_prove_shutdown_rule(n) {return ns_rule(4096,48,16384,n);}

requires n>=0 && n<=128;
requires readable_bytes(16384,1032);
requires writable_bytes(4096,1240);
modifies bytes(4096,1240);
ensures n || result==4096;
ensures !n || result==4096+(27+n)*8;
fn sc_prove_fcntl_rule(n) {return ns_rule(4096,72,16384,n);}

ensures (result==0)==(r<0 || r>128 || w<0 || w>128 || s<0 || s>128);
ensures !result || (result>=59 && result<=1080 && result*8<=12288);
ensures !result || (r+6<=255 && w+6<=255 && s+26<=255);
fn sc_prove_length(r,w,s) {
    let count=ns_length(r,w,s);
    if count {
        assert r>=0 && r<=128 && w>=0 && w<=128 && s>=0 && s<=128;
        assert 5*s>=0 && 5*s<=640;
        assert r+w>=0 && r+w<=256;
        let base=59+r+w+5*s;
        assert base>=59 && base<=955;
    }
    return count;
}
