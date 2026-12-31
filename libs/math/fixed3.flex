// Device-free fixed-point math for the game and render libraries.
// Unit vectors use millionths, angles use millidegrees.
fn fixed3_root(n) {
    if n<=0 {return 0;}
    // Start above sqrt(n), then converge monotonically to its integer floor.
    let x=n;let shift=1;
    if x>=4294967296 {x=x>>32;shift=shift+16;}
    if x>=65536 {x=x>>16;shift=shift+8;}
    if x>=256 {x=x>>8;shift=shift+4;}
    if x>=16 {x=x>>4;shift=shift+2;}
    if x>=4 {shift=shift+1;}
    let r=1<<shift;
    let next=(r+n/r)/2;
    while next<r {r=next;next=(r+n/r)/2;}
    return r;
}
fn fixed3_normalize(v) {
    let largest=0;let i=0;while i<3 {let x=load64(v+i*8);if x<0 {x=-x;}if x>largest {largest=x;}i=i+1;}
    if !largest {return 0;}let scale=(largest+999999)/1000000;
    i=0;let length=0;while i<3 {let x=load64(v+i*8)/scale;store64(v+i*8,x);length=length+x*x;i=i+1;}
    length=fixed3_root(length);if !length {return 0;}
    i=0;while i<3 {store64(v+i*8,load64(v+i*8)*1000000/length);i=i+1;}return 1;
}
fn fixed3_cross(out,a,b) {
    store64(out,(load64(a+8)*load64(b+16)-load64(a+16)*load64(b+8))/1000000);
    store64(out+8,(load64(a+16)*load64(b)-load64(a)*load64(b+16))/1000000);
    store64(out+16,(load64(a)*load64(b+8)-load64(a+8)*load64(b))/1000000);return 0;
}

fn fixed3_sin(angle) {
    if angle%180000==0 {return 0;}
    if angle%360000==90000 || angle%360000==-270000 {return 1000000;}
    if angle%360000==-90000 || angle%360000==270000 {return -1000000;}
    while angle>180000 {angle=angle-360000;}
    while angle<-180000 {angle=angle+360000;}
    if angle>90000 {angle=180000-angle;}
    if angle<-90000 {angle=-180000-angle;}
    let x=angle*3141593/180000;
    let sq=x*x/1000000;
    let term=x;let sum=x;let i=1;
    while i<8 {
        term=-term*sq/(1000000*(i*2)*(i*2+1));
        sum=sum+term;i=i+1;
    }
    return sum;
}
fn fixed3_cos(angle) {return fixed3_sin(angle+90000);}

// Signed angle atan2(y, x) in millidegrees [-180000, +180000], pure integer.
fn fixed3_atan2_mdeg(y,x) {
    if !x && !y {return 0;}
    let ax=x;if ax<0 {ax=-ax;}
    let ay=y;if ay<0 {ay=-ay;}
    while ax>1000000000 || ay>1000000000 {ax=ax/2;ay=ay/2;}
    if !ax && !ay {return 0;}
    let a=ax;let b=ay;let swap=0;
    if ay>ax {a=ay;b=ax;swap=1;}
    let lo=0;let hi=45000;
    while lo<hi {
        let mid=(lo+hi+1)/2;
        if b*fixed3_cos(mid)>=a*fixed3_sin(mid) {lo=mid;}
        else {hi=mid-1;}
    }
    let ang=lo;
    if swap {ang=90000-ang;}
    if x<0 {ang=180000-ang;}
    if y<0 {ang=-ang;}
    return ang;
}
