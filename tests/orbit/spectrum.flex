import "../../scripts/lib/build.flex";
import "../../libs/render/rdna.flex";

fn band_luma(c) {return 3*(c&65535)+6*((c>>16)&65535)+(c>>32);}
fn band_noise(c) {
    let a=(c&65535)-((c>>16)&65535);let b=(c>>32)-((c>>16)&65535);
    return a*a+b*b;
}
// A curved black silhouette on uniform white exposes correlations
// between pixel jitter and the wavelength sequence. Compare the raw
// channels with the exact geometric coverage of the same primary rays.
fn band_edge(d,samples) {
    let m=h_mark();let width=211;let height=151;let n=width*height;
    let c=load64(d+16);let w=scene_new(4,4,1);
    let dark=scene_material(w,0,0,4096,0);
    h_assert(scene_sphere(w,dark,1603,-1380,0,67035),"sphere");
    scene_environment(w,0,sc_rgb(4096,4096,4096));scene_spectral(w,1);
    h_assert(cine_look(w,0,0,5*65536,0,0,0,0,40700,0,0),"camera");
    let rgba=h_take(n*4);let data=h_take(n*8);let mask=h_take(n*8);
    h_assert(rdna_quality(d,samples,0,0,4096) && rdna_draw(d,w,width,height,rgba,0),"edge");
    film_check(hsa_download(data,load64(c+32)+6*n*8,n*8));
    film_check(hsa_download(mask,load64(c+32)+8*n*8,n*8));
    let j=0;let partial=0;let error=0;let full=0;let sky=0;
    while j<n {
        let v=load64(data+j*8);let hits=load64(mask+j*8)>>32;
        let reference=((samples-hits)*4096+samples/2)/samples;
        let delta=sc_abs((v&65535)-reference)+sc_abs(((v>>16)&65535)-reference)+sc_abs((v>>32)-reference);
        if hits && hits<samples {partial=partial+1;error=error+delta;}
        else {
            if hits {full=full+1;}else {sky=sky+1;}
            h_assert(delta<=6,"exact white or fully obscured");
        }
        j=j+1;
    }
    h_assert(sky>n/3 && full>n/6 && partial>260,"silhouette coverage");
    h_print(1,h_cat3("Edge pixels ",h_int(partial),h_cat3(" mean absolute spectral error Q12 ",h_int(error/(3*partial)),"\n")));
    h_assert(error<3*partial*350,"spectral edge integration");
    scene_drop(w);h_reset(m);return 1;
}

// Every physical band must survive resampling. Check its slot count,
// inverse weight, and the bound used by the signed GPU accumulators.
fn band_cycle(cycle) {
    let mark=h_mark();let data=h_zero(h_take(2688),2688);
    path_bands(data);path_distribute(data,cycle);
    let slots=data+1920+8*(cycle-32);let counts=h_zero(h_take(16*8),16*8);
    let i=0;
    while i<cycle {
        let id=load64(slots+i*8);
        h_assert(id>=1 && id<=16,"physical band");
        let p=counts+8*(id-1);store64(p,load64(p)+1);i=i+1;
    }
    let k=8;
    while k<32 {
        let total=0;i=0;
        while i<16 {
            let original=data+i*40;let weighted=original+640*(cycle/32);
            let n=load64(counts+i*8);
            h_assert(n && n==load64(weighted),"weighted band coverage");
            let v=load64(weighted+k);
            h_assert(sc_abs(v)<=378295,"accumulator bound");
            h_assert(sc_abs(v*n-load64(original+k)*(cycle/16))<=n/2,"inverse band probability");
            total=total+v*n;i=i+1;
        }
        h_assert(sc_abs(total-65536*cycle)<=cycle/2,"flat spectrum preserves energy");
        k=k+8;
    }
    h_reset(mark);return 1;
}

// A saturated object, a second material on the same ID and an isolated
// dark pixel border a patch of constant-luma chromatic noise.
fn band_filter(c) {
    let m=h_mark();let width=37;let height=19;let n=width*height;
    let guides=h_zero(h_take(32*n),32*n);let src=h_take(n*8);let out=h_take(n*8);
    let i=0;
    while i<n {
        let id=19;let albedo=0;let x=i%width;
        let delta=1100;if (i*37+i/width*2)%9<4 {delta= -1100;}
        let v=sc_rgb(2048+delta,2048-delta/2,2048);
        if x<5 {id=31;v=sc_rgb(5500,605,190);}
        if x>31 {albedo=sc_rgb(4096,4096,4096);v=sc_rgb(90,1050,3900);}
        if i==n/2 {v=0;}
        if i==width*2+16 {id=71;v=sc_rgb(65535,65535,65535);}
        store64(guides+3*n*8+i*8,id);store64(guides+2*n*8+i*8,albedo);
        store64(src+i*8,v);i=i+1;
    }
    let a=h_zero(h_take(64),64);let g=film_upload(guides,32*n);let b=film_upload(src,8*n);let result=film_memory(8*n);
    sc_v(a,width,height,g);store64(a+40,3072);
    film_dispatch(load64(c+720),n,b,result,a);
    film_check(hsa_download(out,result,n*8));
    let initial=0;let final=0;i=0;
    while i<n {
        let x=i%width;let u=load64(src+i*8);let v=load64(out+i*8);
        if x<5 || x>31 || !u || u==sc_rgb(65535,65535,65535) {h_assert(u==v,"material, identity and black boundary");}
        else {
            h_assert(sc_abs(band_luma(u)-band_luma(v))<=10,"preserve luma within one linear step");
            initial=initial+band_noise(u);final=final+band_noise(v);
        }
        i=i+1;
    }
    h_assert(initial>0 && final*4<initial,"reduce false colour");
    film_check(hsa_free(g));film_check(hsa_free(b));film_check(hsa_free(result));
    h_reset(m);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(hsa_open(),"HSA");
    let d=rdna_create(b_option(argc,argv,"--kernels","build/orbit/"),RDNA_FILM);
    h_assert(d,"renderer");
    band_cycle(32);band_cycle(64);
    band_edge(d,32);band_edge(d,48);band_edge(d,64);band_filter(load64(d+16));
    rdna_destroy(d);hsa_close();return 0;
}
