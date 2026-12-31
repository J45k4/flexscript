// Two stock finishes and one custom effect in a single scene. There
// are no lights, environment maps or shadow settings in this example.
import "engine";

fn instrument(v: EngineVertex) -> vec4f {
    // Brass graduations and an illuminated band in a blue ceramic glaze.
    let y = abs(v.uv.y - 0.5);
    let slot = fract(72.0 * v.uv.x) - 0.5;
    let length = select(0.032,0.051,fract(12.0*v.uv.x) < 0.167);
    let tick = (1.0-smoothstep(0.042,0.091,abs(slot))) *
               (1.0-smoothstep(length,length+0.002,y)) * smoothstep(0.013,0.015,y);
    let brass = max(tick,1.0-smoothstep(0.001,0.0025,abs(y-0.058)));
    let dye = mix(v.colour,vec3f(0.95,0.72,0.33),brass);
    let glow = vec3f(0.012,0.76,1.6) * (1.0-smoothstep(0.001,0.004,y));
    let light = engine_radiance(v.world,v.normal,dye,0.24,0.18+0.7*brass,0.61,1.0);
    return vec4f(engine_display(light + glow),1.0);
}
fn place(e,mesh,mat,x,y,z) {
    let n=engine_add(e,0,mesh,mat);
    if !n || !engine_position(e,n,x,y,z) {return 0;}
    return n;
}
fn materials(e) {
    if !engine_passes(e) || !engine_camera(e,610,3840,7460,0,878,0,3560000,30,64000) {return 0;}
    let grey=engine_pbr(e,0x31343d,220,455,0,0,0);
    let floor=place(e,engine_plane(e,68000,68000,1,1),grey,0,0,0);
    if !floor || !engine_flags(e,floor,ENGINE_NO_SHADOW) {return 0;}
    let copper=engine_pbr(e,0xf5a166,980,203,160,0,0);
    let enamel=engine_pbr(e,0xe5e2dc,0,315,470,0,0);
    let basalt=engine_pbr(e,0x292f39,460,380,90,0,0);
    let ball=engine_sphere(e,930,128);
    let base=engine_drum(e,978,556,116,22,120);
    let trim=engine_drum(e,936,556,44,10,120);
    let ring=engine_torus(e,566,33,96,12);
    let i= -1;
    while i<=1 {
        let x=i*2110;let z=370-i*i*510;
        if !place(e,base,basalt,x,102,z) || !place(e,trim,copper,x,22,z) || !place(e,ring,copper,x,193,z) {return 0;}
        let finish=copper;if i>0 {finish=enamel;}
        if i && !place(e,ball,finish,x,964,z) {return 0;}
        i=i+1;
    }
    let paint=engine_pipeline(e,engine_uv_vertex,instrument);
    let glaze=engine_pbr(e,0x083045,180,240,610,0,0);
    let middle=place(e,ball,glaze,0,964,370);
    if !middle || !paint || !engine_surface_shader(e,middle,paint) ||
       !engine_rotation(e,middle,9000,0,23000) {return 0;}
    return middle;
}
fn main(argc,argv) {
    let path="materials.png";if argc>1 {path=load64(argv+8);}
    let e=engine_create(1440,810,32,ENGINE_AUTO);
    if !e {return 1;}
    let middle=materials(e);
    let ok=middle && engine_render(e) && engine_capture(e,path);
    // An optional second path captures the same scene with only stock
    // materials. There is no need to rebuild the scene or shadow map.
    if ok && argc>2 {
        ok=engine_surface_shader(e,middle,0) && engine_render(e) &&
           engine_capture(e,load64(argv+16));
    }
    engine_close(e);return !ok;
}
