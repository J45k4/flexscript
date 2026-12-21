import "../../libs/render/raster/raster.flex";
import "../../libs/render/path/host.flex";
import "../../libs/cinema/camera.flex";
import "reference.flex";

// The checks use real hardware and host output buffers. No image hash is
// assumed. Coverage, depth, UVs and IDs have independent analytic fixtures.
global rt_color=0;
global rt_ids=0;
global rt_calls=0;

fn rt_scene(w) {
    scene_reset(w);sc_v(w,0,0,0);sc_identity(w+24);
    store64(w+88,-65536);store64(w+96,65536);
    scene_environment(w,0,0);
    scene_material(w,sc_rgb(4096,0,0),0,1800,4096);
    scene_material(w,sc_rgb(0,4096,0),0,1800,4096);
    scene_material(w,sc_rgb(0,0,4096),0,1800,4096);
    return w;
}
fn rt_show(c,w,x,y) {
    let n=x*y;
    store64(rt_color-8,7181);store64(rt_color+n*4,2391);
    store64(rt_ids-8,7392);store64(rt_ids+n*8,9812);
    h_assert(raster_render(c,w,x,y,rt_color,rt_ids),"raster_render failed");
    h_assert(load64(rt_color-8)==7181 && load64(rt_color+n*4)==2391,"RGBA overrun");
    h_assert(load64(rt_ids-8)==7392 && load64(rt_ids+n*8)==9812,"ID overrun");
    rt_calls=rt_calls+1;return 0;
}
fn rt_id(i) {return load64(rt_ids+i*8);}
fn rt_rgba(i) {return bytes_load32(rt_color+i*4);}
fn rt_channel(i,k) {return load8(rt_color+i*4+k);}
fn rt_uniform(n,id) {
    let i=0;
    while i<n {
        h_assert(rt_id(i)==id,"unexpected instance ID");
        h_assert(rt_channel(i,3)==255,"unwritten RGBA pixel");
        i=i+1;
    }
    return 0;
}
fn rt_host_mesh(src,n) {
    let m=h_zero(h_take(96),96);store64(m+72,1);
    store64(m+80,n);store64(m+88,src);
    return m;
}
fn rt_corner(p,x,y,d) {
    // At 64x64 and focal ratio 1 the projection is exactly (x,y).
    return sc_v(p,(x-32)*d*1024,(32-y)*d*1024,-d*65536);
}
fn rt_triangle(p,da,db,dc) {
    rt_corner(p,0,0,da);rt_corner(p+24,64,0,db);rt_corner(p+48,0,64,dc);
    store64(p+72,1);return p;
}
fn rt_empty(c,w) {
    rt_scene(w);
    h_assert(!raster_render(c,w,0,17,rt_color,rt_ids),"zero width");
    h_assert(!raster_render(c,w,8193,1,rt_color,rt_ids),"oversize width");
    h_assert(!raster_render(c,w,8192,4096,rt_color,rt_ids),"oversize area");
    h_assert(!raster_render(c,w,1,1,0,rt_ids),"missing output");
    store64(w+96,0);
    h_assert(!raster_render(c,w,1,1,rt_color,0),"missing focal ratio");
    store64(w+96,65536);rt_show(c,w,1,1);rt_uniform(1,0);
    scene_environment(w,1,sc_rgb(3200,3200,3200));
    rt_show(c,w,257,161);rt_uniform(257*161,0);
    h_assert(rt_rgba(3)!=rt_rgba(257*160+3),"sky gradient");
    store64(rt_ids,6750);h_assert(raster_render(c,w,11,9,rt_color,0),"optional IDs");
    rt_calls=rt_calls+1;
    h_assert(rt_id(0)==6750,"null ID argument wrote old output");return 0;
}
fn rt_limits(c,w) {
    rt_scene(w);
    let back=scene_box(w,1,0,0,-3*65536,8192*65536,2*65536,65536);
    store64(back+16,-4294967307);
    rt_show(c,w,8192,1);rt_uniform(8192,-4294967307);
    rt_show(c,w,1,8192);rt_uniform(8192,-4294967307);
    let front=scene_box(w,3,0,0,-65536,65536,65536,8192);
    store64(front+16,0);
    rt_show(c,w,65,65);rt_uniform(65*65,0);
    let i=0;
    while i<65*65 {
        h_assert(rt_channel(i,2)>200 && !rt_channel(i,0),"zero ID occluder");i=i+1;
    }
    return 0;
}
fn rt_box(c,w) {
    rt_scene(w);
    let box=scene_box(w,1,0,0,-5*65536,65536,65536,65536);
    store64(box+16,4294967307);
    store64(w+360,723);store64(w+368,145);store64(w+384,390);
    rt_show(c,w,257,161);
    h_assert(load64(w+360)==723 && load64(w+368)==145 && load64(w+384)==390,"mutated path bindings");
    let i=0;
    while i<257*161 {
        let expected=0;
        if sc_abs(i%257-128)<=40 && sc_abs(i/257-80)<=40 {expected=4294967307;}
        h_assert(rt_id(i)==expected && rt_channel(i,3)==255,"projected box coverage");i=i+1;
    }
    // Long camera motion must not leave the previous frame behind.
    scene_move(box,0,0,5*65536);rt_show(c,w,257,161);rt_uniform(257*161,0);
    h_assert(cine_look(w,0,0,0,0,0,65536,0,24000,0,0),"look back");
    rt_show(c,w,257,161);h_assert(rt_id(257*80+128)==4294967307,"camera rotation");
    scene_move(box,0,0,0);scene_rotate(box,510000,931000,152000);
    rt_show(c,w,517,335);rt_uniform(517*335,4294967307);
    return 0;
}
fn rt_depth(c,w) {
    rt_scene(w);
    let a=rt_triangle(h_take(80),1,4,4);let b=rt_triangle(h_take(80),2,2,2);
    let ma=rt_host_mesh(a,1);let mb=rt_host_mesh(b,1);
    scene_instance(w,ma,1,0,0,0,65536);
    scene_instance(w,mb,2,0,0,0,65536);
    rt_show(c,w,64,64);
    let i=0;
    while i<4096 {
        let t=i%64+i/64+1;let id=0;
        // The sloped triangle has 1/Z = 1 - 3*t/256. The horizontal
        // triangle has 1/Z = 1/2. Their diagonal edge is excluded.
        if t<64 {id=2;if 3*t<128 {id=1;}}
        h_assert(rt_id(i)==id,"perspective Z or top-left bias");i=i+1;
    }
    // Reverse winding and move one vertex through the eye plane.
    sc_v(a,-65536,-65536,-2*65536);sc_v(a+24,0,65536,65536);sc_v(a+48,65536,-65536,-2*65536);
    sc_v(b,0,0,0);sc_v(b+24,0,0,0);sc_v(b+48,0,0,0);
    rt_show(c,w,127,99);
    h_assert(rt_id(49*127+63)==1 && rt_id(63)==1,"triangle crossing eye plane");
    let expected=h_take(127*99*8);bytes_copy(expected,rt_ids,127*99*8);
    let tmp=h_take(24);sc_words(tmp,a,24);sc_words(a,a+48,24);sc_words(a+48,tmp,24);
    rt_show(c,w,127,99);
    h_assert(bytes_common_prefix(rt_ids,expected,127*99*8)==127*99*8,"clipped winding mismatch");
    sc_v(a,0,0,-63);sc_v(a+24,80,0,-63);sc_v(a+48,0,80,-63);
    rt_show(c,w,64,64);rt_uniform(4096,0);return 0;
}
fn rt_planes(c,w) {
    rt_scene(w);
    let a=h_take(80);let b=h_take(80);
    rt_corner(a,-50,-40,2);rt_corner(a+24,110,-40,2);rt_corner(a+48,32,151,2);store64(a+72,1);
    rt_corner(b,6,6,2);rt_corner(b+24,56,6,2);rt_corner(b+48,6,56,2);store64(b+72,2);
    scene_instance(w,rt_host_mesh(a,1),0,0,0,0,65536);
    let second=scene_instance(w,rt_host_mesh(b,1),0,0,0,0,65536);
    rt_show(c,w,64,64);rt_uniform(4096,1);
    scene_move(second,0,0,16);rt_show(c,w,64,64);
    h_assert(rt_id(12*64+12)==2 && rt_id(63*64+12)==1,"separated layers");
    return 0;
}
fn rt_tiling(c,w) {
    rt_scene(w);
    // Two separately submitted, clipped triangles form one square. The
    // diagonal passes through every diagonal pixel centre. Reversing draw
    // order must not create holes or change which face owns an edge.
    let a=h_take(80);let b=h_take(80);
    rt_corner(a,-32,-32,1);rt_corner(a+24,96,-32,1);rt_corner(a+48,96,96,1);store64(a+72,1);
    rt_corner(b,-32,-32,1);rt_corner(b+24,96,96,1);rt_corner(b+48,-32,96,1);store64(b+72,2);
    let ma=rt_host_mesh(a,1);let mb=rt_host_mesh(b,1);
    let k=0;
    while k<2 {
        store64(w+512,0);
        if k {store64(scene_instance(w,mb,0,0,0,0,65536)+16,2);}
        store64(scene_instance(w,ma,0,0,0,0,65536)+16,1);
        if !k {store64(scene_instance(w,mb,0,0,0,0,65536)+16,2);}
        rt_show(c,w,257,257);
        let i=0;
        while i<257*257 {
            let id=1;if i%257<i/257 {id=2;}
            h_assert(rt_id(i)==id,"clipped shared edge");
            h_assert(rt_channel(i,id-1)>200,"face material ID");i=i+1;
        }
        k=k+1;
    }
    return 0;
}
fn rt_mesh(c,w) {
    rt_scene(w);
    let white=scene_material(w,sc_rgb(4096,4096,4096),0,4096,4096);
    let pixels=h_take(32);
    store64(pixels,sc_rgb(4096,0,0));store64(pixels+8,sc_rgb(0,4096,0));
    store64(pixels+16,sc_rgb(0,0,4096));store64(pixels+24,sc_rgb(4096,4096,4096));
    let tex=film_upload(pixels,32);let mat=load64(w+568)+white*96;
    store64(mat+64,tex);store64(mat+72,2);store64(mat+80,2);
    let tri=rt_triangle(h_take(80),1,4,2);let attr=h_zero(h_take(128),128);
    sc_v(attr,0,0,65536);sc_v(attr+24,0,0,65536);sc_v(attr+48,0,0,65536);
    store64(attr+88,65536);store64(attr+112,65536);
    let mesh=path_mesh(tri,1,attr);h_assert(mesh,"path_mesh");
    let o=scene_instance(w,mesh,0,0,0,0,65536);
    store64(o+16,77);store64(o+248,white-1);
    let zoom=1;
    while zoom<=2 {
        store64(w+96,65536*zoom);rt_show(c,w,64,64);
        let i=0;
        while i<4096 {
            let x=i%64;let y=i/64;
            if x+y+1<64 {
                // In the second frame all three source vertices are
                // outside the frustum. Still interpolate the original UVs.
                let a=(128-2*x-2*y-2)*4;
                let b=2*x+1+64*(zoom-1);let d=(2*y+1+64*(zoom-1))*2;
                let k=0;
                if b>a+d {k=1;}if d>a+b {k=2;}
                h_assert(rt_id(i)==77 && rt_channel(i,k)>200 && rt_channel(i,(k+1)%3)==0,"perspective UV texture");
            }
            i=i+1;
        }
        zoom=zoom+1;
    }
    store64(w+96,65536);
    store64(o+8,3);rt_show(c,w,64,64);
    h_assert(rt_channel(0,2)>200 && rt_channel(0,0)==0,"instance material override");
    let other=scene_instance(w,mesh,2,0,0,0,32768);store64(other+16,808);
    scene_rotate(other,0,0,3141593);rt_show(c,w,64,64);
    h_assert(rt_id(63*64+62)==808 && rt_channel(63*64+62,1)>200,"rotated mesh instance");
    path_mesh_drop(mesh);film_check(hsa_free(tex));return 0;
}
fn rt_dense(c,w) {
    rt_scene(w);
    let tri=h_take(80);
    sc_v(tri,-4*65536,-4*65536,0);sc_v(tri+24,4*65536,-4*65536,0);
    sc_v(tri+48,0,4*65536,0);store64(tri+72,1);
    let m=rt_host_mesh(tri,1);let i=0;
    while i<600 {
        scene_instance(w,m,1,0,0,-131072,65536);i=i+1;
    }
    scene_instance(w,m,2,0,0,-65536,65536);
    rt_show(c,w,16,16);rt_uniform(256,601);
    h_assert(load64(c+320)>=601 && load64(c+328)>4096,"dense bin and clip growth");
    store64(w+512,600);
    rt_show(c,w,16,16);rt_uniform(256,1);
    rt_show(c,w,16,16);rt_uniform(256,1);return 0;
}
fn rt_solids(c,w) {
    rt_scene(w);
    let gray=scene_material(w,sc_rgb(3500,3500,3500),0,3200,0);
    scene_sphere(w,gray,-2*65536,0,-5*65536,50000);
    scene_rotate(scene_cylinder(w,gray,0,0,-5*65536,24000,55000),0,0,1570796);
    scene_rotate(scene_box(w,gray,2*65536,0,-5*65536,50000,50000,50000),300000,500000,600000);
    scene_sun(w,0,0,65536,sc_rgb(4096,0,0),4096,0);
    rt_show(c,w,320,200);
    h_assert(rt_id(32080)==1 && rt_id(32160)==2 && rt_id(32240)==3,"solid instance IDs");
    h_assert(rt_id(32187)==2 && !rt_id(24000+160),"cylinder axis rotation");
    h_assert(rt_channel(32080,0)>150 && !rt_channel(32080,1),"sun illumination");
    store64(w+256,0);
    scene_bulb(w,-2*65536,0,-2*65536,sc_rgb(0,4096,0),25000,2000);
    rt_show(c,w,320,200);
    h_assert(rt_channel(32080,1)>150 && !rt_channel(32080,0),"point light");
    scene_finish(w,gray,1,65536*8);let pixel=rt_rgba(32080);rt_show(c,w,320,200);
    h_assert(pixel!=rt_rgba(32080),"procedural checker");
    return 0;
}
fn rt_environment(c,w) {
    rt_scene(w);scene_environment(w,0,sc_rgb(4096,4096,4096));
    let p=h_take(64);let i=0;
    while i<8 {
        let c=0;if (i&3)==1 {c=sc_rgb(0,4096,0);}
        if (i&3)==3 {c=sc_rgb(0,0,4096);}
        store64(p+i*8,c);i=i+1;
    }
    let tex=film_upload(p,64);store64(w+336,tex);store64(w+344,4);store64(w+352,2);
    rt_show(c,w,65,65);let center=65*32+32;
    h_assert(rt_channel(center,1)>200 && !rt_channel(center,2),"HDR map forward");
    cine_look(w,0,0,0,0,0,65536,0,24000,0,0);rt_show(c,w,65,65);
    h_assert(rt_channel(center,2)>200 && !rt_channel(center,1),"HDR map reverse");
    let mat=scene_material(w,sc_rgb(4096,4096,4096),0,100,0);
    scene_glass(w,mat,4096,6144);scene_sphere(w,mat,0,0,3*65536,65536);
    rt_show(c,w,65,65);
    h_assert(rt_id(center)==1 && rt_channel(center,2)>180 && rt_channel(center,1)>0,"glass environment preview");
    store64(w+336,0);film_check(hsa_free(tex));return 0;
}
fn rt_lens(c,w) {
    rt_scene(w);
    let box=scene_box(w,1,0,0,-5*65536,65536,65536,65536);
    let j=0;
    while j<2 {
        let k1=24000;let k2=10240;
        if j {k1= -18000;k2= -4096;}
        h_assert(scene_lens(w,k1,k2),"radial lens");
        rt_show(c,w,256,128);let i=0;
        while i<256*128 {
            let x=(2*(i%256)+1-256)*256;let y=(2*(i/256)+1-128)*256;
            let r=(x*x>>16)+(y*y>>16);
            let f=65536+((r*(k1+(r*k2>>16)))>>16);
            let u=sc_abs(x*f>>16);let v=sc_abs(y*f>>16);
            if sc_abs(u-16384)>8 && sc_abs(v-16384)>8 {
                h_assert(rt_id(i)==(u<16384 && v<16384),"distorted box coverage");
            }
            i=i+1;
        }
        j=j+1;
    }
    // The entire box is beyond the nominal right plane at unit focal
    // ratio. A positive radial coefficient makes its projected image visible.
    scene_move(box,6*65536,0,-5*65536);sc_v(box+136,8192,8192,8192);
    scene_lens(w,0,0);rt_show(c,w,256,128);rt_uniform(256*128,0);
    scene_lens(w,24000,10240);rt_show(c,w,256,128);
    let i=0;let visible=0;
    while i<256*128 {visible=visible+rt_id(i);i=i+1;}
    h_assert(visible>8,"radial overscan clipped visible geometry");return 0;
}
fn rt_effects(c,w) {
    rt_scene(w);
    let center=64*129+64;
    scene_jet(w,-65536,0,-3*65536,2*65536,0,0,3200,sc_rgb(0,0,4096));
    rt_show(c,w,129,129);rt_uniform(129*129,0);
    h_assert(rt_channel(center,2)>180 && rt_rgba(0)==0xff000000,"visible exhaust");
    scene_box(w,1,0,0,-2*65536,18000,18000,9000);rt_show(c,w,129,129);
    h_assert(rt_id(center)==1 && !rt_channel(center,2) && rt_channel(center,0)>180,"occluded exhaust");
    rt_scene(w);
    let grid=h_zero(h_take(512),512);let j=0;
    while j<8 {
        let x=1+(j&1);let y=1+((j>>1)&1);let z=1+(j>>2);
        store64(grid+(x+4*y+16*z)*8,3000|(6800<<16));j=j+1;
    }
    let gas=film_upload(grid,512);
    h_assert(scene_volume(w,gas,2,1,-65536,-65536,-5*65536,2*65536,4096,320),"scene volume");
    rt_show(c,w,129,129);rt_uniform(129*129,0);
    h_assert(rt_channel(center,0)>180 && rt_rgba(0)==0xff000000,"visible heated grid");
    let pivot=h_zero(h_take(256),256);sc_euler(pivot+64,0,0,1570796);
    h_assert(scene_volume_rotate(w,pivot),"rotate grid");
    rt_show(c,w,129,129);h_assert(rt_channel(center,0)>180,"rotated volume coordinates");
    let size=129*129*4;let raw=h_take(size);let detailed=h_take(size);bytes_copy(raw,rt_color,size);
    h_assert(scene_volume_detail(w,750,4096),"enable gas detail");
    rt_show(c,w,129,129);rt_uniform(129*129,0);
    h_assert(bytes_common_prefix(raw,rt_color,size)<size,"detail changes the field");
    bytes_copy(detailed,rt_color,size);
    scene_volume_detail(w,925,4096);rt_show(c,w,129,129);
    h_assert(bytes_common_prefix(detailed,rt_color,size)<size,"detail follows the simulation clock");
    scene_volume_detail(w,750,4096);rt_show(c,w,129,129);
    h_assert(bytes_common_prefix(detailed,rt_color,size)==size,"seekable gas");
    scene_box(w,3,0,0,-65536,18000,18000,9000);rt_show(c,w,129,129);
    h_assert(rt_id(center)==1 && !rt_channel(center,0) && rt_channel(center,2)>180,"occluded heated grid");
    rt_scene(w);film_check(hsa_free(gas));rt_show(c,w,129,129);
    h_assert(rt_rgba(center)==0xff000000 && !rt_id(center),"stale volume");return 0;
}
fn rt_planet(c,w) {
    rt_scene(w);scene_planet(w,44000,-22000,-55000,45000,-43000,8200,-50400);
    rt_show(c,w,321,183);rt_uniform(321*183,0);
    let n=321*183*4;let before=h_take(n);bytes_copy(before,rt_color,n);
    store64(w,50000);rt_show(c,w,321,183);
    h_assert(bytes_common_prefix(before,rt_color,n)==n,"translated infinite sky");
    cine_look(w,0,0,0,10000,-10000,-65536,0,24000,0,0);rt_show(c,w,321,183);
    h_assert(bytes_common_prefix(before,rt_color,n)<n,"rotating sky cache");
    bytes_copy(before,rt_color,n);
    scene_lens(w,23000,1200);rt_show(c,w,321,183);
    h_assert(bytes_common_prefix(before,rt_color,n)<n,"distorted sky cache");
    scene_lens(w,0,0);rt_show(c,w,321,183);
    h_assert(bytes_common_prefix(before,rt_color,n)==n,"restored sky cache");
    rt_show(c,w,1025,1025);rt_uniform(1025*1025,0);
    rt_show(c,w,321,183);rt_uniform(321*183,0);
    return 0;
}
fn rt_plate_round(n,d) {if n<0 {return -((-n+d/2)/d);}return (n+d/2)/d;}
// A plane-parallel plate from 1.5 to 2.5 metres in front of alternating
// red and green emitters. The expected screen offset follows Snell's law
// evaluated at the second interface, independently of the GPU visibility.
fn rt_plate(c,w) {
    let width=181;let height=137;let n=width*height;let mark=h_mark();
    let before=h_take(n*4);let after=h_take(n*4);
    rt_scene(w);let i=0;
    while i<21 {
        scene_box(w,1+(i%2),(i-10)*24576,0,-328680,12288,196608,1000);i=i+1;
    }
    let block=scene_box(w,3,12100,0,-65536,950,11000,1500);scene_id(block,996);
    rt_show(c,w,width,height);bytes_copy(before,rt_color,n*4);
    let mat=scene_material(w,sc_rgb(4096,4096,4096),0,100,0);
    h_assert(scene_glass(w,mat,4096,4096),"neutral dielectric");
    let plate=scene_box(w,mat,0,0,-131072,131072,131072,32768);scene_id(plate,997);
    rt_show(c,w,width,height);
    h_assert(bytes_common_prefix(before,rt_color,n*4)==n*4,"index-matched plate changes lighting");
    i=0;let picked=0;
    while i<n {
        if rt_id(i)==996 {h_assert(rt_channel(i,2)>200,"opaque foreground");picked=picked+1;}
        else {h_assert(rt_id(i)==997,"glass retains first-surface pick");}
        i=i+1;
    }
    h_assert(picked>100,"foreground coverage");
    scene_glass(w,mat,4096,6144);rt_show(c,w,width,height);bytes_copy(after,rt_color,n*4);
    let tested=0;let shifted=0;let y= -55;
    while y<=55 {
        let x= -82;
        while x<=82 {
            let square=f64_from_i64(9*height*height+5*(x*x+y*y));
            let ratio=f64_div(f64_from_i64(2*height),f64_sqrt(square));
            let mapped=f64_mul(f64_from_i64(2*x),ratio);
            let col=rt_plate_round(3*x*65536+f64_to_i64_nearest(f64_mul(mapped,f64_from_i64(65536))),5*65536);
            let vertical=f64_mul(f64_from_i64(2*y),ratio);
            let row=rt_plate_round(3*y*65536+f64_to_i64_nearest(f64_mul(vertical,f64_from_i64(65536))),5*65536);
            let j=(row+68)*width+col+90;let k=(y+68)*width+x+90;
            if rt_id(k)==997 {h_assert(rt_channel(k,2)<20,"foreground object leaks into glass");}
            // Skip the bilinear boundary and the deliberate foreground guard.
            if rt_id(k)==997 && load8(before+j*4+2)<20 &&
                bytes_load32(before+(j-1)*4)==bytes_load32(before+j*4) &&
                bytes_load32(before+(j+1)*4)==bytes_load32(before+j*4) &&
                bytes_common_prefix(before+(j-1-width)*4,before+(j-1)*4,12)==12 &&
                bytes_common_prefix(before+(j-1+width)*4,before+(j-1)*4,12)==12 {
                let red=load8(before+j*4)>150;
                h_assert((rt_channel(k,0)>150)==red && (rt_channel(k,1)>150)!=red &&
                    rt_channel(k,2)<20,"projected Snell offset");
                tested=tested+1;if (load8(before+k*4)>150)!=red {shifted=shifted+1;}
            }
            x=x+1;
        }
        y=y+5;
    }
    h_assert(tested>2300 && shifted>1000,"refracted pattern coverage");
    rt_show(c,w,1,1);rt_show(c,w,197,135);rt_show(c,w,width,height);
    h_assert(bytes_common_prefix(after,rt_color,n*4)==n*4,"glass after resizing");
    scene_lens(w,1100,-200);rt_show(c,w,129,117);
    rt_scene(w);rt_show(c,w,53,75);rt_uniform(53*75,0);
    h_print(1,h_cat3("Glass matched ",h_int(tested),h_cat3(" plate pixels, ",h_int(shifted)," shifted across a stripe.\n")));
    h_reset(mark);return 1;
}
fn main(argc,argv) {
    h_assert(argc==2,"pass the kernel directory");
    let dir=load64(argv+8);
    h_assert(!raster_create(dir),"context requires HSA");
    h_assert(hsa_open(),"HSA required");h_assert(h_equal(hsa_device_name(),"gfx1201"),"gfx1201 required");
    h_assert(!raster_create("/dev/null"),"missing kernels accepted");
    h_assert(hsa_error_text && h_equal(hsa_error_text,"raster-clear.hsaco"),"missing module diagnostic");
    let c=raster_create(dir);h_assert(c,"raster_create failed");
    let w=scene_new(1024,16,8);
    let n=1025*1025;
    rt_color=alloc(4*n+16)+8;rt_ids=alloc(8*n+16)+8;
    rt_empty(c,w);rt_limits(c,w);rt_box(c,w);rt_depth(c,w);rt_planes(c,w);rt_tiling(c,w);
    rt_mesh(c,w);rt_reference(c,w);rt_dense(c,w);rt_solids(c,w);rt_environment(c,w);rt_lens(c,w);rt_effects(c,w);rt_planet(c,w);rt_plate(c,w);
    raster_destroy(c);
    c=raster_create(h_cat(dir,"/"));h_assert(c,"second context");
    rt_scene(w);rt_show(c,w,9,13);rt_uniform(117,0);
    raster_destroy(c);scene_drop(w);h_assert(hsa_is_open,"caller owns HSA");
    hsa_close();
    h_print(1,h_cat3("Raster checks passed on gfx1201 across ",h_int(rt_calls)," frames.\n"));return 0;
}
