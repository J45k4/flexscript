// Independent CPU oracle: exhaust the entire difference lattice without
// marching or rounding cells. Use Q14 for the perpendicular distance.
// Omit grazing comparisons within 0.001 world units.
fn rt_reference(p) {
    let dx=load64(p+24);let dy=load64(p+32);let dz=load64(p+40);
    let best=400*1048576;let hit=0;let a= -19;
    while a<=19 {
        let x=a*15728640-load64(p);let b= -9;
        while b<=9 {
            let y=b*11534336-load64(p+8);let c= -9;
            while c<=9 {
                let z=c*15728640-load64(p+16);
                let along=(x*dx+y*dy+z*dz)/1048576;
                if along>0 && along<best && (a || b || c) {
                    let u=(y*dz-z*dy)/67108864;
                    let v=(z*dx-x*dz)/67108864;
                    let w=(x*dy-y*dx)/67108864;
                    let d=u*u+v*v+w*w;
                    if d<20333*20333 {
                        hit=(a+32)|((b+16)<<6)|((c+16)<<11);
                        if d>20299*20299 {hit= -1;}
                        best=along;
                    }
                }
                c=c+1;
            }
            b=b+1;
        }
        a=a+1;
    }
    return hit;
}
fn rt_verify(rays,hits,n) {
    let i=13;let clear=0;let blocked=0;
    while i<n {
        let expected=rt_reference(rays+i*48);
        if expected>=0 {
            h_assert((load64(hits+i*8)&65535)==expected,"GPU ray disagrees with exhaustive CPU search");
            if expected {blocked=blocked+1;}else {clear=clear+1;}
        }
        i=i+1973;
    }
    h_assert(clear>0 && blocked>0,"ray test lacks coverage");
    h_print(1,h_cat3("CPU nearest-hit checks: ",h_int(blocked),h_cat3(" blocked, ",h_int(clear)," clear\n")));
    return 0;
}
fn rt_verify_atlas(p) {
    let id=0;
    while id<2048 {
        let base=p+(id/64)*1048576+(id%64)*256;
        let ao=0;let bounce=0;let light=0;let planet=0;let y=0;
        while y<64 {
            let row=base+y*16384;let x=0;
            while x<256 {
                light=light+load8(row+x);ao=ao+load8(row+x+1);
                bounce=bounce+load8(row+x+2);planet=planet+load8(row+x+3);
                x=x+4;
            }
            y=y+1;
        }
        if id<2000 {
            h_assert(ao>4096*128 && bounce>0 && light>0 && planet>0,"invalid lighting tile");
        }else {h_assert(ao+bounce+light+planet==0,"write into unused atlas tile");}
        id=id+1;
    }
    return 0;
}
