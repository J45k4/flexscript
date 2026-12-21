// Flight-order reference for native_route in examples/droplet/native/camera.flex.
// Emit signed integer world coordinates in flight order.
fn main() {
    let buf=syscall(9,0,48000,3,34,-1,0);
    let id=0;
    while id<2000 {
        let deck=id/200;
        let row=(id/20)%10;
        let col=id%20;
        if (id/20)%2==1 {col=19-col;}
        if deck%2==1 {row=9-row;}
        store64(buf+24*id,col*15);
        store64(buf+24*id+8,-row*11);
        store64(buf+24*id+16,-deck*15);
        id=id+1;
    }
    return syscall(1,1,buf,48000,0,0,0)!=48000;
}
