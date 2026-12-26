import "core.flex";

// VP8L numbers four-channel pixels as 0xAARRGGBB. Keep that representation
// for the color hash, meta images and transforms, then swap R and B at the
// boundary with the library's RGBA8 planes.
fn wpl_swap(p) {
    return (p&0xff00ff00)|((p&255)<<16)|((p>>16)&255);
}
fn wpl_add(a,b) {
    return (((a&0xff00ff)+(b&0xff00ff))&0xff00ff)|
           (((a&0xff00ff00)+(b&0xff00ff00))&0xff00ff00);
}
fn wpl_average(a,b) {return (a&b)+(((a^b)&0xfefefefe)>>1);}
fn wpl_clamp(x) {if x<0 {return 0;}if x>255 {return 255;}return x;}
fn wpl_subsample(n,bits) {return (n+(1<<bits)-1)>>bits;}

// ALPH filters reference the reconstructed, unfiltered alpha bytes. The
// top row falls back to left, and the first column falls back to above.
fn wp_alpha_predict(p,stride,x,y,filter) {
    if !x {if !y {return 0;}return load8(p-stride);}
    if !y || filter==1 {return load8(p-4);}
    if filter==2 {return load8(p-stride);}
    return wpl_clamp(load8(p-4)+load8(p-stride)-load8(p-stride-4));
}

// Canonical prefix codes are read most significant bit first within an
// otherwise little-endian bit stream. All code lengths are at most 15.
fn wpl_reverse(code,n) {
    code=((code&0x5555)<<1)|((code>>1)&0x5555);
    code=((code&0x3333)<<2)|((code>>2)&0x3333);
    code=((code&0x0f0f)<<4)|((code>>4)&0x0f0f);
    return (((code&255)<<8)|(code>>8))>>(16-n);
}

// RFC 9649 section 3.7.2.1.2, permutation of the 19 code-length symbols.
fn wpl_order(k) {return load8("RSABCDEFQGHIJKLMNOP"+k)-65;}

// RFC 9649 figure 20. Each byte packs y in the high nibble and 8-x in
// the low nibble. A scan-line distance is y*width+x, with a minimum of 1.
fn wpl_plane(table) {
    store64(table,0x2927062819170718);store64(table+8,0x393705382a261a16);
    store64(table+16,0x04482b253a361b15);store64(table+24,0x4a463b351c144947);
    store64(table+32,0x033c344b45582c24);store64(table+40,0x2d235a561d135957);
    store64(table+48,0x02683d335b554c44);store64(table+56,0x2e226a661e126967);
    store64(table+64,0x3e326b654d435c54);store64(table+72,0x1f115d5379770178);
    store64(table+80,0x2f217a764e426c64);store64(table+88,0x5e526d633f317b75);
    store64(table+96,0x6220104f417c7400);store64(table+104,0x72405f517d73306e);
    store64(table+112,0x70607f71506f617e);
    return table;
}
fn wpl_distance(table,width,code) {
    if code>120 {return code-120;}
    let offset=load8(table+code-1);
    let d=(offset>>4)*width+8-(offset&15);
    if d<1 {return 1;}return d;
}

fn wpl_predict(mode,left,top,tl,tr) {
    if !mode {return 0xff000000;}
    if mode==1 {return left;}if mode==2 {return top;}
    if mode==3 {return tr;}if mode==4 {return tl;}
    if mode==5 {return wpl_average(wpl_average(left,tr),top);}
    if mode==6 {return wpl_average(left,tl);}
    if mode==7 {return wpl_average(left,top);}
    if mode==8 {return wpl_average(tl,top);}
    if mode==9 {return wpl_average(top,tr);}
    if mode==10 {return wpl_average(wpl_average(left,tl),wpl_average(top,tr));}
    let k=0;let sum=0;
    while k<32 {
        let a=(left>>k)&255;let b=(top>>k)&255;let c=(tl>>k)&255;
        if mode==11 {
            // Distance to left minus distance to top for the estimate L+T-TL.
            let dl=b-c;let dt=a-c;
            if dl<0 {dl=-dl;}if dt<0 {dt=-dt;}
            sum=sum+dl-dt;
        }else {
            let v=a+b-c;
            if mode==13 {let avg=(a+b)>>1;v=avg+(avg-c)/2;}
            sum=sum|(wpl_clamp(v)<<k);
        }
        k=k+8;
    }
    if mode==11 {if sum<0 {return left;}return top;}
    return sum;
}
