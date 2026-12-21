// A fictional celestial atlas baked entirely in memory. Periodic longitude
// keeps the enamel, inlaid coastlines and brass meridians continuous at 360°.
import "../../libs/assets/paint.flex";
import "../../libs/assets/generate.flex";
import "../../libs/assets/glb-write.flex";
import "solver.flex";

fn tide_pixel(p,r,g,b) {
    store8(p,ax_clamp(r,0,255));store8(p+1,ax_clamp(g,0,255));
    store8(p+2,ax_clamp(b,0,255));store8(p+3,255);return p;
}
fn tide_smooth(v) {return v*v*(3072-2*v)>>20;}
fn tide_mix(a,b,u) {return a+((b-a)*u>>10);}
fn tide_height(x,y,pitch) {
    let a=(x&2047)/pitch;let b=(a+1)%(2048/pitch);let row=(y/pitch)*977+pitch*12971;
    let u=tide_smooth((x&(pitch-1))*1024/pitch);let v=tide_smooth((y&(pitch-1))*1024/pitch);
    let s=tide_mix(tide_noise(a+row)&1023,tide_noise(b+row)&1023,u);
    let t=tide_mix(tide_noise(a+row+977)&1023,tide_noise(b+row+977)&1023,u);
    return tide_mix(s,t,v)-512;
}
fn tide_elevation(x,y) {
    let a=x+tide_height(x,y+601,64)/15;let b=y+538+tide_height(x,y+723,128)/9;
    let z=tide_height(a,b,256)+tide_height(a,b,128)*3/4+tide_height(a,b,64)/2;
    z=z+tide_height(a,b,32)/4+tide_height(a,b,16)/6+tide_height(a,b,8)/10;
    return z+tide_height(a,b,4)/17+tide_height(a,b,2)/24;
}
fn tide_map(x,y,base,rm,lit) {
    let n=tide_noise(x+2048*y);let fleck=n%15;
    let h=tide_elevation(x,y)-85;
    let lat=ax_abs(y-512);let step=ax_min((x*24)&2047,(y*24)&2047);
    let tick=lat<12 && (x*128&2047)<180;
    let line=step<28 || lat<2 || tick;
    let halo=0;
    if h>0 {
        // Hammered brass with very fine lines of latitude and relief.
        let v=190+fleck+ax_min(34,h/8);
        if (h%70)<7 {v=v-22;}
        if line {v=v-61;}
        tide_pixel(base,v,v-51,v-124);tide_pixel(rm,255,86+fleck,221);
        if n%217==0 {halo=255;}
    }else {
        let v=16+fleck/3+ax_max(0,156+h)/8;
        tide_pixel(base,v,v+22,v+40);tide_pixel(rm,255,59+fleck,83);
        if line || (h> -126 && (-h)%43<3) {
            tide_pixel(base,170,134,73);tide_pixel(rm,255,88,209);halo=63;
        }
    }
    if ax_abs(h)<26 {
        tide_pixel(base,255,213,122);tide_pixel(rm,255,70,199);halo=189;
    }
    if lat>470 {
        let v=122+ax_min(130,(lat-470)*3)+fleck;
        tide_pixel(base,v,v-42,v-90);tide_pixel(rm,255,72,212);
    }
    tide_pixel(lit,halo,halo*4/5,halo/2);return 1;
}
fn tide_atlas() {
    let globe=asset_sphere(tide_q(232),224,112);
    h_assert(globe,"atlas");
    let mat=asset_material(globe,1);
    store64(mat+24,4096);store64(mat+40,4320);
    ax_xyz(mat+56,4320,3400,1870);store64(mat+104,"Meridian • gilt and enamel");
    let ctx=image_context();h_assert(ctx,"texture encoder");
    let color=image_create(ctx,2048,1024,0);let finish=image_create(ctx,2048,1024,0);let glow=image_create(ctx,2048,1024,0);
    h_assert(color && finish && glow,"atlas maps");
    let c=image_pixels(color);let f=image_pixels(finish);let l=image_pixels(glow);
    let i=0;
    while i<2048*1024 {
        tide_map(i%2048,i/2048,c+i*4,f+i*4,l+i*4);i=i+1;
    }
    h_assert(asset_bind_image(globe,1,0,color,0) && asset_bind_image(globe,1,1,finish,0) &&
        asset_bind_image(globe,1,4,glow,0),"map bindings");
    image_free(color);image_free(finish);image_free(glow);image_context_free(ctx);return globe;
}
