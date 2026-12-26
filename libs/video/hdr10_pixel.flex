// Shared by the CPU and texture kernel. Convert BT.2020 NCL limited
// range to PQ RGB, apply the EOTF and return to linear Rec.709. As in
// the renderer a channel value of 4096 represents 203 cd/m².
fn vh_clip(v,top) {if v<0 {return 0;}if v>top {return top;}return v;}
fn vh_linear_pixel(lut,y,u,v) {
    let l=(y-64)*306433+32768;let d=u-512;let e=v-512;
    let r=load64(lut+8*vh_clip((l+441780*e)>>16,4096));
    let g=load64(lut+8*vh_clip((l-49299*d-171173*e)>>16,4096));
    let b=load64(lut+8*vh_clip((l+563655*d)>>16,4096));
    let red=vh_clip((1741151*r-616186*g-76389*b+524288)>>20,65535);
    let green=vh_clip((1187932*g-130600*r-8756*b+524288)>>20,65535);
    let blue=vh_clip((1173074*b-19033*r-105465*g+524288)>>20,65535);
    return red|(green<<16)|(blue<<32)|(4096<<48);
}
// SDR monitor. Preserve midtones, roll the brightest channel toward
// display white above 60% and apply the same gain to the other channels.
fn vh_monitor_pixel(lut,pixel) {
    let r=pixel&65535;let g=(pixel>>16)&65535;let b=(pixel>>32)&65535;
    let peak=r;if g>peak {peak=g;}if b>peak {peak=b;}
    if peak>2458 {
        let t=peak-2458;let mapped=2458+1638*t/(1638+t);
        r=(r*mapped+peak/2)/peak;g=(g*mapped+peak/2)/peak;b=(b*mapped+peak/2)/peak;
    }
    let table=lut+32776;
    return 0xff000000|load8(table+r)|(load8(table+g)<<8)|(load8(table+b)<<16);
}
