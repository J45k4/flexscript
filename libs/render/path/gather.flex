import "math.flex";
fn pt_photon_bucket(x,y,z,band,mask) {
    return ((x*73856093)^(y*19349663)^(z*83492791)^(band*376783))&mask;
}
fn pt_photon_distance(p,t,r) {
    let a=load64(t+16)-load64(p);let b=load64(t+24)-load64(p+8);let c=load64(t+32)-load64(p+16);
    if film_abs(a)>=r || film_abs(b)>=r || film_abs(c)>=r {return 0;}
    let square=a*a+b*b+c*c;
    if square>=r*r || film_abs(pt_dot(p+80,a,b,c))*4>r {return 0;}
    let normal=load64(t+40);
    let nx=((normal&65535)^32768)-32768;
    let ny=(((normal>>16)&65535)^32768)-32768;
    let nz=((normal>>32)^32768)-32768;
    if pt_dot(p+80,nx,ny,nz)<14200 {return 0;}
    // Work in relative coordinates to avoid losing distance precision.
    let u=pt_div16(a,r)>>4;let v=pt_div16(b,r)>>4;let w=pt_div16(c,r)>>4;
    return pt_max(0,4096-((u*u+v*v+w*w)>>12));
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;let o=load64(p+64);
    if !o || !load64(p+48) {return 0;}
    // The frequency of receiver deposits already includes 1-transmission.
    // Applying that factor again would darken mixed-material receivers.
    let lambert=4096-pt_metal(p);
    if !lambert || pt_transmission(p)==4096 {return 0;}
    let map=gpu_launch_word(5);let shift=load64(map+8);let r=load64(map+16);
    let band=load64(p+152)&255;
    let red=0;let green=0;let blue=0;
    let z=(load64(p+16)-r)>>shift;
    while z<=((load64(p+16)+r)>>shift) {
        let y=(load64(p+8)-r)>>shift;
        while y<=((load64(p+8)+r)>>shift) {
            let x=(load64(p)-r)>>shift;
            while x<=((load64(p)+r)>>shift) {
                let key=pt_photon_bucket(x,y,z,band,load64(map));
                let at=load64(map+40+8*key);
                while at {
                    let t=map+at;
                    // Verify cell coordinates, since distinct keys can hash
                    // to the same bucket and a query may visit either cell.
                    if load64(t+8)==o && load64(t+56)==band && (load64(t+16)>>shift)==x &&
                       (load64(t+24)>>shift)==y && (load64(t+32)>>shift)==z {
                        let k=pt_photon_distance(p,t,r);
                        let c=load64(t+48);red=red+((c&65535)*k>>12);
                        green=green+(((c>>16)&65535)*k>>12);blue=blue+((c>>32)*k>>12);
                    }
                    at=load64(t);
                }
                x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    let norm=load64(map+24);
    let light=film_pack(red*norm>>24,green*norm>>24,blue*norm>>24);
    let diffuse=film_scale(pt_product(light,load64(p+112)),lambert);
    store64(p+56,film_sum(load64(p+56),pt_product(load64(p+48),diffuse)));return 0;
}
fn main(){return 78;}
