// Optional image-codec bridge for authoring procedural glTF textures.
// The caller owns the source image. Bindings keep an independent PNG in
// the asset resource pool, so clones and exported files retain the map.
import "material.flex";
import "../image/codecs.flex";

// Slots 0..5 are base colour, metallic-roughness, tangent normal, ambient
// occlusion, emission and transmission. Supply sRGB colours and linear bytes for
// data. A successful call returns a fresh, bilinear repeat sampler.
fn asset_bind_image(a,id,slot,image,uv) {
    let dst=ax_texture_slot(a,id,slot);
    if !dst || image<=0 || uv<0 || uv>1 ||
        (uv==1 && !asset_uvs_set(a,1)) {return 0;}
    let ctx=image_context();if !ctx {return 0;}
    let png=image_encode_png(ctx,image);
    let t=0;
    if png {
        let pool=load64(a+64);
        let owned=ax_image(pool,image_blob_data(png),image_blob_size(png),"image/png",0);
        if owned {t=ax_binding(pool,owned);}
        image_blob_free(png);
    }
    image_context_free(ctx);
    if t {store64(t+88,uv);store64(dst,t);}
    return t;
}
