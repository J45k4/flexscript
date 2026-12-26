// Integer-pixel search against the reconstructed LAST picture. A sparse
// frame-wide search supplies a pan candidate. Each block also tests
// neighboring vectors and refines the best match by a small diamond.
import "av1_enc_motion.flex";

fn av1e_abs4(a,b) {
    let mask=0x00ff00ff00ff00ff;
    let v=((a&mask)|0x0100010001000100)-(b&mask);
    let neg=((v>>8)&0x0001000100010001)^0x0001000100010001;
    return ((v&mask)^(255*neg))+neg;
}
fn av1e_sad8(a,b,stride) {
    let sum=0;let i=0;
    while i<8 {
        let v=load64(a);let w=load64(b);
        sum=sum+av1e_abs4(v,w)+av1e_abs4(v>>8,w>>8);
        a=a+stride;b=b+stride;i=i+1;
    }
    let pairs=(sum&0x0000ffff0000ffff)+((sum>>16)&0x0000ffff0000ffff);
    return (pairs&0xffffffff)+(pairs>>32);
}
fn av1e_pan_sad(e,dx,dy,limit) {
    let stride=load64(e+24);let p=e+9216;let end=load64(e+560);
    // At frame start the reconstruction buffer holds the prior source.
    // Measure exact camera movement without quantization noise.
    let ref=load64(e+136)+dy*stride+dx;let sum=0;
    while p<end && sum<limit {
        let diff=load64(p+8)-load8(ref+load64(p));
        if diff<0 {diff=0-diff;}
        sum=sum+diff;p=p+16;
    }
    return sum;
}
fn av1e_pan(e) {
    let w=load64(e+24);let h=load64(e+32);
    if w<32 || h<32 || load64(e+64) {return 0;}
    let p=e+9216;let j=0;
    while j<7 {
        let i=0;
        while i<11 {
            let x=12+((w-25)*(2*i+1))/22;
            let y=12+((h-25)*(2*j+1))/14;
            let pos=y*w+x;store64(p,pos);store64(p+8,load8(load64(e+128)+pos));
            p=p+16;i=i+1;
        }
        j=j+1;
    }
    store64(e+560,p);
    let origin=av1e_pan_sad(e,0,0,20000);
    if origin<77 {return 0;}
    let best=origin;let mv=0;let dy=-12;
    while dy<=12 {
        let dx=-12;
        while dx<=12 {
            let sum=av1e_pan_sad(e,dx,dy,best);
            if sum<best {best=sum;mv=av1e_mv(dx,dy);}
            dx=dx+1;
        }
        dy=dy+1;
    }
    if best*10>=origin*9 {return 0;}
    return mv;
}
fn av1e_vector_cost(v) {
    if !v {return 0;}
    if v<0 {v=0-v;}
    return 3+word_high_bit(v);
}
fn av1e_probe(e,x,y,mv) {
    let dx=av1e_dx(mv);let dy=av1e_dy(mv);
    let stride=load64(e+24);
    // A chain of spatial predictors can drift beyond the initial search
    // window. Bound both the actual displacement and its coded difference.
    if dx< -64 || dx>64 || dy< -64 || dy>64 {return 0;}
    if x+dx<0 || y+dy<0 || x+dx+8>stride || y+dy+8>load64(e+32) {return 0;}
    let pred=load64(e+544);let cost=0;
    if mv!=load64(e+984) && mv!=pred {
        let bits=3+av1e_vector_cost(dx-av1e_dx(pred))+av1e_vector_cost(dy-av1e_dy(pred));
        cost=bits*load64(e+568);
    }
    if cost>=load64(e+576) {return 0;}
    let pos=y*stride+x;let src=load64(e+128)+pos;
    cost=cost+av1e_sad8(src,load64(e+144)+pos+dy*stride+dx,stride);
    if cost>=load64(e+576) {return 0;}
    store64(e+576,cost);store64(e+552,mv);return 1;
}
fn av1e_refine(e,x,y,step) {
    let mv=load64(e+552);let dx=av1e_dx(mv);let dy=av1e_dy(mv);
    av1e_probe(e,x,y,av1e_mv(dx+step,dy));
    av1e_probe(e,x,y,av1e_mv(dx-step,dy));
    av1e_probe(e,x,y,av1e_mv(dx,dy+step));
    av1e_probe(e,x,y,av1e_mv(dx,dy-step));
    return 1;
}
fn av1e_search(e,x,y,dc) {
    let stride=load64(e+24);let pos=y*stride+x;
    let a=load64(e+128)+pos;let b=load64(e+144)+pos;
    let pred=av1e_stack(e,x,y);
    let best=av1e_sad8(a,b,stride);
    store64(e+552,0);store64(e+576,best);
    let lambda=1+load64(e+96)/24;store64(e+568,lambda);
    if !best {return 1;}
    if pred {av1e_probe(e,x,y,pred);}
    let pan=load64(e+248);
    if pan && pan!=pred {av1e_probe(e,x,y,pan);}
    let spatial=0;let i=0;
    while i<8 {
        let j=0;
        while j<8 {
            let diff=load8(a+j)-dc;if diff<0 {diff=0-diff;}
            spatial=spatial+diff;j=j+1;
        }
        a=a+stride;i=i+1;
    }
    if spatial>32*lambda && load64(e+576)>48*lambda {
        let k=0;
        while k<load64(e+512) && k<3 {
            let cand=load64(e+640+8*k);
            if cand && cand!=pred && cand!=pan {av1e_probe(e,x,y,cand);}
            k=k+1;
        }
        if load64(e+576)>96*lambda {av1e_refine(e,x,y,4);}
        if load64(e+576)>48*lambda {av1e_refine(e,x,y,2);}
        if load64(e+576)>24*lambda {av1e_refine(e,x,y,1);}
    }
    return load64(e+576)<=spatial;
}
