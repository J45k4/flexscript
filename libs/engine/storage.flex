import "world.flex";
import "shapes.flex";

// Portable scratch memory for procedural scene builders. Immutable mesh
// and texture creation copies the data, so callers can immediately reuse it.
fn engine_buffer(bytes) {
    if bytes<1 || bytes>1073741800 {return 0;}
    return en_alloc(bytes);
}
fn engine_buffer_free(p,bytes) {en_release(p,bytes);return 0;}

// Borrow space for one procedural mesh until the next build. Once the
// largest tile is created, filling it every frame needs no more allocations.
fn en_mesh_staging(e,bytes) {
    if bytes>load64(e+17392) {
        let p=engine_buffer(bytes);if !p {return 0;}
        en_release(load64(e+17384),load64(e+17392));
        store64(e+17384,p);store64(e+17392,bytes);
    }
    return load64(e+17384);
}

// Packet at e+768. Each field is a little-endian word. One host call can
// consume all the changes and draw ranges, including in WebAssembly.
// 0 width, height, clear RGB, shadow size, uniform base (256B/pass)
// 40 instance data, count, update ranges (first,count), range count
// 72 commands (pass,mesh*,texture triple*,first,count), command count
// 88 resource ops (descriptor*,create), op count, instance capacity
// 112 post enabled, 120 shadow refresh, 128 active uniform mask
// Bit 8 selects the common 128-byte light block, bit 9 draws the sky,
// bit 10 includes the extra 128 bytes of rectangular light axes,
// bit 11 updates the last 32 bytes (world visibility, packet+6336),
// bit 12 uploads the dirty boxes in the volume at *(packet+6368).
// 136 visibility serial, 144 visible count, 152 flags, 160 clear float4*,
// 168 environment descriptor, 176 opaque copy needed, 184 float colour
// supported, 192 linear HDR enabled, 200 idle frames, 208 reflector enabled,
// 216 reflection refresh, 224 plane Y, 232 strength, 240 node, 248 local Y.
fn en_create(w,h,capacity,backend) {
    if !en_dimensions(w,h) || capacity<1 || capacity>65535 ||
       backend<0 || backend>ENGINE_RDNA {return 0;}
    let assets=capacity+32;
    // At most one instance per node, five geometry passes per instance,
    // one create or retire per asset, and 32 occlusion rectangles. Reserve
    // two extra mesh descriptors per node for generated display proxies.
    let meshes=assets+2*capacity;
    let bytes=en_header_bytes+(capacity+1)*en_node_bytes+(meshes+1)*128+(assets+1)*224+
              capacity*328+(meshes+assets)*16;
    let e=en_alloc(bytes);if !e {return 0;}
    store64(e+456,bytes);
    en_vec(e,capacity,w,h);store64(e+32,backend);store64(e+56,1);
    store64(e+17328,w);store64(e+17336,h);
    let root=e+en_header_bytes;store64(e+64,root);
    let p=root+(capacity+1)*en_node_bytes;store64(e+72,p);p=p+(meshes+1)*128;
    store64(e+80,p);p=p+(assets+1)*96;
    store64(e+88,p);p=p+(assets+1)*128;store64(e+136,assets);
    store64(e+416,p);p=p+capacity*8;
    store64(e+424,p);p=p+capacity*8;
    store64(e+432,p);p=p+capacity*16;
    store64(e+440,e+8192);
    let packet=engine_packet(e);
    store64(packet,w);store64(packet+8,h);store64(packet+32,e+3072);
    store64(packet+40,p);p=p+capacity*80;
    store64(packet+56,p);p=p+capacity*16;
    store64(packet+72,p);p=p+capacity*200;
    store64(packet+88,p);store64(packet+104,capacity);
    store64(packet+160,e+7568);
    en_identity(root+152);store64(root+224,1000);
    let i=capacity;
    while i {
        let n=root+i*en_node_bytes;store64(n,-i);store64(n+392,load64(e+96));store64(e+96,n);i=i-1;
    }
    render_orbit_init(e+2560,RENDER_UP_Y);
    engine_camera(e,0,0,5000,0,0,0,1900000,10,100000);
    engine_background(e,0x101827);
    engine_sun(e,-400000,800000,500000,260,760);
    engine_sun_colour(e,0xffffff);
    store64(e+6896,-1);store64(e+6904,1);
    store64(e+168,ENGINE_OCCLUSION|ENGINE_SHADOW|ENGINE_POST);
    store64(e+232,1000);store64(e+336,1024);
    engine_limits(e,500,0,268435456,60);
    engine_profile(e,ENGINE_ADAPTIVE,16667);
    return e;
}
fn en_free_image(e) {
    // A GL readback buffer is independent of the retained framebuffer.
    // Allocating the first one must not evict the image it is about to copy.
    if engine_backend(e)!=ENGINE_GL {store64(e+6888,0);}
    store64(e+7536,0);
    en_release(load64(e+6920),load64(e+6928));store64(e+6920,0);store64(e+6928,0);
    let bytes=load64(e+400);
    en_release(load64(e+368),bytes*4);en_release(load64(e+376),bytes*8);
    en_release(load64(e+392),bytes*4);
    store64(e+368,0);store64(e+376,0);store64(e+392,0);store64(e+400,0);return 1;
}
fn en_free_buffers(e) {
    en_free_image(e);
    en_release(load64(e+384),load64(e+408)*8);
    store64(e+384,0);store64(e+408,0);return 1;
}
fn en_destroy(e) {
    if !e {return 0;}
    en_release(load64(e+17344),en_fps_bytes);
    en_release(load64(e+17352),16+48*load64(e));
    let volume=load64(e+7136);
    if volume {en_release(volume,load64(volume+32));}
    let passes=load64(e+17400);
    if passes {
        let slot=0;
        while slot<8 {
            let b=passes+128+slot*48;
            en_release(load64(b+8),load64(b+16));slot=slot+1;
        }
        en_release(passes,load64(passes+104));
    }
    let table=0;
    while table<2 {
        let i=1;
        while i<=load64(e+112+table*16) {
            let a=load64(e+72+table*16)+i*128;
            if table && load64(a+56) {en_release(load64(a+56),load64(a+64));}
            en_release(load64(a),load64(a+8));i=i+1;
        }
        table=table+1;
    }
    en_release(load64(e+17384),load64(e+17392));
    en_free_buffers(e);en_release(e,load64(e+456));return 0;
}
