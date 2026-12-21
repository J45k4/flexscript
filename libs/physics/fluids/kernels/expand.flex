import "common.flex";

// Dilate occupied bricks into their full 26-neighbour halo. The limiter only
// moves support one cell per axis and conduction moves it one additional cell.
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);
    let nx=(n+7)>>3;let ny=(n+3)>>2;
    let x=gas_kx();let y=gas_ky();let z=gas_kz();
    if x>=nx || y>=ny || z>=ny {return 0;}
    let dx=nx+2;let dy=ny+2;
    let p=input+8*(x+dx*(y+dy*z));
    let active=0;let k=0;
    while k<3 {
        let j=0;
        while j<3 {
            let q=p+8*dx*(j+dy*k);
            active=active|load64(q)|load64(q+8)|load64(q+16);
            j=j+1;
        }
        k=k+1;
    }
    store64(output+8*(x+nx*(y+ny*z)),active!=0);
    return 0;
}
fn main() {return 78;}
