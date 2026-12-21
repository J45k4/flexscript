import "../../scripts/lib/build.flex";
import "../../libs/physics/render.flex";
import "../../libs/assets/paint.flex";
import "../../libs/assets/lathe.flex";
import "../../libs/assets/glb-write.flex";
import "../../libs/assets/import.flex";

fn check_point_instances() {
    let particles=part_world(3,8);let w=scene_new(2,2,1);
    let g=part_grain(particles,part_one(),0,0,part_ratio(1,8),part_one());
    let l=part_liquid(particles,0,0,0,part_ratio(1,12));
    h_assert(w && g && l && part_tag(g,2) && part_velocity(g,part_i(2),part_i(-1),0),"grain");
    scene_material(w,1,0,0,0);scene_material(w,2,0,0,0);
    h_assert(sim_spheres(w,particles,1,2,100,10000)== -1 && !load64(w+512),"reject unknown palette");
    h_assert(sim_spheres(w,particles,1,1,4294967295,0)== -1 && !load64(w+512),"reject ID overflow");
    h_assert(sim_spheres(w,particles,4,1,100,0)==0 && !load64(w+512),"mask");
    h_assert(sim_spheres(w,particles,1,1,100,125000)==1,"one grain");
    let o=load64(w+560);
    h_assert(load64(o+8)==2 && load64(o+16)==100+part_id(g) && load64(o+136)==8192,"material, serial, radius");
    h_assert(load64(o+40)==65536 && load64(o+208)==49152 && load64(o+216)==8192,"velocity guides");
    h_assert(sim_spheres(w,particles,3,1,200,0)== -1 && load64(w+512)==1,"capacity preflight");
    h_assert(sim_spheres(w,particles,2,1,100,0)==1 && load64(o+256+16)==100+part_id(l),"liquid sphere");
    let mesh=sim_sphere_asset(particles,3,8,5);
    h_assert(mesh && asset_count(mesh)==128 && asset_material_count(mesh)==2 && asset_is_closed(mesh),
        "two tessellated particles");
    h_assert(load64(asset_triangle(mesh,0)+72)==2 && load64(asset_triangle(mesh,64)+72)==1 &&
        asset_attributes(mesh,15)==3,"particle palette and normals");
    let bounds=h_take(48);asset_bounds(mesh,bounds);
    h_assert(load64(bounds+8)== -8192 && load64(bounds+32)==8192,"full particle diameter");
    asset_free(mesh);
    h_assert(!sim_sphere_asset(particles,4,8,5) && !sim_sphere_asset(particles,1,2,5) &&
        !sim_sphere_asset(particles,1,65536,65536),"invalid or empty particle mesh");
    store64(g,part_i(4096));h_assert(!sim_sphere_asset(particles,1,8,5),"sphere outside scene");
    store64(g,0);h_assert(part_grain(particles,part_one(),0,0,part_ratio(1,65536),part_one()),"small grain");
    h_assert(!sim_sphere_asset(particles,1,32,12),"sub-grid sphere");
    scene_drop(w);part_close(particles);return 1;
}
fn check_field() {
    let w=part_world(1,0);let q=part_ratio(1,32);
    let f=part_field_new(33,33,33,part_ratio(-1,2),part_ratio(-1,2),part_ratio(-1,2),q);
    h_assert(w && f && !sim_liquid_asset(w,f,q),"empty field");
    h_assert(part_liquid(w,0,0,0,part_ratio(1,8)) && !sim_liquid_asset(w,f,0),"zero isovalue");
    let a=sim_liquid_asset(w,f,part_ratio(1,5));
    h_assert(a && asset_count(a)>500 && asset_is_closed(a) && asset_volume_q16(a)>0,"closed liquid surface");
    let i=0;
    while i<asset_count(a) {
        h_assert(asset_attributes(a,i)==3,"generated UV and normals");let j=0;
        while j<3 {
            let p=asset_triangle(a,i)+24*j;let n=asset_normal(a,i,j);
            let len=sc_length(load64(p),load64(p+8),load64(p+16));
            h_assert(len>0 && aw_dot(p,n)/len>65400,"radial field gradient");j=j+1;
        }
        i=i+1;
    }
    asset_free(a);part_field_close(f);part_close(w);return 1;
}
fn check_shell() {
    let w=fem_world(3,1,0);let one=fem_i(1);
    let m=fem_material(w,fem_i(800),fem_i(120000),fem_ratio(1,3));
    let p=fem_add_node(w,0,0,0);let q=fem_add_node(w,one,0,0);let r=fem_add_node(w,0,one,0);
    h_assert(fem_add_shell(w,p,q,r,fem_ratio(1,100),m),"shell triangle");
    let a=sim_fem_asset(w,fem_i(800),0,32000);let b=sim_fem_asset(w,one,0,32000);
    h_assert(a && b && asset_count(a)==8 && asset_count(b)==8,"finite thickness");
    h_assert(load64(asset_triangles(a)+72)==1 && load64(asset_triangles(b)+72)==2,"hot and cold palette");
    h_assert(!sim_fem_asset(w,one,3,0) && !sim_fem_asset(w,one,0,65537),"invalid options");
    asset_free(a);asset_free(b);fem_close(w);return 1;
}
fn check_lathe(path) {
    let sec=h_take(96);
    ax_xyz(sec,0,-32768,1);ax_xyz(sec+24,65536,-32768,2);
    ax_xyz(sec+48,65536,32768,1);ax_xyz(sec+72,0,32768,0);
    h_assert(!asset_lathe(sec,4,3,1,0) && !asset_lathe(sec,4,2,2,0),"invalid section");
    let a=asset_lathe(sec,4,64,2,61000);
    h_assert(a && asset_count(a)==256 && asset_is_closed(a),"welded cylinder");
    h_assert(ax_abs(asset_volume_q16(a)-205887)<340,"lathe orientation and volume");
    h_assert(load64(asset_triangle(a,64)+72)==2 && load64(asset_triangle(a,192)+72)==1,"profile materials");
    let ctx=image_context();let im=image_create(ctx,2,1,1);let px=image_pixels(im);
    store64(px,0xfedcba9876543210);
    let t=asset_bind_image(a,2,0,im,0);
    h_assert(t && !asset_bind_image(a,2,0,im,1) && !asset_bind_image(a,0,0,im,0) &&
        !asset_bind_image(a,2,6,im,0) && asset_material_texture(a,2,0)==t,"bind and reject invalid replacements");
    image_free(im);let b=asset_clone(a);asset_free(a);
    h_assert(b && asset_write_glb(b,path),"export owned texture");asset_free(b);
    let c=asset_read(path);h_assert(c && asset_count(c)==256 && asset_is_closed(c),"GLB round trip");
    let tex=asset_material_texture(c,2,0);h_assert(tex && asset_texture_set(tex)==0,"texture UV");
    let rgb=image_decode(ctx,asset_texture_bytes(tex),asset_texture_size(tex));
    h_assert(rgb && image_width(rgb)==2 && image_height(rgb)==1 && load64(image_pixels(rgb))==0xfedcba9876543210,"exact RGBA");
    image_free(rgb);image_context_free(ctx);asset_free(c);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    check_point_instances();check_field();check_shell();
    check_lathe(b_option(argc,argv,"--glb","build/orbit/lathe.glb"));
    h_print(1,"Simulation, lathe and procedural texture checks passed.\n");return 0;
}
