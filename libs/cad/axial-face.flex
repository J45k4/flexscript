// World-space mechanical body triangle probes shared by bearing and motor checks.
import "math.flex";

fn cad_axial_coord(rule) {
    let a=j_string(rule,"axis");
    if m_eq(a,"x") {return 0;}
    if m_eq(a,"y") {return 8;}
    if m_eq(a,"z") {return 16;}
    return -1;
}

fn cad_fit_face(body,center,k,sign,x,y) {
    let i=(k+8)%24;let j=(k+16)%24;let best= -1;
    let t=load64(body+16);let end=t+load64(body+24);
    while t<end {
        let z=load64(t+k);let h=(z-load64(center+k))*sign;
        if h>=0 && (best<0 || h<best) && z==load64(t+24+k) && z==load64(t+48+k)
            && x>=load64(t+72+i) && x<=load64(t+96+i) && y>=load64(t+72+j) && y<=load64(t+96+j) {
            let a=t+48;let b=t;let pos=0;let neg=0;
            while b<t+72 {
                let cross=f64_sub(f64_mul(f64_from_i64(load64(a+i)-x),f64_from_i64(load64(b+j)-y)),
                    f64_mul(f64_from_i64(load64(a+j)-y),f64_from_i64(load64(b+i)-x)));
                if f64_lt(cross,0) {neg=1;}else if f64_lt(0,cross) {pos=1;}
                a=b;b=b+24;
            }
            if pos!=neg {best=h;}
        }
        t=t+144;
    }
    return best;
}
