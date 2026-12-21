import "../path/host.flex";
import "../../assets/import.flex";
import "../../assets/surface.flex";
import "../../compositor/color.flex";
import "../../image/codecs.flex";

// One upload per image and transfer function, even when many materials or
// channels reference the same image. All bindings are owned by the asset.
// Texels contain four 16-bit lanes. RGB is linear Q12 and alpha is linear
// coverage. Normal, metallic-roughness and occlusion maps are data.
fn mt_release(a) {
    let table=load64(a+24);
    if table {
        let n=load64(table);let j=0;
        while j<n {
            let p=table+8+32*j;
            if load64(p+8) {film_check(hsa_free(load64(p+8)));}
            j=j+1;
        }
        syscall(11,table,8+n*32,0,0,0,0);
    }
    if load64(a+16) {film_check(hsa_free(load64(a+16)));}
    return 0;
}
fn mt_upload(data,n) {
    let gpu=hsa_alloc_gpu(n);
    if gpu && hsa_upload(gpu,data,n) {hsa_free(gpu);return 0;}
    return gpu;
}
fn mt_decode(slot,t,transfer) {
    let ctx=image_context();if !ctx {return 0;}
    let image=image_decode(ctx,asset_texture_bytes(t),asset_texture_size(t));
    if !image {image_context_free(ctx);return 0;}
    let w=image_width(image);let h=image_height(image);let n=w*h;
    let data=alloc(n*8);let gpu=0;
    if data>0 {
        let j=0;let src=image_pixels(image);
        while j<n {
            let p=src+j*4;
            let r=load64(transfer+8*load8(p));let g=load64(transfer+8*load8(p+1));
            let b=load64(transfer+8*load8(p+2));let alpha=(load8(p+3)*4096+127)/255;
            store64(data+8*j,sc_rgb(r,g,b)|(alpha<<48));j=j+1;
        }
        gpu=mt_upload(data,n*8);
        syscall(11,data,n*8,0,0,0,0);
    }
    image_free(image);image_context_free(ctx);
    if gpu {sc_v(slot+8,gpu,w,h);}
    return gpu;
}
// A sampler descriptor is 96 bytes. Store the two rows of the complete
// affine UV transform, avoiding trigonometry and divisions in the shader.
fn mt_sampler(p,t,slot,tmp) {
    sc_words(p,slot+8,24);
    store64(p+24,load64(t+8)|(load64(t+16)<<16)|(load64(t+24)<<32));
    store64(p+32,load64(t+40));store64(p+40,asset_texture_set(t));
    if !asset_texture_uv(t,65536,0,tmp) || !asset_texture_uv(t,0,65536,tmp+16) {return 0;}
    let k=0;
    while k<16 {
        let bias=load64(t+48+k);
        sc_v(p+48+3*k,load64(tmp+k)-bias,load64(tmp+16+k)-bias,bias);
        k=k+8;
    }
    return 1;
}
fn mt_needed(src) {
    return load64(src+40) || load64(src+80) || load64(src+112) || load64(src+120) ||
        load64(src+128) || load64(src+136) || load64(src+144) || load64(src+152);
}
fn mt_bind_materials(a,asset) {
    let count=asset_material_count(asset);let used=0;let i=0;
    while i<count {
        if mt_needed(asset_material(asset,i+1)) || asset_material_texture(asset,i+1,5) {used=used+1;}i=i+1;
    }
    if !used {return 1;}
    let cap=16;while cap<12*used {cap=cap*2;}
    let table=alloc(8+32*cap);if table<=0 {return 0;}
    store64(table,cap);store64(a+24,table);
    let mark=h_mark();let data=h_zero(h_take(640*used),640*used);
    let tmp=h_take(32);let lut=h_take(4096);
    i=0;while i<256 {
        store64(lut+8*i,(i*4096+127)/255);
        store64(lut+2048+8*i,comp_srgb8_linear(i));i=i+1;
    }
    let ok=1;let info=data;i=0;
    while i<count && ok {
        let src=asset_material(asset,i+1);let m=a+32+i*96;
        if mt_needed(src) || asset_material_texture(asset,i+1,5) {
            // Negative width selects the descriptor layout. A positive
            // width remains the simple packed RGB texture API.
            store64(m+64,info-data);store64(m+72,-1);
            store64(m+80,load64(src+80)|(load64(src+152)<<2));
            sc_words(info,src+56,24);
            sc_v(info+24,load64(src+40),load64(src+48),load64(src+88));
            let k=0;
            while k<6 && ok {
                let t=asset_material_texture(asset,i+1,k);
                if t {
                    let color=k==0 || k==4;
                    let key=load64(t)|color;
                    let pos=((key>>3)*2654435761+color)&(cap-1);let slot=table+8+32*pos;
                    while load64(slot) && load64(slot)!=key {pos=(pos+1)&(cap-1);slot=table+8+32*pos;}
                    if !load64(slot) {
                        ok=mt_decode(slot,t,lut+color*2048)!=0;
                        if ok {store64(slot,key);}
                    }
                    if ok {ok=mt_sampler(info+64+k*96,t,slot,tmp);}
                }
                k=k+1;
            }
            info=info+640;
        }
        i=i+1;
    }
    if ok {
        let gpu=mt_upload(data,640*used);store64(a+16,gpu);ok=gpu!=0;i=0;
        while i<count {
            let m=a+32+i*96;
            if load64(m+72)<0 {store64(m+64,gpu+load64(m+64));}i=i+1;
        }
    }
    h_reset(mark);return ok;
}
fn mt_extra(asset,begin,length) {
    let i=begin;let needed=0;
    while i<begin+length && !needed {
        needed=(asset_attributes(asset,i)&4) || asset_material_texture(asset,load64(asset_triangle(asset,i)+72),2);
        i=i+1;
    }
    if !needed {return 0;}
    let extra=alloc(144*length);if extra<=0 {return -1;}
    i=0;
    while i<length {
        let row=extra+i*144;let j=begin+i;let uv=asset_uv_set(asset,j,0,1);
        if uv {sc_words(row,uv,48);}
        let map=asset_material_texture(asset,load64(asset_triangle(asset,j)+72),2);
        if map {
            let k=0;
            while k<3 {
                let p=row+48+32*k;
                if !asset_tangent_set(asset,j,k,asset_texture_set(map),p) {h_zero(p,32);}
                k=k+1;
            }
        }
        i=i+1;
    }
    return extra;
}
