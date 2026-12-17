// Device-free fixed-point math for the game and render libraries.
// Unit vectors use millionths, angles use millidegrees.
fn fixed3_root(n) {
    if n<=0 {return 0;}let bit=4611686018427387904;let r=0;
    while bit>n {bit=bit>>2;}
    while bit {if n>=r+bit {n=n-r-bit;r=(r>>1)+bit;}else {r=r>>1;}bit=bit>>2;}return r;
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
