// One right-handed, Y-up world for games and offline film.
// Signed Q16 metres and unit vectors, Q12 linear RGB, microradian Euler
// angles. Host buffers live until scene_drop. Mesh handles are borrowed.
import "../../lib/f64-math.flex";
import "../../scripts/lib/host.flex";
fn sc_q(x) {return f64_to_i64_nearest(f64_mul(x,f64_from_i64(65536)));}
fn sc_cos(a) {return sc_q(f64_cos(f64_div(f64_from_i64(a),f64_from_i64(1000000))));}
fn sc_sin(a) {return sc_cos(1570796-a);}
fn sc_length(x,y,z) {return f64_to_i64_nearest(f64_sqrt(f64_from_i64(x*x+y*y+z*z)));}
fn sc_abs(a) {if a<0 {return -a;}return a;}
fn sc_rgb(r,g,b) {return (r&65535)|((g&65535)<<16)|((b&65535)<<32);}
fn sc_v(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn sc_words(dst,src,bytes) {
    let i=0;while i<bytes {store64(dst+i,load64(src+i));i=i+8;}return dst;
}
fn sc_identity(p) {
    sc_v(p,65536,0,0);sc_v(p+24,0,65536,0);sc_v(p+48,0,0,65536);return p;
}
// Columns of Rz Ry Rx. Keep transforms independent of material and mesh.
fn sc_euler(p,rx,ry,rz) {
    if !rx && !ry && !rz {return sc_identity(p);}
    let a=sc_cos(rx);let b=sc_sin(rx);let c=sc_cos(ry);let d=sc_sin(ry);let e=sc_cos(rz);let f=sc_sin(rz);
    sc_v(p,(e*c)>>16,(f*c)>>16,-d);
    sc_v(p+24,((e*d*b>>16)-f*a)>>16,((f*d*b>>16)+e*a)>>16,c*b>>16);
    sc_v(p+48,((e*d*a>>16)+f*b)>>16,((f*d*a>>16)-e*b)>>16,c*a>>16);
    return p;
}
fn sc_axis(b,x,y,z) {return (load64(b)*x+load64(b+24)*y+load64(b+48)*z)>>16;}
fn sc_apply(dst,b,x,y,z) {return sc_v(dst,sc_axis(b,x,y,z),sc_axis(b+8,x,y,z),sc_axis(b+16,x,y,z));}
fn sc_unit(p,x,y,z) {
    let d=sc_length(x,y,z);if !d {return 0;}
    return sc_v(p,x*65536/d,y*65536/d,z*65536/d);
}
// Header [0,512) is copied to the GPU. Current/previous camera at 0/128.
// 256 light count, 264 environment tint, 272 environment model, 280 time.
// 288..328 volume, 336..352 HDR map, 360..384 GPU array pointers.
// 392..496 environment parameters. Host metadata begins at 512.
fn scene_reset(w) {
    store64(w+512,0);store64(w+520,0);store64(w+256,0);
    store64(w+264,sc_rgb(320,400,550));store64(w+272,0);store64(w+280,0);
    store64(w+320,0);store64(w+328,0);store64(w+336,0);
    store64(w+120,0);store64(w+248,0);store64(w+600,0);store64(w+688,0);store64(w+696,0);store64(w+704,0);h_zero(w+768,256);store64(w+488,0);store64(w+496,0);store64(w+504,0);
    return w;
}
fn scene_new(objects,materials,lights) {
    if objects<1 || objects>1048576 || materials<1 || materials>65535 || lights<1 || lights>4096 {return 0;}
    let bytes=3328+objects*480+(materials+1)*96+lights*80;
    let w=alloc(bytes);if w<=0 {return 0;}
    store64(w+528,objects);store64(w+536,materials);store64(w+544,lights);store64(w+552,bytes);
    let obj=w+3328;let mat=obj+objects*256;let sun=mat+(materials+1)*96;
    store64(w+560,obj);store64(w+568,mat);store64(w+576,sun);
    store64(w+584,sun+lights*80);store64(w+592,sun+lights*80+objects*128);
    store64(w+680,load64(w+592)+objects*16);
    return scene_reset(w);
}
fn scene_drop(w) {return syscall(11,w,load64(w+552),0,0,0,0);}
fn scene_environment(w,mode,rgb) {store64(w+272,mode);store64(w+264,rgb);return w;}
// Use a stable 32-bit identity for picking, motion history and object mattes.
// The same ID can group multiple parts. The automatic default is insertion order.
fn scene_id(object,id) {
    if !object || id<1 || id>4294967295 {return 0;}
    store64(object+16,id);return object;
}
// Borrow [id, UTF-8 name] pairs through the last EXR export of the frame.
// Resetting a world clears the binding without freeing caller-owned storage.
fn scene_names(w,pairs,count) {
    if !w || count<0 || count>1048576 || (count && pairs<=0) {return 0;}
    store64(w+696,pairs);store64(w+704,count);return 1;
}
fn scene_material(w,base,metal,rough,emission) {
    let id=load64(w+520)+1;
    if id>load64(w+536) || metal<0 || metal>4096 || rough<0 || rough>4096 || emission<0 {return 0;}
    let m=load64(w+568)+id*96;
    store64(m,base);store64(m+8,metal);store64(m+16,rough);store64(m+24,emission);
    store64(m+32,0);store64(m+40,6144);store64(m+48,0);store64(m+56,65536);
    store64(m+64,0);store64(m+72,0);store64(m+80,0);store64(m+88,0);
    store64(w+520,id);return id;
}
fn scene_glass(w,mat,transmission,ior) {
    if mat<1 || mat>load64(w+520) || transmission<0 || transmission>4096 || ior<4096 || ior>16384 {return 0;}
    let m=load64(w+568)+mat*96;store64(m+32,transmission);store64(m+40,ior);return mat;
}
fn scene_finish(w,mat,pattern,scale) {
    if mat<1 || mat>load64(w+520) || scale<=0 {return 0;}
    let m=load64(w+568)+mat*96;store64(m+48,pattern);store64(m+56,scale);return mat;
}
// Borrow a tightly packed GPU texture with linear Q12 RGB in the low
// three 16-bit lanes. Both raster and path shaders sample this layout.
// Leave imported material descriptors and unrelated bindings untouched.
fn scene_texture(w,mat,ptr,width,height) {
    if !w || mat<1 || mat>load64(w+520) || ptr<=0 || (ptr&7) ||
       width<1 || width>65536 || height<1 || height>65536 {return 0;}
    let m=load64(w+568)+mat*96;
    if load64(m+72)<0 || (load64(m+64) && load64(m+64)!=ptr) {return 0;}
    sc_v(m+64,ptr,width,height);return mat;
}
fn scene_untexture(w,mat,ptr) {
    if !w || mat<1 || mat>load64(w+520) || ptr<=0 {return 0;}
    let m=load64(w+568)+mat*96;
    if load64(m+72)<=0 || load64(m+64)!=ptr {return 0;}
    sc_v(m+64,0,0,0);return mat;
}
fn scene_light(w,type,x,y,z,color,intensity,radius) {
    let n=load64(w+256);
    if n>=load64(w+544) || intensity<0 || radius<0 {return 0;}
    let p=load64(w+576)+n*80;store64(p,type);
    if type==0 {if !sc_unit(p+8,x,y,z) {return 0;}}
    else {sc_v(p+8,x,y,z);}
    store64(p+32,color);store64(p+40,intensity);store64(p+48,radius);
    store64(w+256,n+1);return p;
}
fn scene_sun(w,x,y,z,color,power,angle) {return scene_light(w,0,x,y,z,color,power,angle);}
fn scene_bulb(w,x,y,z,color,power,radius) {return scene_light(w,1,x,y,z,color,power,radius);}
// 256 byte instances. 1 sphere, 2 box, 3 instanced BVH, 4 capped cylinder.
// The basis is orthonormal. Length fields are half-extents for solids.
fn scene_object(w,kind,mat,x,y,z,a,b,c) {
    let i=load64(w+512);
    if i>=load64(w+528) || mat<0 || (!mat && kind!=3) || mat>load64(w+520) || a<=0 || b<=0 || c<=0 {return 0;}
    let p=load64(w+560)+i*256;
    store64(p,kind);store64(p+8,mat);store64(p+16,i+1);store64(p+24,0);store64(p+32,0);
    sc_v(p+40,x,y,z);sc_identity(p+64);sc_v(p+136,a,b,c);
    sc_v(p+208,x,y,z);store64(p+232,0);store64(p+240,0);store64(p+248,0);
    store64(load64(w+680)+i*80,0);store64(w+512,i+1);return p;
}
fn scene_sphere(w,mat,x,y,z,r) {return scene_object(w,1,mat,x,y,z,r,r,r);}
fn scene_box(w,mat,x,y,z,a,b,c) {return scene_object(w,2,mat,x,y,z,a,b,c);}
fn scene_cylinder(w,mat,x,y,z,r,h) {return scene_object(w,4,mat,x,y,z,r,h,r);}
fn scene_rotate(o,rx,ry,rz) {if !o {return 0;}sc_euler(o+64,rx,ry,rz);return o;}
fn scene_move(o,x,y,z) {
    if !o {return 0;}
    sc_words(o+208,o+40,24);sc_v(o+40,x,y,z);return o;
}
fn scene_instance(w,mesh,mat,x,y,z,scale) {
    if !mesh || scale<=0 || (!mat && load64(mesh+72)>load64(w+520)) {return 0;}
    let o=scene_object(w,3,mat,x,y,z,scale,scale,scale);
    if !o {return 0;}
    store64(o+24,load64(mesh));store64(o+32,load64(mesh+8));
    store64(o+232,load64(mesh+16));store64(o+240,mesh);return o;
}
// Compose a parent transform with a child's local transform in place.
fn scene_attach(o,parent) {
    if !o || !parent || o==parent {return 0;}
    let x=load64(o+40);let y=load64(o+48);let z=load64(o+56);
    sc_apply(o+40,parent+64,x,y,z);
    sc_apply(o+208,parent+64,load64(o+208),load64(o+216),load64(o+224));
    let j=0;
    while j<24 {
        store64(o+40+j,load64(o+40+j)+load64(parent+40+j));
        store64(o+208+j,load64(o+208+j)+load64(parent+208+j));
        let p=o+64+j*3;
        sc_apply(p,parent+64,load64(p),load64(p+8),load64(p+16));j=j+8;
    }
    return o;
}
// The apparent planetary radius is the sine of the angular radius, Q16.
fn scene_planet(w,x,y,z,radius,sx,sy,sz) {
    if radius<1 || radius>65536 {return 0;}
    if !sc_unit(w+408,x,y,z) || !sc_unit(w+440,sx,sy,sz) {return 0;}
    store64(w+432,radius);return scene_environment(w,2,sc_rgb(4096,4096,4096));
}
// Axis-aligned gas grid. The optional halo is the cell padding on each
// side. In particular a live gas_cells_gpu buffer uses two ghost cells.
fn scene_volume(w,ptr,n,ghost,x,y,z,extent,density,brightness) {
    if !ptr || n<2 || n>512 || ghost<0 || ghost>16 || extent<64 || density<0 || brightness<0 {return 0;}
    store64(w+600,0);sc_v(w+288,x,y,z);store64(w+312,extent);store64(w+320,n);store64(w+328,ptr);
    store64(w+464,ghost);store64(w+472,density);store64(w+480,brightness);return 1;
}
// Clipped emissive filament from a 3D start to a 3D end point.
fn scene_jet(w,x,y,z,dx,dy,dz,radius,color) {
    let n=load64(w+488);let len=sc_length(dx,dy,dz);
    if n>=32 || !len || radius<1 {return 0;}
    let p=w+1024+n*72;
    sc_v(p,x,y,z);sc_unit(p+24,dx,dy,dz);sc_v(p+48,len,radius,color);
    store64(w+488,n+1);return p;
}
fn scene_dispersion(w,mat,amount) {
    if mat<1 || mat>load64(w+520) || amount<0 || amount>=4096 {return 0;}
    let m=load64(w+568)+mat*96;
    if load64(m+40)-amount<4096 {return 0;}
    store64(m+88,(load64(m+88)&0xffffffffffff0000)|amount);
    if amount {scene_spectral(w,1);}return mat;
}
// Q12 turbulence strength. A separate simulation clock makes retiming
// independent of the camera timeline. Zero uses the raw density field.
fn scene_volume_detail(w,ms,strength) {
    if !load64(w+320) || ms<0 || ms>2147483647 || strength<0 || strength>16384 {return 0;}
    store64(w+504,(ms<<16)|strength);if !strength {store64(w+504,0);}return 1;
}
// Take an already placed axis-aligned volume and rotate it, with the
// supplied instance's translation as pivot. The optional orthonormal
// basis is owned by the world, so a temporary parent is safe.
fn scene_volume_rotate(w,o) {
    if !load64(w+320) || !o || load64(w+600) {return 0;}
    let x=load64(w+288)-load64(o+40);let y=load64(w+296)-load64(o+48);let z=load64(w+304)-load64(o+56);
    sc_apply(w+288,o+64,x,y,z);
    let k=0;
    while k<24 {store64(w+288+k,load64(w+288+k)+load64(o+40+k));k=k+8;}
    sc_words(w+608,o+64,72);store64(w+600,1);return 1;
}

// A previous rigid pose, in the same 96-byte layout as cine_pose_us.
// Translation-only motion needs no transform table.
fn scene_previous(w,o,pose) {
    if !w || !o || !pose {return 0;}
    let offset=o-load64(w+560);
    if offset<0 || offset>=load64(w+512)*256 || offset%256 {return 0;}
    let p=load64(w+680)+(offset>>8)*80;
    sc_words(o+208,pose,24);sc_words(p+8,pose+24,72);
    store64(p,1);store64(w+688,1);return o;
}
// Signed Brown-Conrady radial coefficients in Q16, applied to film
// coordinates relative to the optical axis before thin-lens sampling.
fn scene_lens(w,k1,k2) {
    if !w || sc_abs(k1)>32768 || sc_abs(k2)>32768 {return 0;}
    store64(w+776,k1);store64(w+784,k2);return 1;
}
// Q12 strength of horizontal diffraction and internal ghost reflections.
// It affects the display transform only. Scene radiance stays ungraded.
fn scene_glare(w,strength) {
    if !w || strength<0 || strength>4096 {return 0;}
    store64(w+792,strength);return 1;
}
// Axis-angle rotation for rigid groups. The pivot stays in world space.
// Unit axis and angle use Q16 and microradians respectively.
fn sc_axis_rotation(p,x,y,z,theta) {
    let c=sc_cos(theta);let s=sc_sin(theta);let k=65536-c;
    let a=(x*y*k)>>32;let b=(x*z*k)>>32;let d=(y*z*k)>>32;
    sc_v(p,c+(x*x*k>>32),a+(z*s>>16),b-(y*s>>16));
    sc_v(p+24,a-(z*s>>16),c+(y*y*k>>32),d+(x*s>>16));
    sc_v(p+48,b+(y*s>>16),d-(x*s>>16),c+(z*z*k>>32));
    return p;
}
fn scene_previous_group(w,begin,end,pivot,rotation) {
    if !w || !pivot || !rotation || begin<0 || begin>end || end>load64(w+512) {return 0;}
    let mark=h_mark();let pose=h_take(96);
    while begin<end {
        let o=load64(w+560)+begin*256;let k=0;
        sc_apply(pose,rotation,load64(o+40)-load64(pivot),load64(o+48)-load64(pivot+8),load64(o+56)-load64(pivot+16));
        while k<24 {
            store64(pose+k,load64(pose+k)+load64(pivot+k));
            let src=o+64+3*k;
            sc_apply(pose+24+3*k,rotation,load64(src),load64(src+8),load64(src+16));
            k=k+8;
        }
        scene_previous(w,o,pose);begin=begin+1;
    }
    h_reset(mark);return 1;
}
// One stratified wavelength per sample. Use complete sets of sixteen.
fn scene_spectral(w,enabled) {
    if !w || (enabled!=0 && enabled!=1) {return 0;}
    store64(w+800,enabled);return 1;
}
// Isotropic random-walk scattering in a closed dielectric. Base colour is
// the single-scattering albedo. Mean free path is in Q16 world metres.
fn scene_subsurface(w,mat,mean,ior) {
    if !w || mean<16 || mean>67108864 || !scene_glass(w,mat,4096,ior) {return 0;}
    let m=load64(w+568)+mat*96;
    store64(m+88,(mean<<16)|(load64(m+88)&65535));store64(w+808,1);return mat;
}

// Photon map for one selected analytic light. The target bounds the
// emission disk or cone. The gather radius controls density estimation.
fn scene_caustics(w,light,x,y,z,range,radius,count,depth) {
    if !w || !light || range<32 || range>67108864 || radius<16 || radius>range {return 0;}
    let offset=light-load64(w+576);
    if offset<0 || offset>=load64(w+256)*80 || offset%80 {return 0;}
    if count<256 || count>1048576 || depth<1 || depth>16 {return 0;}
    sc_v(w+816,x,y,z);sc_v(w+840,range,radius,count);
    store64(w+864,depth);store64(w+872,offset/80);return 1;
}
