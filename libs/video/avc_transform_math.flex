// H.264 section 8.5. Both decoders use signed 64-bit intermediates.
// avc_tx_put4 stores four results in the CPU block, or in shared memory
// (rows) and the prediction surface (columns) on the device.
fn avc_tx_q4(v,scale) {return (v*scale+8)>>4;}
fn avc_tx_q8(v,scale) {return (v*scale+32)>>6;}
fn avc_tx_add(p,v) {
    let sample=load8(p)+((v+32)>>6);
    if sample<0 {sample=0;}else if sample>255 {sample=255;}
    store8(p,sample);return 0;
}

// Intra16x16 DC uses the four-point Hadamard butterfly.
fn avc_tx4(p,step,a,b,c,d,hadamard) {
    let x=a+c;let y=a-c;let z=(b>>1)-d;let w=b+(d>>1);
    if hadamard {z=b-d;w=b+d;}
    return avc_tx_put4(p,step,0,x+w,y+z,y-z,x-w);
}
fn avc_tx8(p,step,d0,d1,d2,d3,d4,d5,d6,d7) {
    let e0=d0+d4;let e2=d0-d4;
    let e4=(d2>>1)-d6;let e6=d2+(d6>>1);
    let e1=d5-d3-d7-(d7>>1);let e3=d1+d7-d3-(d3>>1);
    let e5=d5+d7-d1+(d5>>1);let e7=d1+d3+d5+(d1>>1);
    let f0=e0+e6;let f2=e2+e4;let f4=e2-e4;let f6=e0-e6;
    let f1=e1+(e7>>2);let f3=e3+(e5>>2);
    let f5=(e3>>2)-e5;let f7=e7-(e1>>2);
    avc_tx_put4(p,step,0,f0+f7,f2+f5,f4+f3,f6+f1);
    return avc_tx_put4(p,step,4,f6-f1,f4-f3,f2-f5,f0-f7);
}
