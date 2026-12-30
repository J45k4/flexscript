// Adapt already triangulated SDK assets, including a sampled glTF pose or
// Alembic frame. Import coordinates are Q16 metres, independent of the UI.
import "../assets/import.flex";
import "../image/codecs.flex";
import "../compositor/color.flex";
import "scene.flex";

fn en_asset_triangle(a,i,t,out,scratch) {
    let v=asset_triangle(a,i);let j=0;
    while j<3 {
        let n=asset_normal(a,i,j);let uv=asset_uv(a,i,j);
        if t {
            let channel=asset_uv_set(a,i,j,asset_texture_set(t));
            if channel {uv=channel;}
        }
        let k=0;
        while k<3 {
            render_float(out+k*4,load64(v+j*24+k*8),65536);
            render_float(out+12+k*4,load64(n+k*8),65536);k=k+1;
        }
        let u=load64(uv);let w=load64(uv+8);
        if t {
            if !asset_texture_uv(t,u,w,scratch) {return 0;}
            u=load64(scratch);w=load64(scratch+8);
        }
        render_float(out+24,u,65536);render_float(out+28,w,65536);
        out=out+32;j=j+1;
    }
    return 1;
}
fn engine_asset_mesh(e,a) {
    let count=asset_count(a);if !e || !count || count>1048576 {return 0;}
    let buf=en_alloc(count*96);if !buf {return 0;}
    let i=0;
    while i<count {en_asset_triangle(a,i,0,buf+i*96,e+7168);i=i+1;}
    let id=engine_mesh(e,buf,count*3);en_release(buf,count*96);return id;
}
fn engine_load_mesh(e,path) {
    if !e || !path {return 0;}
    let a=asset_read(path);if !a {return 0;}
    let id=engine_asset_mesh(e,a);asset_free(a);return id;
}
fn engine_decode_texture(e,data,bytes) {
    if !e || !data || bytes<=0 {return 0;}
    let ctx=image_context();if !ctx {return 0;}
    let image=image_decode(ctx,data,bytes);let tex=0;
    if image {
        tex=engine_texture(e,image_pixels(image),image_width(image),image_height(image));
        image_free(image);
    }
    image_context_free(ctx);return tex;
}
fn en_asset_code(linear) {
    let lo=0;let hi=255;
    while lo<hi {
        let m=(lo+hi)/2;
        if comp_srgb8_linear(m)<linear {lo=m+1;}else {hi=m;}
    }
    return lo;
}
// Use the first active UV binding as the mesh's primary channel. Additional
// maps must agree on both the KHR_texture_transform and sampler addressing.
fn en_asset_uv(a,id) {
    let slot=0;
    while slot<4 {
        let t=asset_material_texture(a,id,slot);if t {return t;}
        slot=slot+1;
    }
    return 0;
}
fn en_asset_map(a,id,slot,primary) {
    let t=asset_material_texture(a,id,slot);
    if !t || !primary || !en_equal(t+48,primary+48,48) || !en_equal(t+8,primary+8,16) {return 0;}
    return t;
}
fn en_asset_wrap(mode) {
    if mode==10497 {return ENGINE_REPEAT;}
    if mode==33648 {return ENGINE_MIRROR;}
    return ENGINE_CLAMP;
}
fn en_map_image(t) {
    let ctx=image_context();if !ctx {return 0;}
    let im=image_decode(ctx,asset_texture_bytes(t),asset_texture_size(t));
    image_context_free(ctx);
    if im && (image_width(im)>4096 || image_height(im)>4096) {return image_free(im);}
    return im;
}
fn en_asset_normal(e,t) {
    let im=en_map_image(t);if !im {return 0;}
    let scale=load64(t+40);let data=image_pixels(im);let w=image_width(im);let h=image_height(im);
    if scale!=4096 {
        let i=0;
        while i<w*h {
            let p=data+i*4;let n=e+7168;
            en_vec(n,(load8(p)*2-255)*scale,(load8(p+1)*2-255)*scale,(load8(p+2)*2-255)*4096);
            fixed3_normalize(n);
            let k=0;
            while k<3 {store8(p+k,render__limit(128+load64(n+k*8)*127/1000000,0,255));k=k+1;}
            i=i+1;
        }
    }
    let id=engine_texture(e,data,w,h);image_free(im);return id;
}
// glTF stores occlusion separately from the green/blue roughness/metal
// channels. Pack them once, including occlusion strength, at import time.
fn en_asset_orm(e,mr,ao) {
    let main=0;let other=0;
    if mr {main=en_map_image(mr);if !main {return 0;}}
    if ao {
        if mr && load64(mr)==load64(ao) {other=main;}else {other=en_map_image(ao);}
        if !other {image_free(main);return 0;}
        if !main {main=other;}
    }
    let w=image_width(main);let h=image_height(main);let i=0;
    while i<w*h {
        let p=image_pixels(main)+i*4;let occlusion=255;
        if ao {
            let x=(2*(i%w)+1)*image_width(other)/(2*w);let y=(2*(i/w)+1)*image_height(other)/(2*h);
            let red=load8(image_pixels(other)+(y*image_width(other)+x)*4);
            occlusion=255-(255-red)*load64(ao+40)/4096;
        }
        store8(p,occlusion);if !mr {store8(p+1,255);store8(p+2,255);}
        store8(p+3,255);i=i+1;
    }
    let id=engine_texture(e,image_pixels(main),w,h);
    if other!=main {image_free(other);}
    image_free(main);return id;
}
fn en_asset_material(e,a,id) {
    let m=asset_material(a,id);let t=asset_material_texture(a,id,0);let tex=0;
    if t {
        tex=engine_decode_texture(e,asset_texture_bytes(t),asset_texture_size(t));
        if !tex {return 0;}
    }
    let rgb=(en_asset_code(load64(m))<<16)|(en_asset_code(load64(m+8))<<8)|en_asset_code(load64(m+16));
    let rough=load64(m+32)*1000/4096;let metal=load64(m+24)*1000/4096;
    if asset_transmission(a,id)>=2048 && asset_ior(a,id)<=12288 {
        return engine_glass(e,rgb,asset_ior(a,id)*1000/4096,rough,50);
    }
    let alpha=255;let mode=0;
    if load64(m+80)==2 {alpha=load64(m+48)*255/4096;if tex {mode= -1;}}
    if load64(m+80)==1 {
        let opacity=load64(m+48);let cut=load64(m+88);
        if opacity<cut {alpha=0;}
        else if tex && cut {mode=(cut*255+opacity-1)/opacity;}
    }
    let emit=en_min(16000,load64(m+40)*1000/4096);
    if load64(m+152) {emit=1000;}
    let primary=en_asset_uv(a,id);let wrap=0;
    if primary {wrap=en_asset_wrap(load64(primary+8))+4*en_asset_wrap(load64(primary+16));}
    let mr=en_asset_map(a,id,1,primary);let ao=en_asset_map(a,id,3,primary);
    let n=en_asset_map(a,id,2,primary);let normal=0;let orm=0;
    if n {normal=en_asset_normal(e,n);if !normal {return 0;}}
    if mr || ao {orm=en_asset_orm(e,mr,ao);if !orm {return 0;}}
    return en_finish(e,rgb,alpha,tex,emit,1000-rough,metal,normal,orm,mode,wrap);
}
// Split by material in linear time. Preserve authored scene placement and
// give the whole snapshot one local parent for rigid animation.
fn engine_add_asset(e,parent,a) {
    let count=asset_count(a);let mats=asset_material_count(a);
    if !e || !count || count>1048576 || !mats {return 0;}
    let bytes=(mats+1)*16+count*96;
    let table=en_alloc(bytes);if !table {return 0;}
    let i=0;let used=0;let data=table+(mats+1)*16;
    while i<count {
        let id=load64(asset_triangle(a,i)+72);
        if id<1 || id>mats {en_release(table,bytes);return 0;}
        let entry=table+id*16;
        if !load64(entry) {used=used+1;}
        store64(entry,load64(entry)+1);i=i+1;
    }
    if used+1>load64(e)-engine_count(e) {en_release(table,bytes);return 0;}
    let group=engine_group(e,parent);let ok=group!=0;
    let p=data;i=1;
    while i<=mats {
        store64(table+i*16+8,p);p=p+load64(table+i*16)*96;i=i+1;
    }
    i=0;
    while i<count && ok {
        let id=load64(asset_triangle(a,i)+72);let slot=table+id*16+8;
        ok=en_asset_triangle(a,i,en_asset_uv(a,id),load64(slot),e+7168);
        store64(slot,load64(slot)+96);i=i+1;
    }
    i=1;
    while i<=mats && ok {
        let n=load64(table+i*16);
        if n {
            let mesh=engine_mesh(e,load64(table+i*16+8)-n*96,n*3);
            let material=en_asset_material(e,a,i);
            ok=mesh && material && engine_add(e,group,mesh,material);
        }
        i=i+1;
    }
    en_release(table,bytes);
    if !ok {engine_remove(e,group);return 0;}
    return group;
}
fn engine_load_model(e,parent,path) {
    if !e || !path {return 0;}
    let a=asset_read(path);if !a {return 0;}
    let group=engine_add_asset(e,parent,a);asset_free(a);return group;
}
