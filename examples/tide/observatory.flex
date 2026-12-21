// TIDEKEEPER. An astronomical water clock photographed in a dark observatory.
import "../../scripts/lib/build.flex";
import "../../libs/render/rdna.flex";
import "../../libs/assets/edit.flex";
import "../../libs/render/path/exchange.flex";
import "atlas.flex";
import "clock.flex";
import "motion.flex";

fn tide_palette(w) {
    let m=scene_material(w,sc_rgb(3250,1695,636),4070,710,0);
    scene_material(w,sc_rgb(530,250,109),3800,1720,0);
    scene_material(w,sc_rgb(189,261,385),3540,700,0);
    scene_material(w,sc_rgb(64,98,154),1250,1660,0);
    scene_material(w,sc_rgb(4096,2150,592),500,1640,10100);
    scene_material(w,sc_rgb(770,3090,4096),0,1230,6800);
    scene_material(w,sc_rgb(30,148,368),210,2950,0);
    scene_material(w,sc_rgb(670,351,142),2300,2190,0);
    let water=scene_material(w,sc_rgb(2940,3960,4096),0,165,0);
    scene_glass(w,water,4020,5460);
    scene_material(w,sc_rgb(3580,1900,732),3990,455,0);
    scene_material(w,sc_rgb(3880,3450,2610),2240,1860,0);
    scene_material(w,sc_rgb(3800,2900,1360),0,500,17480);
    scene_material(w,sc_rgb(1610,3140,4096),0,500,11600);
    scene_material(w,sc_rgb(4050,2950,1550),2680,990,2740);
    return m;
}
fn tide_box(w,m,x,y,z,a,b,c) {
    let o=scene_box(w,m,tide_q(x),tide_q(y),tide_q(z),tide_q(a),tide_q(b),tide_q(c));
    h_assert(o,"clock case");return o;
}
fn tide_bead(w,m,x,y,z,r) {
    let o=scene_sphere(w,m,tide_q(x),tide_q(y),tide_q(z),tide_q(r));
    h_assert(o,"clock bead");return o;
}
fn tide_disk(w,m,y,r,h) {
    return scene_cylinder(w,m,0,tide_q(y),0,tide_q(r),tide_q(h));
}
fn tide_hoop(w,a,m,y,z,r,rx,ry,rz) {
    let ring=path_asset_instance(w,a,m,0,tide_q(y),tide_q(z),rx,ry,rz,tide_q(r));
    h_assert(ring,"clock ring");return ring;
}
fn tide_dial(w,m,rings,wire) {
    tide_inscription(w,m+13);
    tide_hoop(w,wire,m+4,349,-393,559,1570796,0,0);
    tide_hoop(w,wire,m,349,-393,512,1570796,0,0);
    tide_hoop(w,wire,m+4,349,-387,489,1570796,0,0);
    tide_hoop(w,wire,m+13,349,-390,632,1570796,0,0);
    tide_hoop(w,wire,m,349,-392,641,1570796,0,0);
    let i=0;
    while i<180 {
        let u=i*6283185/180;let c=sc_cos(u);let s=sc_sin(u);
        let l=6;let b=1;let metal=m;
        if !(i%3) {l=13;b=2;}
        if !(i%15) {l=22;b=4;metal=m+10;}
        let r=548-l;
        let tick=tide_box(w,metal,r*c/65536,349+r*s/65536,-393,l,b,4);
        scene_rotate(tick,0,0,u);
        if !(i%15) {
            tide_bead(w,m,654*c/65536,349+654*s/65536,-397,11);
            tide_bead(w,m+4,654*c/65536,349+654*s/65536,-386,4);
        }
        i=i+1;
    }
    tide_hoop(w,wire,m,349,0,360,260400,0,448200);
    tide_hoop(w,wire,m+10,349,0,371,260400,0,448200);
    tide_hoop(w,rings,m,349,0,313,889000,975000,0);
    tide_hoop(w,wire,m+4,349,0,319,889000,975000,0);
    tide_hoop(w,wire,m+10,349,0,278,413000,-620000,-401000);
    tide_hoop(w,wire,m+1,349,0,232,0,0,-230000);
    tide_hoop(w,wire,m,349,0,234,0,0,-230000);
    return 1;
}
fn tide_base(w,m,rings,wire) {
    tide_disk(w,m+3,-145,3550,40);
    tide_disk(w,m+2,-72,971,30);
    tide_disk(w,m,-50,924,24);
    tide_disk(w,m+2,-22,899,20);
    tide_disk(w,m+3,-1,857,1);
    tide_hoop(w,wire,m+4,-28,0,921,0,0,0);
    tide_hoop(w,rings,m,0,0,868,0,0,0);
    tide_hoop(w,wire,m,0,0,659,0,0,0);
    tide_hoop(w,wire,m,0,0,629,0,0,0);
    tide_hoop(w,wire,m+5,0,0,446,0,0,0);
    tide_disk(w,m+1,28,150,28);tide_disk(w,m,61,126,5);
    tide_disk(w,m+2,99,66,33);tide_disk(w,m,98,69,3);
    let spout= -1;
    while spout<=1 {
        let x=spout*679;let z= -spout*64;
        scene_cylinder(w,m+2,tide_q(x),tide_q(21),tide_q(z),tide_q(81),tide_q(24));
        scene_cylinder(w,m,tide_q(x),tide_q(49),tide_q(z),tide_q(73),tide_q(8));
        tide_bead(w,m+1,x,55,z,60);
        let nozzle=scene_cylinder(w,m,tide_q(spout*652),tide_q(72),tide_q(z),tide_q(51),tide_q(50));
        scene_rotate(nozzle,0,0,spout*564000);
        let lip=scene_cylinder(w,m+2,tide_q(spout*634),tide_q(101),tide_q(z),tide_q(54),tide_q(9));
        scene_rotate(lip,0,0,spout*564000);spout=spout+2;
    }
    let i=0;
    while i<150 {
        let u=i*6283185/150;let c=sc_cos(u);let s=sc_sin(u);
        let l=25;if !(i%5) {l=52;}
        let tick=tide_box(w,m,764*c/65536,2,764*s/65536,l,1,2);
        scene_rotate(tick,0,-u,0);i=i+1;
    }
    return 1;
}
fn tide_hall(w,m) {
    scene_environment(w,0,sc_rgb(116,167,245));
    // Narrow luminous panels and dark battens form long reflections in
    // the glass, beyond the physical key and rim lights.
    tide_box(w,m+3,0,1600,-4300,8000,2450,120);
    tide_box(w,m+11,-1850,1480,1360,50,960,640);
    tide_box(w,m+12,2090,1080,910,60,1060,380);
    tide_box(w,m+11,-360,2560,0,610,25,350);
    let i=0;
    while i<39 {
        let seed=tide_noise(i+10000);let x=189*i-3520;
        let y=seed%430;
        tide_box(w,m+2,x,1270,-3070,65,1940,75);
        if i%7<3 {
            let glow=m+4;if i>=20 {glow=m+5;}
            tide_box(w,glow,x+85,y+740,-3300,7+seed%9,425+(seed/53)%545,12);
        }
        tide_box(w,m,x+68,1260,-2970,5,1700,30);
        i=i+1;
    }
    i=0;
    while i<940 {
        let seed=tide_noise(8990+i);let x=seed%7500-3750;
        let y=(seed/7500)%3100-310;let z= -1005-tide_noise(i)%1860;
        let paint=m+4;if x>0 && seed%8>1 {paint=m+5;}
        if i%4 {paint=m;}
        tide_bead(w,paint,x,y,z,1+seed%10);i=i+1;
    }
    return 1;
}
fn tide_place(w,a,material,id) {
    let object=path_asset_instance(w,a,material,0,0,0,0,0,0,65536);
    h_assert(object,"simulation instance");
    let end=load64(w+560)+load64(w+512)*256;
    while object<end {scene_id(object,id);object=object+256;}return 1;
}
fn tide_upload(a) {
    h_assert(a,"CPU mesh");let gpu=path_asset(a);h_assert(gpu,"upload");asset_free(a);return gpu;
}
fn tide_write_clock(w,begin,atlas,mat,path) {
    let a=path_snapshot(w,begin,load64(w+512));
    h_assert(a && asset_copy_material(a,mat,atlas,1),"bake clock materials");
    store64(asset_material(a,9)+104,"Refracting water");
    h_print(2,h_cat3("Clock triangles ",h_int(asset_count(a)),"\n"));
    h_assert(asset_write_glb(a,path),"clock GLB");asset_free(a);return 1;
}
// Four static GPU assets, two dynamic meshes, original CPU atlas, rail,
// name pairs and optional export paths. Borrow the names until EXR export.
fn tide_open(model,clock,water,casePath,rail) {
    let c=alloc(136);h_assert(c>0,"observatory");
    store64(c,tide_upload(asset_torus(65536,1100,192,12)));
    store64(c+8,tide_upload(asset_torus(65536,235,192,8)));
    store64(c+16,tide_upload(tide_chapter()));
    let atlas=tide_atlas();store64(c+48,atlas);
    if model {h_assert(asset_write_glb(atlas,model),"globe GLB");}
    let enamel=path_asset(atlas);h_assert(enamel,"atlas upload");store64(c+24,enamel);
    store64(c+56,rail);
    store64(c+64,70001);store64(c+72,"Meridian");
    store64(c+80,70002);store64(c+88,"Water");
    store64(c+96,70003);store64(c+104,"Silk");
    sc_v(c+112,clock,water,casePath);return c;
}
fn tide_close(c) {
    let i=0;while i<6 {path_asset_drop(load64(c+8*i));i=i+1;}
    asset_free(load64(c+48));cine_sequence_free(load64(c+56));return ax_drop(c,136);
}
fn tide_surface_layer(w,c,layers,frame,ms,dx,m) {
    let fluid=0;let water=load64(c+120);
    if layers {
        fluid=asset_abc_snapshot(load64(layers),frame);
        h_assert(fluid && asset_material_count(fluid)==1,"read water sample");
        if water || load64(c+112) {h_assert(asset_box_uv(fluid),"portable water UVs");}
    }else {fluid=tide_mesh(1,ms,dx);}
    if water {
        let glass=asset_material(fluid,1);sc_v(glass,2940,3960,4096);store64(glass+32,165);
        store64(glass+104,"Refracting water");
        h_assert(asset_set_glass(fluid,1,4020,5460) && asset_write_glb(fluid,water),"water GLB");
    }
    let surface=tide_upload(fluid);store64(c+32,surface);return tide_place(w,surface,m+8,70002);
}
fn tide_scene(w,c,layers,frame,ms,step,dx,photons) {
    scene_reset(w);path_asset_drop(load64(c+32));path_asset_drop(load64(c+40));
    let m=tide_palette(w);let ring=load64(c);let wire=load64(c+8);
    tide_hall(w,m);
    // Omit the observatory and its floor from the portable clock model.
    let begin=load64(w+512)+1;
    tide_base(w,m,ring,wire);tide_dial(w,m,ring,wire);
    h_assert(path_asset_instance(w,load64(c+16),m,0,tide_q(349),tide_q(-410),1570796,0,0,65536),"chapter ring");
    if load64(c+128) {
        let housing=path_snapshot(w,begin,load64(w+512));
        h_assert(housing && asset_write_glb(housing,load64(c+128)),"clock case GLB");asset_free(housing);
    }
    let enamel=load64(c+24);let mat=path_asset_bind(w,enamel);
    let globe=path_asset_instance(w,enamel,mat,0,tide_q(349),0,0,337000+ms*120,-230000,65536);
    h_assert(scene_id(globe,70001),"globe");
    if frame {
        let pose=h_take(96);sc_words(pose,globe+40,24);sc_euler(pose+24,0,337000+(ms-step)*120,-230000);
        h_assert(scene_previous(w,globe,pose),"globe motion");
    }
    tide_surface_layer(w,c,layers,frame,ms,dx,m);
    if layers {tide_cached_grains(w,layers,frame,m);}else {
        let grains=tide_sand(ms);
        h_assert(sim_spheres(w,grains,1,m,81000,41667)==504,"grain instances");part_close(grains);
    }
    if load64(c+112) {tide_write_clock(w,begin,load64(c+48),mat,load64(c+112));}
    let cloth=0;
    if layers {
        cloth=asset_abc_snapshot(load64(layers+16),frame);
        h_assert(cloth && asset_material_count(cloth)==2,"read silk sample");
    }else {cloth=tide_curtain(ms);}
    let curtain=tide_upload(cloth);store64(c+40,curtain);
    tide_place(w,curtain,m+6,70003);scene_names(w,c+64,3);
    let light=scene_sun(w,-69,76,-40,sc_rgb(4096,3000,1640),12300,1740);
    scene_bulb(w,tide_q(980),tide_q(1630),tide_q(-540),sc_rgb(1130,2690,4096),15950,tide_q(195));
    scene_bulb(w,tide_q(-1370),tide_q(1040),tide_q(1550),sc_rgb(4096,3260,2180),11400,tide_q(325));
    if photons {h_assert(scene_caustics(w,light,0,tide_q(349),0,tide_q(830),tide_q(31),photons,6),"caustics");}
    scene_glare(w,260);
    return 1;
}
fn tide_camera(w,shot,rail,ms) {
    if h_equal(shot,"glide") {return cine_rig_us(w,rail,0,ms*1000);}
    if h_equal(shot,"dial") {
        return cine_look(w,tide_q(-345),tide_q(711),tide_q(2980),0,tide_q(407),0,
            0,54400,tide_q(2880),348000);
    }
    if h_equal(shot,"crown") {
        return cine_look(w,tide_q(1060),tide_q(957),tide_q(2020),tide_q(30),tide_q(426),tide_q(16),
            -94000,91100,tide_q(2130),201000);
    }
    if h_equal(shot,"basin") {
        return cine_look(w,tide_q(-820),tide_q(2230),tide_q(1130),0,tide_q(311),0,
            312000,61400,tide_q(2220),288000);
    }
    return 0;
}
