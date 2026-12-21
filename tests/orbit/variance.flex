import "../../scripts/lib/build.flex";
import "../../libs/render/rdna.flex";

// Check both sums independently by differencing consecutive RGB accumulators.
// This includes partial progressive resolves, where the high bits of the
// moment buffer also hold the most recently displayed standard error.
fn variance_energy(r,g,b) {return (r*r+2*g*g+b*b+8)>>4;}
fn variance_check(c,old,energy,n,j) {
    let mark=h_mark();let data=h_take(n*32);let lanes=h_take(n*16);
    film_check(hsa_download(data,load64(c+40),32*n));
    film_check(hsa_download(lanes,load64(c+32)+96*n,16*n));
    let i=0;let noisy=0;
    while i<2*n {
        let cur=data+16*i;let before=old+16*i;
        let r=(load64(cur)&4294967295);let g=(load64(cur)>>32)&4294967295;let b=load64(cur+8);
        let value=variance_energy(r-(load64(before)&4294967295),g-((load64(before)>>32)&4294967295),b-load64(before+8));
        let sum=load64(energy+i*8)+value;store64(energy+i*8,sum);
        let packed=load64(lanes+i*8);h_assert((packed&0xffffffffffff)==sum,"second moment");
        let s=j+1;
        r=(r+s/2)/s;g=(g+s/2)/s;b=(b+s/2)/s;
        let mean=(r*r+2*g*g+b*b+2)>>2;
        let dev=0;
        if j && 4*sum/s>mean {dev=fixed3_root((4*sum/s-mean)/j);}
        if dev>256 {noisy=noisy+1;}
        h_assert(sc_abs(((packed>>48)&65535)-dev)<=2,"standard error");
        i=i+1;
    }
    if j>1 {h_assert(noisy>n/40,"nonzero sample variance");}
    ax_copy(old,data,32*n);h_reset(mark);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(hsa_open(),"HSA");
    let d=rdna_create(b_option(argc,argv,"--kernels","build/orbit/"),RDNA_FILM);
    let w=scene_new(8,4,4);let width=101;let height=63;let n=width*height;
    let floor=scene_material(w,sc_rgb(1800,2510,3790),540,2450,0);
    let gold=scene_material(w,sc_rgb(3400,1580,410),4040,1130,0);
    let glass=scene_material(w,sc_rgb(3600,3900,4000),0,100,0);
    scene_glass(w,glass,4096,5450);
    scene_box(w,floor,0,-82000,0,350000,5000,350000);
    scene_sphere(w,gold,-57000,-18000,0,57200);
    scene_sphere(w,glass,56000,-16000,6000,60000);
    scene_bulb(w,53000,159000,4500,sc_rgb(4096,3500,2910),26000,35000);
    scene_sun(w,1,1,-1,sc_rgb(2700,3260,4096),7200,141);
    cine_look(w,0,64000,314000,0,-12000,0,0,45600,0,142700);
    let old=h_zero(h_take(32*n),32*n);let energy=h_zero(h_take(16*n),16*n);
    let raw=h_take(4*n);let px=h_take(4*n);let batch=h_take(4*n);let c=load64(d+16);
    let guides=h_take(n*96);let copy=h_take(n*96);
    h_assert(rdna_quality(d,8,4,0,4096) && rdna_draw(d,w,width,height,raw,0),"raw");
    film_check(hsa_download(guides,load64(c+32),96*n));
    h_assert(!rdna_quality(d,8,4,-3,4096) && rdna_quality(d,8,4,RDNA_VARIANCE,4096),"select variance");
    let j=0;
    while j<8 {
        let submit=0;if !j {submit=w;}
        h_assert(rdna_refine(d,submit,width,height,px,0)==j+1,"progressive");
        variance_check(c,old,energy,n,j);j=j+1;
    }
    h_assert(!h_bytes(px,raw,4*n),"denoising changed the display");
    film_check(hsa_download(copy,load64(c+32),96*n));
    h_assert(h_bytes(copy,guides,96*n),"unmodified guide and direct/indirect buffers");
    h_assert(rdna_draw(d,w,width,height,batch,0) && h_bytes(px,batch,n*4),"same final batch");
    h_assert(rdna_quality(d,1,4,RDNA_VARIANCE,4096) && rdna_draw(d,w,width,height,batch,0),"single sample");
    h_assert(rdna_quality(d,8,4,0,4096) && rdna_draw(d,w,width,height,px,0) && h_bytes(px,raw,4*n),"restore raw");
    scene_dispersion(w,glass,46);
    h_assert(rdna_quality(d,32,4,0,4096) && rdna_draw(d,w,width,height,px,0),"spectral unfiltered");
    film_check(hsa_download(guides,load64(c+32),96*n));
    h_assert(rdna_quality(d,32,4,RDNA_VARIANCE,4096) && rdna_draw(d,w,width,height,batch,0),"spectral");
    h_assert(!h_bytes(px,batch,n*4),"spectral filter applied");
    j=0;
    while j<32 {
        let submit=0;if !j {submit=w;}
        h_assert(rdna_refine(d,submit,width,height,px,0)==j+1,"spectral progressive");j=j+1;
    }
    h_assert(h_bytes(px,batch,n*4),"spectral progressive matches batch");
    film_check(hsa_download(copy,load64(c+32),96*n));
    h_assert(h_bytes(copy,guides,96*n),"spectral guides and light passes preserved");
    h_assert(rdna_quality(d,8,4,0,4096) && !rdna_draw(d,w,width,height,px,0),"reject short spectrum");
    rdna_destroy(d);scene_drop(w);hsa_close();h_print(1,"Variance, guides and progressive equivalence passed.\n");return 0;
}
