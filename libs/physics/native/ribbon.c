#include <stdint.h>
#include <string.h>
_Static_assert(sizeof(float)==4 && sizeof(uint64_t)==8, "word ABI");
static inline uint64_t load64(uint64_t p) { uint64_t v; memcpy(&v,(void*)(uintptr_t)p,8); return v; }
static inline uint64_t store64(uint64_t p,uint64_t v) { memcpy((void*)(uintptr_t)p,&v,8); return v; }
static inline float fp(uint64_t word) { uint32_t bits=(uint32_t)word; float value; memcpy(&value,&bits,4); return value; }
static inline uint64_t bits(float value) { uint32_t word; memcpy(&word,&value,4); return word; }
static inline uint64_t ph_add(uint64_t a,uint64_t b) { return bits(fp(a)+fp(b)); }
static inline uint64_t ph_sub(uint64_t a,uint64_t b) { return bits(fp(a)-fp(b)); }
static inline uint64_t ph_mul(uint64_t a,uint64_t b) { return bits(fp(a)*fp(b)); }
static inline __attribute__((always_inline)) uint64_t ph_abs(uint64_t a);
static inline __attribute__((always_inline)) uint64_t ph_body(uint64_t w,uint64_t i);
static inline __attribute__((always_inline)) uint64_t ph_cache_body(uint64_t b);
static inline __attribute__((always_inline)) uint64_t ph_cross(uint64_t out,uint64_t a,uint64_t b);
static inline __attribute__((always_inline)) uint64_t ph_dot(uint64_t x,uint64_t y,uint64_t z,uint64_t a,uint64_t b,uint64_t c);
static inline __attribute__((always_inline)) uint64_t ph_finite(uint64_t a);
static inline __attribute__((always_inline)) uint64_t ph_lt(uint64_t a,uint64_t b);
static inline __attribute__((always_inline)) uint64_t ph_neg(uint64_t a);
static inline __attribute__((always_inline)) uint64_t ph_qmatrix(uint64_t m,uint64_t q);
static inline __attribute__((always_inline)) uint64_t ph_qmul(uint64_t out,uint64_t a,uint64_t b);
static inline __attribute__((always_inline)) uint64_t ph_rcp(uint64_t a);
static inline __attribute__((always_inline)) uint64_t ph_rotate(uint64_t out,uint64_t m,uint64_t p);
static inline __attribute__((always_inline)) uint64_t ph_rsqrt_normal(uint64_t a);
static inline __attribute__((always_inline)) uint64_t ph_sqrt(uint64_t a);
static inline __attribute__((always_inline)) uint64_t ph_subnormal_scale(uint64_t a);
static inline __attribute__((always_inline)) uint64_t ph_vdot(uint64_t a,uint64_t b);
static inline __attribute__((always_inline)) uint64_t ph_vset(uint64_t p,uint64_t x,uint64_t y,uint64_t z);
static inline __attribute__((always_inline)) uint64_t rc_anchor(uint64_t body,uint64_t y,uint64_t z,uint64_t out);
static inline __attribute__((always_inline)) uint64_t rc_forces(uint64_t chain);
static inline __attribute__((always_inline)) uint64_t rc_shear(uint64_t chain);
static inline __attribute__((always_inline)) uint64_t rc_torsion(uint64_t chain);
static inline __attribute__((always_inline)) uint64_t ph_abs(uint64_t a) {

    return a&2147483647;

}
static inline __attribute__((always_inline)) uint64_t ph_body(uint64_t w,uint64_t i) {

    return w+load64(w+72)+i*448;

}
static inline __attribute__((always_inline)) uint64_t ph_cache_body(uint64_t b) {

    uint64_t r=b+256;
    ph_qmatrix(r,b+32);
    uint64_t i=0;
    while (i<3) {
        uint64_t j=0;
        while (j<3) {
            uint64_t value=0;
            uint64_t k=0;
            while (k<3) {
                value=ph_add(value,ph_mul(ph_mul(load64(r+(k*3+i)*8),load64(b+120+k*8)),load64(r+(k*3+j)*8)));
                k=k+1;
            }
            store64(b+328+(j*3+i)*8,value);
            j=j+1;
        }
        i=i+1;
    }
    return 0;

}
static inline __attribute__((always_inline)) uint64_t ph_cross(uint64_t out,uint64_t a,uint64_t b) {

    uint64_t x=ph_sub(ph_mul(load64(a+8),load64(b+16)),ph_mul(load64(a+16),load64(b+8)));
    uint64_t y=ph_sub(ph_mul(load64(a+16),load64(b)),ph_mul(load64(a),load64(b+16)));
    uint64_t z=ph_sub(ph_mul(load64(a),load64(b+8)),ph_mul(load64(a+8),load64(b)));
    return ph_vset(out,x,y,z);

}
static inline __attribute__((always_inline)) uint64_t ph_dot(uint64_t x,uint64_t y,uint64_t z,uint64_t a,uint64_t b,uint64_t c) {

    return ph_add(ph_add(ph_mul(x,a),ph_mul(y,b)),ph_mul(z,c));

}
static inline __attribute__((always_inline)) uint64_t ph_finite(uint64_t a) {

    return (a&2139095040)!=2139095040;

}
static inline __attribute__((always_inline)) uint64_t ph_lt(uint64_t a,uint64_t b) {

    if ((a^b)&2147483648) {
        return (a&2147483648)!=0 && ((a|b)&2147483647)!=0;
    }
    if (a&2147483648) {
        return a>b;
    }
    return a<b;

}
static inline __attribute__((always_inline)) uint64_t ph_neg(uint64_t a) {

    return a^2147483648;

}
static inline __attribute__((always_inline)) uint64_t ph_qmatrix(uint64_t m,uint64_t q) {

    uint64_t x=load64(q);
    uint64_t y=load64(q+8);
    uint64_t z=load64(q+16);
    uint64_t w=load64(q+24);
    uint64_t xx=ph_mul(x,x);
    uint64_t yy=ph_mul(y,y);
    uint64_t zz=ph_mul(z,z);
    uint64_t xy=ph_mul(x,y);
    uint64_t xz=ph_mul(x,z);
    uint64_t yz=ph_mul(y,z);
    uint64_t wx=ph_mul(w,x);
    uint64_t wy=ph_mul(w,y);
    uint64_t wz=ph_mul(w,z);
    uint64_t two=1073741824;
    uint64_t one=1065353216;
    ph_vset(m,ph_sub(one,ph_mul(two,ph_add(yy,zz))),ph_mul(two,ph_add(xy,wz)),ph_mul(two,ph_sub(xz,wy)));
    ph_vset(m+24,ph_mul(two,ph_sub(xy,wz)),ph_sub(one,ph_mul(two,ph_add(xx,zz))),ph_mul(two,ph_add(yz,wx)));
    ph_vset(m+48,ph_mul(two,ph_add(xz,wy)),ph_mul(two,ph_sub(yz,wx)),ph_sub(one,ph_mul(two,ph_add(xx,yy))));
    return m;

}
static inline __attribute__((always_inline)) uint64_t ph_qmul(uint64_t out,uint64_t a,uint64_t b) {

    uint64_t x=load64(a);
    uint64_t y=load64(a+8);
    uint64_t z=load64(a+16);
    uint64_t w=load64(a+24);
    uint64_t u=load64(b);
    uint64_t v=load64(b+8);
    uint64_t t=load64(b+16);
    uint64_t s=load64(b+24);
    store64(out,ph_add(ph_add(ph_mul(w,u),ph_mul(x,s)),ph_sub(ph_mul(y,t),ph_mul(z,v))));
    store64(out+8,ph_add(ph_add(ph_mul(w,v),ph_mul(y,s)),ph_sub(ph_mul(z,u),ph_mul(x,t))));
    store64(out+16,ph_add(ph_add(ph_mul(w,t),ph_mul(z,s)),ph_sub(ph_mul(x,v),ph_mul(y,u))));
    store64(out+24,ph_sub(ph_mul(w,s),ph_dot(x,y,z,u,v,t)));
    return out;

}
static inline __attribute__((always_inline)) uint64_t ph_rcp(uint64_t a) {

    uint64_t sign=a&2147483648;
    a=ph_abs(a);
    if (!a) {
        return 0;
    }
    uint64_t x=0x7ef311c3-a;
    x=ph_mul(x,ph_sub(1073741824,ph_mul(a,x)));
    x=ph_mul(x,ph_sub(1073741824,ph_mul(a,x)));
    x=ph_mul(x,ph_sub(1073741824,ph_mul(a,x)));
    x=ph_mul(x,ph_sub(1073741824,ph_mul(a,x)));
    return x^sign;

}
static inline __attribute__((always_inline)) uint64_t ph_rotate(uint64_t out,uint64_t m,uint64_t p) {

    uint64_t x=load64(p);
    uint64_t y=load64(p+8);
    uint64_t z=load64(p+16);
    return ph_vset(out,ph_dot(load64(m),load64(m+24),load64(m+48),x,y,z),ph_dot(load64(m+8),load64(m+32),load64(m+56),x,y,z),ph_dot(load64(m+16),load64(m+40),load64(m+64),x,y,z));

}
static inline __attribute__((always_inline)) uint64_t ph_rsqrt_normal(uint64_t a) {

    if (!a) {
        return 0;
    }
    uint64_t x=0x5f3759df-(a>>1);
    uint64_t half=ph_mul(a,1056964608);
    x=ph_mul(x,ph_sub(1069547520,ph_mul(half,ph_mul(x,x))));
    x=ph_mul(x,ph_sub(1069547520,ph_mul(half,ph_mul(x,x))));
    x=ph_mul(x,ph_sub(1069547520,ph_mul(half,ph_mul(x,x))));
    x=ph_mul(x,ph_sub(1069547520,ph_mul(half,ph_mul(x,x))));
    return x;

}
static inline __attribute__((always_inline)) uint64_t ph_sqrt(uint64_t a) {

    if (a>0 && a<0x00800000) {
        uint64_t scaled=ph_subnormal_scale(a);
        return ph_mul(ph_mul(scaled,ph_rsqrt_normal(scaled)),0x39800000);
    }
    return ph_mul(a,ph_rsqrt_normal(a));

}
static inline __attribute__((always_inline)) uint64_t ph_subnormal_scale(uint64_t a) {

    uint64_t shifts=0;
    while (a<0x00800000) {
        a=a<<1;
        shifts=shifts+1;
    }
    return ((25-shifts)<<23)|(a&0x007fffff);

}
static inline __attribute__((always_inline)) uint64_t ph_vdot(uint64_t a,uint64_t b) {

    return ph_dot(load64(a),load64(a+8),load64(a+16),load64(b),load64(b+8),load64(b+16));

}
static inline __attribute__((always_inline)) uint64_t ph_vset(uint64_t p,uint64_t x,uint64_t y,uint64_t z) {

    store64(p,x);
    store64(p+8,y);
    store64(p+16,z);
    return p;

}
static inline __attribute__((always_inline)) uint64_t rc_anchor(uint64_t body,uint64_t y,uint64_t z,uint64_t out) {

    uint64_t k=0; while (k<3) {
        store64(out+k*8,ph_add(ph_mul(load64(body+280+k*8),y),ph_mul(load64(body+304+k*8),z))); k=k+1;
    }
    ph_cross(out+24,body+88,out);
    k=0; while (k<3) { store64(out+24+k*8,ph_add(load64(out+24+k*8),load64(body+64+k*8))); k=k+1; }
    return 1;

}
static inline __attribute__((always_inline)) uint64_t rc_forces(uint64_t chain) {



    uint64_t node=0; while (node<load64(chain+8)) {
        ph_cache_body(ph_body(load64(chain),load64(load64(chain+24)+node*8))); node=node+1;
    }
    uint64_t world=load64(chain); uint64_t links=load64(chain+32); uint64_t s=load64(chain+96); uint64_t i=0;
    while (i<load64(chain+16)) {
        uint64_t link=links+i*56; uint64_t a=ph_body(world,load64(link)); uint64_t b=ph_body(world,load64(link+8));
        rc_anchor(a,load64(link+40),load64(link+48),s); rc_anchor(b,load64(link+40),load64(link+48),s+48);
        uint64_t k=0; while (k<3) { store64(s+96+k*8,ph_sub(ph_add(load64(b+8+k*8),load64(s+48+k*8)),ph_add(load64(a+8+k*8),load64(s+k*8)))); k=k+1; }
        uint64_t d2=ph_vdot(s+96,s+96); if (!ph_finite(d2) || ph_lt(d2,0x2b8cbccc)) { return 0; }
        uint64_t length=ph_sqrt(d2); uint64_t inv=ph_rcp(length); uint64_t speed=0; k=0;
        while (k<3) {
            uint64_t n=ph_mul(load64(s+96+k*8),inv); store64(s+96+k*8,n);
            speed=ph_add(speed,ph_mul(ph_sub(load64(s+72+k*8),load64(s+24+k*8)),n)); k=k+1;
        }
        uint64_t magnitude=ph_add(ph_mul(load64(link+24),ph_sub(length,load64(link+16))),ph_mul(load64(link+32),speed));
        if (!ph_finite(magnitude)) { return 0; }
        k=0; while (k<3) {
            uint64_t force=ph_mul(magnitude,load64(s+96+k*8)); store64(s+120+k*8,force);
            store64(a+144+k*8,ph_add(load64(a+144+k*8),force)); store64(b+144+k*8,ph_sub(load64(b+144+k*8),force)); k=k+1;
        }
        ph_cross(s+144,s,s+120); k=0; while (k<3) { store64(a+168+k*8,ph_add(load64(a+168+k*8),load64(s+144+k*8))); k=k+1; }
        ph_cross(s+144,s+48,s+120); k=0; while (k<3) { store64(b+168+k*8,ph_sub(load64(b+168+k*8),load64(s+144+k*8))); k=k+1; }
        i=i+1;
    } if (!rc_shear(chain)) { return 0; } return rc_torsion(chain);

}
#ifdef PHYSICS_FOLDED_RIBBON_SHEAR
#include "folded-ribbon-shear.hpp"
#endif
static inline __attribute__((always_inline)) uint64_t rc_shear(uint64_t chain) {

    uint64_t world=load64(chain); uint64_t ids=load64(chain+24); uint64_t s=load64(chain+96);
    uint64_t ks=ph_mul(load64(chain+48),0x3eaaaaab); uint64_t cs=ph_mul(load64(chain+64),0x3eaaaaab);
    uint64_t i=0; while (i+1<load64(chain+8)) {
        uint64_t a=ph_body(world,load64(ids+i*8)); uint64_t b=ph_body(world,load64(ids+(i+1)*8)); uint64_t k=0;
        while (k<3) {
            store64(s+k*8,ph_sub(load64(b+8+k*8),load64(a+8+k*8)));
            store64(s+24+k*8,ph_add(load64(a+256+k*8),load64(b+256+k*8)));
            store64(s+120+k*8,ph_mul(ph_add(load64(a+88+k*8),load64(b+88+k*8)),0x3f000000)); k=k+1;
        }
        uint64_t n2=ph_vdot(s+24,s+24);
#ifdef PHYSICS_FOLDED_RIBBON_SHEAR
        if (ph_lt(n2,0x3e800000)) {
            if (!fold_shear(a,b,ks,cs)) return 0;
            i++; continue;
        }
#endif
        if (!ph_finite(n2) || ph_lt(n2,0x2b8cbccc)) { return 0; }
        uint64_t inv=ph_rcp(ph_sqrt(n2)); k=0;
        while (k<3) { store64(s+24+k*8,ph_mul(load64(s+24+k*8),inv)); k=k+1; }
        uint64_t h=ph_vdot(s,s+24); ph_cross(s+168,s+120,s); k=0;
        while (k<3) {
            store64(s+48+k*8,ph_sub(load64(s+k*8),ph_mul(h,load64(s+24+k*8))));
            store64(s+144+k*8,ph_sub(ph_sub(load64(b+64+k*8),load64(a+64+k*8)),load64(s+168+k*8))); k=k+1;
        }
        uint64_t longitudinal=ph_vdot(s+144,s+24); k=0;
        while (k<3) {
            uint64_t damp=ph_mul(cs,ph_sub(load64(s+144+k*8),ph_mul(longitudinal,load64(s+24+k*8))));
            store64(s+144+k*8,damp);
            uint64_t f=ph_add(ph_mul(ks,load64(s+48+k*8)),damp); if (!ph_finite(f)) { return 0; }
            store64(a+144+k*8,ph_add(load64(a+144+k*8),f)); store64(b+144+k*8,ph_sub(load64(b+144+k*8),f)); k=k+1;
        }

        ph_cross(s+168,s,s+144); uint64_t scale=ph_mul(ph_mul(ks,h),inv); uint64_t side=0;
        while (side<2) {
            uint64_t body=a; if (side) { body=b; } ph_cross(s+96,body+256,s+48); k=0;
            while (k<3) {
                uint64_t torque=ph_add(ph_mul(scale,load64(s+96+k*8)),ph_mul(load64(s+168+k*8),0x3f000000));
                if (!ph_finite(torque)) { return 0; } store64(body+168+k*8,ph_add(load64(body+168+k*8),torque)); k=k+1;
            } side=side+1;
        }
        i=i+1;
    } return 1;

}
static inline __attribute__((always_inline)) uint64_t rc_torsion(uint64_t chain) {

    uint64_t world=load64(chain); uint64_t ids=load64(chain+24); uint64_t s=load64(chain+96);
    uint64_t factor=load64(chain+104);
    uint64_t stiffness=ph_mul(load64(chain+48),factor); uint64_t damping=ph_mul(load64(chain+64),factor);
    uint64_t i=0; while (i+1<load64(chain+8)) {
        uint64_t a=ph_body(world,load64(ids+i*8)); uint64_t b=ph_body(world,load64(ids+(i+1)*8)); uint64_t k=0;
        while (k<3) { store64(s+192+k*8,ph_neg(load64(a+32+k*8))); k=k+1; } store64(s+216,load64(a+56));
        ph_qmul(s+224,s+192,b+32);
        uint64_t x=load64(s+224); uint64_t y=load64(s+232); uint64_t z=load64(s+240); uint64_t w=load64(s+248);
        uint64_t den=ph_add(ph_mul(x,x),ph_mul(w,w)); if (!ph_finite(den) || ph_lt(den,0x2b8cbccc)) { return 0; }
        uint64_t inv=ph_rcp(den);
        ph_vset(s+256,0x3f800000,ph_mul(ph_add(ph_mul(w,z),ph_mul(x,y)),inv),ph_mul(ph_sub(ph_mul(x,z),ph_mul(w,y)),inv));
        ph_rotate(s+24,a+256,s+256); uint64_t rate=0; k=0;
        while (k<3) { rate=ph_add(rate,ph_mul(load64(s+24+k*8),ph_sub(load64(b+88+k*8),load64(a+88+k*8)))); k=k+1; }
        uint64_t sine=ph_mul(ph_mul(ph_mul(x,w),0x40000000),inv);
        uint64_t magnitude=ph_add(ph_mul(stiffness,sine),ph_mul(damping,rate)); if (!ph_finite(magnitude)) { return 0; }
        k=0; while (k<3) {
            uint64_t torque=ph_mul(magnitude,load64(s+24+k*8)); if (!ph_finite(torque)) { return 0; }
            store64(a+168+k*8,ph_add(load64(a+168+k*8),torque)); store64(b+168+k*8,ph_sub(load64(b+168+k*8),torque)); k=k+1;
        }
        i=i+1;
    } return 1;

}

__attribute__((visibility("default"))) uint64_t native_ribbon(uint64_t chain) {return rc_forces(chain);}

static inline __attribute__((always_inline)) uint64_t ph_positive(uint64_t x);
static inline __attribute__((always_inline)) uint64_t rc_check(uint64_t chain);
static inline __attribute__((always_inline)) uint64_t rc_group_begin(uint64_t chains,uint64_t n);
static inline __attribute__((always_inline)) uint64_t rc_group_restore(uint64_t chains,uint64_t n);
static inline __attribute__((always_inline)) uint64_t sc_check(uint64_t chain);
static inline __attribute__((always_inline)) uint64_t ph_positive(uint64_t x) {

    return ph_finite(x) && ph_lt(0,x) && ph_lt(0x2b8cbccc,x) && ph_lt(x,0x501502f9);

}
static inline __attribute__((always_inline)) uint64_t rc_check(uint64_t chain) {

    if (!sc_check(chain)) { return 0; }
    uint64_t world=load64(chain); uint64_t dt=load64(world+120);
    uint64_t w2=ph_mul(load64(chain+80),load64(chain+80)); uint64_t t2=ph_mul(load64(chain+88),load64(chain+88));
    uint64_t i=0; while (i<load64(chain+8)) {
        uint64_t body=ph_body(world,load64(load64(chain+24)+i*8)); uint64_t axis=0;
        while (axis<3) {
            uint64_t inv=load64(body+120+axis*8); if (!ph_finite(inv) || ph_lt(inv,0)) { return 0; }

            uint64_t r2=ph_add(w2,t2); if (axis==1) { r2=t2; } if (axis==2) { r2=w2; }
            uint64_t spring=ph_mul(ph_mul(load64(chain+48),r2),inv);
            uint64_t damp=ph_mul(ph_mul(load64(chain+64),r2),inv);


            if (axis!=0) {
                uint64_t rest=load64(load64(chain+32)+16); uint64_t l2=ph_mul(rest,rest);
                spring=ph_add(spring,ph_mul(ph_mul(ph_mul(load64(chain+48),0x3eaaaaab),ph_mul(l2,0x3f000000)),inv));
                damp=ph_add(damp,ph_mul(ph_mul(ph_mul(load64(chain+64),0x3eaaaaab),ph_mul(l2,0x3f000000)),inv));
            }
            if (axis==0) {
                uint64_t factor=ph_mul(load64(chain+104),0x40000000);
                spring=ph_add(spring,ph_mul(ph_mul(load64(chain+48),factor),inv));
                damp=ph_add(damp,ph_mul(ph_mul(load64(chain+64),factor),inv));
            }
            if (ph_lt(0x3e800000,ph_mul(spring,ph_mul(dt,dt))) || ph_lt(0x3e000000,ph_mul(damp,dt))) { return 0; }
            axis=axis+1;
        } i=i+1;
    } return 1;

}
static inline __attribute__((always_inline)) uint64_t rc_group_begin(uint64_t chains,uint64_t n) {

    if (n < 1 || n > 128) { return 0; }
    uint64_t first = load64(chains); if (!first) { return 0; } uint64_t world = load64(first); if (load64(world + 192)) { return 0; }
    uint64_t i = 0; while (i < n) {
        uint64_t c = load64(chains + i * 8); if (!c || load64(c) != world || !rc_check(c)) { return 0; }
        uint64_t j = 0; while (j < i) {
            uint64_t other = load64(chains + j * 8); uint64_t a = 0;
            while (a < load64(c + 8)) { uint64_t b = 0; while (b < load64(other + 8)) {
                if (load64(load64(c + 24) + a * 8) == load64(load64(other + 24) + b * 8)) { return 0; } b = b + 1;
            } a = a + 1; } j = j + 1;
        } i = i + 1;
    }
    i = 0; while (i < n) { uint64_t c = load64(chains + i * 8); uint64_t count = load64(c + 8); uint64_t ids = load64(c + 24); uint64_t saved = load64(c + 40); uint64_t a = 0;
        while (a < count) { uint64_t body = ph_body(world,load64(ids+a*8)); uint64_t k = 0; while (k < 6) { store64(saved+a*48+k*8,load64(body+144+k*8)); k=k+1; } a=a+1; } i=i+1;
    }
    uint64_t valid = 1; i = 0; while (i < n && valid) { valid = rc_forces(load64(chains + i * 8)); i = i + 1; }

    if (!valid) { store64(world+192,2);rc_group_restore(chains,n);return 0; }
    return world;

}
static inline __attribute__((always_inline)) uint64_t rc_group_restore(uint64_t chains,uint64_t n) {
uint64_t world=load64(load64(chains));uint64_t i=0;

    i = 0; while (i < n) { uint64_t c = load64(chains+i*8); uint64_t a = 0; while (a < load64(c+8)) {
        uint64_t body = ph_body(world,load64(load64(c+24)+a*8)); uint64_t k = 0; while (k < 6) { store64(body+144+k*8,load64(load64(c+40)+a*48+k*8)); k=k+1; } a=a+1;
    } i=i+1; } return 1;

}
static inline __attribute__((always_inline)) uint64_t sc_check(uint64_t chain) {

    uint64_t world = load64(chain); uint64_t ids = load64(chain + 24); uint64_t count = load64(chain + 8); uint64_t dt = load64(world + 120);
    uint64_t i = 0; while (i < count) {
        uint64_t id = load64(ids + i * 8); if (id < 0 || id >= load64(world + 8)) { return 0; }
        uint64_t inv = load64(ph_body(world,id) + 112);
        if (!ph_finite(inv) || ph_lt(inv,0) || !ph_positive(dt) ||
           ph_lt(0x3d800000, ph_mul(ph_mul(ph_add(load64(chain+48),load64(chain+56)), ph_mul(dt,dt)), inv)) ||
           ph_lt(0x3e000000, ph_mul(ph_mul(load64(chain+64),dt),inv))) { return 0; }
        i = i + 1;
    } return 1;

}

__attribute__((visibility("default"))) uint64_t native_ribbon_group_begin(uint64_t chains,uint64_t n){return rc_group_begin(chains,n);}
__attribute__((visibility("default"))) uint64_t native_ribbon_group_end(uint64_t chains,uint64_t n){return rc_group_restore(chains,n);}

__attribute__((visibility("default"))) uint64_t native_ribbon_folded(void) {
#ifdef PHYSICS_FOLDED_RIBBON_SHEAR
    return 1;
#else
    return 0;
#endif
}
