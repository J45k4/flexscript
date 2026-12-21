// Column-major affine binary64 math. Keep the whole transform chain and local
// positions in floating point until the final world-space Q16 quantization.
import "input.flex";

fn ax_identity(m) {
    let i=0;while i<16 {
        let v=0;if i%5==0 {v=0x3ff0000000000000;}store64(m+i*8,v);i=i+1;
    }
    return m;
}
fn ax_dot64(row,x,y,z) {
    let a=f64_mul(load64(row),x);let b=f64_mul(load64(row+32),y);
    return f64_add(f64_add(a,b),f64_mul(load64(row+64),z));
}
fn ax_compose(dst,parent,local) {
    let col=0;while col<128 {
        let v=local+col;let row=0;
        while row<32 {
            let f=ax_dot64(parent+row,load64(v),load64(v+8),load64(v+16));
            if col==96 {f=f64_add(f,load64(parent+row+96));}
            if !f64_is_finite(f) {return 0;}
            store64(dst+col+row,f);row=row+8;
        }
        col=col+32;
    }
    return 1;
}
fn ax_affine(m) {
    let i=0;while i<128 {if !f64_is_finite(load64(m+i)) {return 0;}i=i+8;}
    return !f64_magnitude(load64(m+24)) && !f64_magnitude(load64(m+56)) &&
        !f64_magnitude(load64(m+88)) && load64(m+120)==0x3ff0000000000000;
}
fn ax_product_diff(x,y,a,b) {return f64_sub(f64_mul(x,y),f64_mul(a,b));}
// Multiply the cofactor matrix by sign(det). After normalization this is
// inverse-transpose without division by a very small determinant.
fn ax_cofactor(n,m) {
    let k=0;
    while k<3 {
        let a=m+((k+1)%3)*32;let b=m+((k+2)%3)*32;
        ax_xyz(n+k*32,
            ax_product_diff(load64(a+8),load64(b+16),load64(a+16),load64(b+8)),
            ax_product_diff(load64(a+16),load64(b),load64(a),load64(b+16)),
            ax_product_diff(load64(a),load64(b+8),load64(a+8),load64(b)));
        k=k+1;
    }
    let det=f64_add(f64_mul(load64(m),load64(n)),
        f64_add(f64_mul(load64(m+8),load64(n+8)),f64_mul(load64(m+16),load64(n+16))));
    if !f64_is_finite(det) {return -2;}if !f64_magnitude(det) {return 0;}
    if det<0 {
        k=0;while k<96 {store64(n+k,load64(n+k)^0x8000000000000000);k=k+8;}return -1;
    }
    return 1;
}
fn ax_point64(out,m,x,y,z) {
    let k=0;while k<24 {
        let v=ax_q16(f64_add(ax_dot64(m+k,x,y,z),load64(m+k+96)));
        if !ax_coord(v) {return 0;}store64(out+k,v);k=k+8;
    }
    return 1;
}
fn ax_unit64(out,a,b,c) {
    let largest=ax_max(f64_magnitude(a),ax_max(f64_magnitude(b),f64_magnitude(c)));
    if !largest || !f64_is_finite(largest) {return 0;}
    let scale=f64_div(0x41c0000000000000,largest);
    // A very small nonzero cofactor can have a nonrepresentable reciprocal.
    // Divide each component by the common maximum before scaling in that case.
    if !f64_is_finite(scale) {
        a=f64_div(a,largest);b=f64_div(b,largest);c=f64_div(c,largest);scale=0x41c0000000000000;
    }
    return ax_unit(out,f64_to_i64_round(f64_mul(a,scale)),f64_to_i64_round(f64_mul(b,scale)),
        f64_to_i64_round(f64_mul(c,scale)));
}
fn ax_normal64(out,m,x,y,z) {
    return ax_unit64(out,ax_dot64(m,x,y,z),ax_dot64(m+8,x,y,z),ax_dot64(m+16,x,y,z));
}
fn ax_from_q16(v) {return f64_mul(f64_from_i64(v),0x3ef0000000000000);}

// glTF quaternion (x,y,z,w), then scale the three columns. Normalize the small
// round-off left by decimal exporters, rejecting zero or non-unit rotations.
fn ax_trs(m,t,q,s) {
    let x=load64(q);let y=load64(q+8);let z=load64(q+16);let w=load64(q+24);
    let one=0x3ff0000000000000;
    let xx=f64_mul(x,x);let yy=f64_mul(y,y);let zz=f64_mul(z,z);
    let len=f64_add(f64_add(xx,yy),f64_add(zz,f64_mul(w,w)));
    if !f64_is_finite(len) || f64_magnitude(f64_sub(len,one))>0x3f847ae147ae147b {return 0;}
    let k=f64_div(0x4000000000000000,len);
    let xy=f64_mul(x,y);let xz=f64_mul(x,z);let yz=f64_mul(y,z);
    let xw=f64_mul(x,w);let yw=f64_mul(y,w);let zw=f64_mul(z,w);
    ax_identity(m);
    ax_xyz(m,f64_sub(one,f64_mul(k,f64_add(yy,zz))),f64_mul(k,f64_add(xy,zw)),f64_mul(k,f64_sub(xz,yw)));
    ax_xyz(m+32,f64_mul(k,f64_sub(xy,zw)),f64_sub(one,f64_mul(k,f64_add(xx,zz))),f64_mul(k,f64_add(yz,xw)));
    ax_xyz(m+64,f64_mul(k,f64_add(xz,yw)),f64_mul(k,f64_sub(yz,xw)),f64_sub(one,f64_mul(k,f64_add(xx,yy))));
    let i=0;while i<3 {
        let j=0;while j<24 {
            let p=m+32*i+j;store64(p,f64_mul(load64(p),load64(s+8*i)));j=j+8;
        }
        i=i+1;
    }
    ax_copy(m+96,t,24);return ax_affine(m);
}
