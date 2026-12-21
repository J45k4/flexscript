import "common.flex";

// A single padded launch also initializes the two ghost rings. Closed walls
// are insulating. A vent admits ambient air and has zero gauge pressure.
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let mode=gpu_launch_word(1);
    let x=gas_kx();let y=gas_ky();let z=gas_kz();
    if mode==3 {
        let p=n+4;
        if x>=p || y>=p || z>=p {return 0;}
        if x>=2 && x<n+2 && y>=2 && y<n+2 && z>=2 && z<n+2 {return 0;}
        let m=3;
        if gpu_launch_word(2) && y>=n+2 {m=4;}
        let at=(x+p*(y+p*z))*8;
        store64(input+at,m<<48);store64(output+at,m<<48);
        return 0;
    }
    if x>=n || y>=n || z>=n {return 0;}
    let at=gas_offset(n,x,y,z);
    let to=(x+n*(y+n*z))*8;
    if mode==1 {store64(output+at,load64(input+to));return 0;}
    let c=load64(input+at);
    if mode==2 {
        if gas_material(c) {c=0;}
        else {c=gas_smoke(c)|(gas_min(gas_energy(c),4096)<<16);}
    }
    store64(output+to,c);
    return 0;
}
fn main() {return 78;}
