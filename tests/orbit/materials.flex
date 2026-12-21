import "../../scripts/lib/build.flex";
import "../../libs/render/path/assets.flex";
import "../../libs/render/path/export.flex";
import "../../libs/render/raster/raster.flex";
import "../../libs/assets/paint.flex";
import "../../libs/assets/edit.flex";
import "../../libs/assets/glb-write.flex";

// Same BVH, two quads. UV0 deliberately points at a transparent texel.
// UV1 reads the strip, so hidden surfaces, offsets and sampler wrapping
// are observable without relying on photographic lighting.
fn mats_quad(a,mat,z) {
    let dst=h_take(192);let uv=h_take(48);let k=0;
    while k<2 {
        let j=0;
        while j<3 {
            let v=j;if k {v=(j+2)%4;}
            let x= -65536;if v==1 || v==2 {x=65536;}
            let y= -65536;if v>1 {y=65536;}
            let c=dst+64*j;sc_v(c,x,y,z);store64(c+24,8192);store64(c+32,32768);sc_v(c+40,0,0,65536);
            store64(uv+16*j,(x+65536)/2);store64(uv+16*j+8,(65536-y)/2);j=j+1;
        }
        h_assert(asset_append(a,dst,mat,3) && asset_set_uv1(a,asset_count(a)-1,uv),"quad corners");k=k+1;
    }
    return 0;
}
fn mats_panel() {
    let a=asset_create(4,2);let pool=load64(a+64);mats_quad(a,1,0);mats_quad(a,2,-14000);
    let ctx=image_context();let im=image_create(ctx,4,1,1);let px=image_pixels(im);
    bytes_store32(px,0x000000ff);bytes_store32(px+4,0xff00ff00);
    bytes_store32(px+8,0xff00ffff);bytes_store32(px+12,0x80ff00ff);
    let png=image_encode_png(ctx,im);
    let src=ax_image(pool,image_blob_data(png),image_blob_size(png),"image/png",0);
    h_assert(src,"strip texture");image_blob_free(png);image_free(im);image_context_free(ctx);
    let t=ax_binding(pool,src);store64(t+24,9728);store64(t+88,1);
    let front=asset_material(a,1);let back=asset_material(a,2);
    store64(front+112,t);store64(front+80,1);store64(front+88,3072);
    store64(front+152,1);store64(back+152,1);sc_v(back,0,0,4096);return a;
}
fn mats_pixel(c,r,rgba,out,offset,expected) {
    let i=112*257+128+offset;
    let v=load64(out+i*8);
    if v!=expected {h_print(2,h_cat3("unexpected linear Q12 at x ",h_int(offset),h_cat3(" value ",h_int(v),"\n")));}
    h_assert(v==expected,"path color");
    let x=bytes_load32(rgba+i*4);let k=0;
    while k<3 {
        let chan=(x>>(k*8))&255;let ref=(expected>>(16*k))&65535;
        if ref {h_assert(chan>=220,"raster primary");}else {h_assert(chan==0,"raster secondary");}
        k=k+1;
    }
    return 1;
}
fn mats_scene(a,c,r,w,rgba,out,samples) {
    scene_reset(w);scene_environment(w,0,0);
    sc_v(w,0,0,3*65536);sc_identity(w+24);store64(w+88,-65536);store64(w+96,65536);
    scene_material(w,1,0,0,0);
    let mesh=path_asset(a);h_assert(mesh,"mesh upload");
    let first=path_asset_bind(w,mesh);
    h_assert(first==2 && path_asset_instance(w,mesh,first,0,0,0,0,0,0,65536),"material remap");
    path_render(c,w,257,225,samples,0,0,4096,rgba);
    film_check(hsa_download(out,load64(c+48),257*225*8));
    h_assert(raster_render(r,w,257,225,rgba,0),"raster panel");path_asset_drop(mesh);return 1;
}
fn mats_layers(c,r,w,rgba,out) {
    let a=asset_read("tests/assets/fixtures/layers.gltf");h_assert(a,"fixture");
    let model=path_asset(a);h_assert(model,"layer upload");asset_free(a);
    scene_reset(w);scene_environment(w,0,0);
    sc_v(w,-32768,32768,3*65536);sc_identity(w+24);store64(w+88,-65536);store64(w+96,65536);
    let first=path_asset_bind(w,model);
    h_assert(first && path_asset_instance(w,model,first,0,0,0,0,0,0,65536),"layers");
    path_render(c,w,257,225,1,0,0,4096,rgba);let i=257*112+128;
    film_check(hsa_download(out,load64(c+16)+160*i,160));
    let f=load64(out+152);
    h_assert(((f>>24)&8191)==4096 && ((f>>37)&8191)==2056 && (f>>50)==1795,"metal roughness AO");
    h_assert(load64(out+128)==sc_rgb(210,884,4096),"exact sRGB conversion");
    h_assert(load64(out+56)==0,"indirect empty");
    h_assert(load64(out+88)< -15000 && load64(out+96)>63000,"normal map in tangent frame");
    film_check(hsa_download(out,load64(c+48)+8*i,8));
    h_assert(load64(out)==sc_rgb(210,884,4096),"emissive independent of base");
    h_assert(raster_render(r,w,257,225,rgba,0),"raster layers");
    let value=bytes_load32(rgba+i*4);
    h_assert((value&255)>50 && ((value>>8)&255)>140 && ((value>>16)&255)>220,"emissive in viewport");
    path_asset_drop(model);return 1;
}
fn mats_glass(c,r,w,rgba,out,path) {
    let a=asset_create(2,1);mats_quad(a,1,0);
    let ctx=image_context();let im=image_create(ctx,4,1,1);let px=image_pixels(im);
    bytes_store32(px,0xffff0000);bytes_store32(px+4,0xff00ff80);
    bytes_store32(px+8,0xff0000ff);bytes_store32(px+12,0xff000000);
    let t=asset_bind_image(a,1,5,im,1);image_free(im);image_context_free(ctx);
    h_assert(t && asset_ior(a,1)==6144 && !asset_transmission(a,1),"default glass");
    store64(t+24,9728);
    h_assert(asset_set_glass(a,1,4096,5460) && !asset_set_glass(a,1,0,4095) &&
        !asset_set_glass(a,1,4097,6144),"glass factors");
    let clone=asset_clone(a);let joined=asset_join(a,clone);asset_free(a);asset_free(clone);
    h_assert(joined && asset_ior(joined,2)==5460 && asset_material_texture(joined,2,5),"join optics");
    h_assert(asset_write_glb(joined,path),"glass GLB export");asset_free(joined);
    let b=asset_read(path);
    h_assert(b && asset_ior(b,1)==5460 && asset_transmission(b,1)==4096 &&
        asset_texture_set(asset_material_texture(b,1,5))==1,"glass GLB import");
    let model=path_asset(b);h_assert(model,"mapped transmission");asset_free(b);
    scene_reset(w);scene_environment(w,0,0);
    sc_v(w,0,0,3*65536);sc_identity(w+24);store64(w+88,-65536);store64(w+96,65536);
    let first=path_asset_bind(w,model);
    h_assert(first && path_asset_instance(w,model,first,0,0,0,0,0,0,65536),"glass instance");
    scene_sun(w,0,0,1,sc_rgb(4096,4096,4096),4096,0);
    path_render(c,w,257,225,1,0,0,4096,rgba);
    let mid=257*112+128;
    film_check(hsa_download(out,load64(c+16)+(mid-56)*160,76*160));
    h_assert(load64(out+128)==sc_rgb(4096,4096,4096) && (load64(out+37*160+128)>>48)==2056 &&
        (load64(out+75*160+128)>>48)==4096,"linear transmission at UV1");
    film_check(hsa_download(out,load64(c+32)+8*(257*225*2+mid+19),8));
    h_assert(load64(out)==sc_rgb(4096,4096,4096),"albedo excludes transmission");
    film_check(hsa_download(out,load64(c+48)+(mid-56)*8,76*8));
    h_assert((load64(out)&65535)>3700 && (load64(out+37*8)&65535)>1800 &&
        (load64(out+37*8)&65535)<2200 && !load64(out+75*8),"transmission shades direct light");
    h_assert(raster_render(r,w,257,225,rgba,0),"raster glass");
    let left=load8(rgba+(mid-56)*4);let center=load8(rgba+(mid-19)*4);let right=load8(rgba+(mid+19)*4);
    h_assert(left>center && center>right && left>210 && right<60,"transmission in preview");
    path_asset_drop(model);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(hsa_open(),"HSA");
    let dir=b_option(argc,argv,"--kernels","build/orbit/");
    let c=path_create(dir);let r=raster_create(dir);let w=scene_new(4,8,2);
    let rgba=h_take(257*225*4);let out=h_take(257*225*8);
    let a=mats_panel();let m=asset_material(a,1);let t=asset_material_texture(a,1,0);
    let blue=sc_rgb(0,0,4096);let yellow=sc_rgb(4096,4096,0);let green=sc_rgb(0,4096,0);
    mats_scene(a,c,r,w,rgba,out,1);
    mats_pixel(c,r,rgba,out,-56,blue);mats_pixel(c,r,rgba,out,-19,green);
    mats_pixel(c,r,rgba,out,19,yellow);mats_pixel(c,r,rgba,out,56,blue);
    store64(t+48,65536);store64(t+8,33648);
    mats_scene(a,c,r,w,rgba,out,1);
    mats_pixel(c,r,rgba,out,-19,yellow);mats_pixel(c,r,rgba,out,19,green);
    store64(t+8,33071);mats_scene(a,c,r,w,rgba,out,1);mats_pixel(c,r,rgba,out,19,blue);
    store64(t+8,10497);store64(t+88,0);mats_scene(a,c,r,w,rgba,out,1);mats_pixel(c,r,rgba,out,19,blue);
    store64(t+88,1);store64(m+80,0);store64(t+24,9729);
    mats_scene(a,c,r,w,rgba,out,1);
    let blend=load64(out+(257*112+128)*8);
    h_assert(sc_abs((blend&65535)-2048)<3 && (blend>>16)==4096,"bilinear texel centers");
    store64(m+80,2);store64(t+24,9728);mats_scene(a,c,r,w,rgba,out,16);
    let i=0;let red=0;let seen=0;
    while i<50 {
        let j=0;
        while j<20 {
            let at=257*(91+i)+174+j;
            let v=load64(out+at*8);red=red+(v&65535);
            h_assert((v>>32)==4096,"blend background");
            if load8(rgba+at*4)>128 {seen=seen+1;}
            j=j+1;
        }
        i=i+1;
    }
    h_assert(sc_abs(red/1000-2056)<100 && sc_abs(seen-500)<65,"alpha sample coverage");
    asset_free(a);mats_layers(c,r,w,rgba,out);
    mats_glass(c,r,w,rgba,out,b_option(argc,argv,"--glb","build/orbit/glass.glb"));
    scene_drop(w);raster_destroy(r);path_destroy(c);hsa_close();
    h_print(2,"PBR, tangent, emission, two UV sets, cutouts, blend and sampler tests passed\n");return 0;
}
