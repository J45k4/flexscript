import "../../libs/scene.flex";

// Glossy close-ups supply compact, coherent reflections as counterexamples
// to isolated high-radiance Monte Carlo outliers.
fn study_gloss(i) {
    let w=scene_new(12,6,3);
    let shell=scene_material(w,sc_rgb(3540,3660,3780),4096,610+i*220,0);
    let brass=scene_material(w,sc_rgb(3900,2600,860),3550,1230-i*120,0);
    let base=scene_material(w,sc_rgb(1050,1390,1870),0,3100,0);
    scene_environment(w,1,sc_rgb(1250,1620,2390));
    scene_box(w,base,0,-83000,0,410000,11000,360000);
    scene_sphere(w,shell,-40000,0,19000,72000);
    scene_sphere(w,brass,109000,-23000,73000,49000);
    scene_rotate(scene_cylinder(w,shell,93000,25000,-82000,62000,97000),0,0,510000);
    scene_bulb(w,133000-i*66000,183000,201000,sc_rgb(4096,3770,3100),49500,24500+i*6700);
    scene_bulb(w,-178000,20000+i*32000,93000,sc_rgb(3100,3750,4096),34000,23600);
    sc_v(w,i*5500,7000,331000+i*29000);
    sc_identity(w+24);store64(w+88,-65536);store64(w+96,93200);
    return w;
}

// Open studios and enclosed lighting studies, separate from the test scenes.
fn study_scene(i) {
    if i>=12 {return study_gloss(i-12);}
    let enclosed=i>=8;
    if enclosed {i=i-8;}
    let w=scene_new(20,12,4);
    let floor=scene_material(w,sc_rgb(3300,3400,3550),0,3100,0);
    let yellow=scene_material(w,sc_rgb(3730,2030,340),i%2*3000,500+i*300,0);
    let teal=scene_material(w,sc_rgb(230,2160,2450),0,2550,0);
    let pink=scene_material(w,sc_rgb(3190,480,1340),260,1930,0);
    let dark=scene_material(w,sc_rgb(640,750,885),0,3850,0);
    let mirror=scene_material(w,sc_rgb(3550,3720,3850),4020,190+i*118,0);
    if i%3==1 {scene_glass(w,mirror,3960,6030);}
    if i==2 || i==5 {scene_finish(w,floor,1,118000);}
    if i==3 {scene_finish(w,dark,2,67000);}
    scene_environment(w,i%2,sc_rgb(115+i*155,185+i*161,290+i*176));
    if enclosed {
        scene_environment(w,0,sc_rgb(90,125,155));
        scene_box(w,floor,0,161000,0,370000,7800,320000);
        scene_rotate(scene_box(w,yellow,172000,5000,-119000,83000,127000,8900),0,-630000,0);
    }
    scene_box(w,floor,0,-122000,0,500000,8000,400000);
    if i!=5 {
        let wall=dark;
        if i%2==0 || enclosed {wall=floor;}
        scene_box(w,wall,0,20000,-158000,450000,255000,6800);
        scene_box(w,teal,232000,4000,0,6200,205000,270000);
        if i<4 {scene_box(w,pink,-233000,4000,0,6200,205000,270000);}
    }
    scene_sphere(w,yellow,-132000+2900*i,-60000,70000-i*14000,54000);
    scene_rotate(scene_box(w,pink,-49000,-27000,-76000,62800,87000,29100),0,200000+i*112000,0);
    scene_sphere(w,mirror,-3500,-72000,121000-i*7200,42000);
    scene_cylinder(w,teal,119000,-70500,51000,56500,43500);
    scene_sphere(w,floor,119000,24000,51000,51000);
    if i%2 {
        scene_sphere(w,yellow,71000,83800,-28000,23200);
        scene_rotate(scene_box(w,dark,108000,-67000,-76000,9470,47000,26300),0,379000,0);
    }
    if enclosed {
        scene_bulb(w,109000-i*59000,116000-i*3500,118000-i*29000,sc_rgb(3790,3920,4096),51000+i*5100,32000-3000*i);
    }else if i==5 || i==7 {
        scene_sun(w,1,4,2,sc_rgb(3900,4000,4096),13200,6100);
    }else {
        scene_bulb(w,-127000+34000*i,134000,-33000+19000*i,sc_rgb(4096,3380+i*70,2670+i*120),29000+3800*i,14000+i*3300);
    }
    if !enclosed && (i==2 || i==6) {scene_bulb(w,155000,65000,146000,sc_rgb(1420,2460,4096),14000,17500);}
    sc_v(w,-27400+7700*i,29500-5300*i,482000-i*8500);
    sc_identity(w+24);store64(w+88,-65536);store64(w+96,88000+i*1200);
    return w;
}

// Geometry, camera, materials and light from tests/orbit/room.flex.
// This fixture is held out of training, including its material assignments.
fn study_room() {
    let w=scene_new(32,16,4);
    let ivory=scene_material(w,sc_rgb(3380,3380,3300),0,3300,0);
    let red=scene_material(w,sc_rgb(3030,160,50),0,2300,0);
    let blue=scene_material(w,sc_rgb(40,770,2820),0,2300,0);
    let metal=scene_material(w,sc_rgb(3900,2590,1050),4096,520,0);
    let glass=scene_material(w,sc_rgb(3400,3960,4096),0,80,0);scene_glass(w,glass,4096,6150);
    scene_environment(w,0,sc_rgb(90,110,130));
    scene_box(w,ivory,0,-140000,0,200000,9000,240000);
    scene_box(w,ivory,0,165000,0,200000,9000,240000);
    scene_box(w,ivory,0,0,-205000,200000,185000,9000);
    scene_box(w,red,-205000,0,0,9000,185000,240000);
    scene_box(w,blue,205000,0,0,9000,185000,240000);
    scene_sphere(w,metal,-80000,-52000,0,78000);
    scene_sphere(w,glass,78000,-65000,55000,65000);
    scene_rotate(scene_box(w,ivory,87000,-23000,-103000,46000,108000,46000),0,510000,0);
    scene_bulb(w,0,123000,17000,sc_rgb(4096,3800,3310),50000,24000);
    sc_v(w,0,12000,489000);sc_identity(w+24);store64(w+88,-65536);store64(w+96,75000);
    return w;
}

fn study_gallery() {
    let w=scene_new(32,12,4);
    let jade=scene_material(w,sc_rgb(580,2800,1850),900,2000,0);
    let slate=scene_material(w,sc_rgb(1580,1600,1740),0,3500,0);
    let amber=scene_material(w,sc_rgb(3800,1610,390),0,3200,0);
    let steel=scene_material(w,sc_rgb(3450,3550,3720),4096,950,0);
    scene_environment(w,1,sc_rgb(905,1260,2160));
    scene_finish(w,slate,1,99000);
    scene_box(w,slate,0,-111000,0,680000,7800,710000);
    let i=0;
    while i<5 {
        let mat=jade;
        if i%2 {mat=amber;}
        let x=(i-2)*74000;let h=35000+i*12900;
        scene_cylinder(w,mat,x,h-103000,-46000+i*12600,24800,h);
        scene_sphere(w,steel,x,2*h-75000,-46000+i*12600,27800);
        i=i+1;
    }
    scene_rotate(scene_box(w,jade,-45000,-90000,116000,119000,13000,22300),0,350000,0);
    scene_bulb(w,-82000,142000,165000,sc_rgb(4096,3490,2550),44000,39500);
    scene_bulb(w,174000,211000,-101000,sc_rgb(845,2210,4096),32000,21000);
    sc_v(w,7000,37000,405000);sc_identity(w+24);store64(w+88,-65536);store64(w+96,94000);
    return w;
}

// A final, separate test of small boundaries, occlusion and indirect light.
// No arches, masonry arrangements or similarly shaped geometry in training.
fn study_atrium() {
    let w=scene_new(48,8,2);
    let stone=scene_material(w,sc_rgb(2900,2570,1830),0,2900,0);
    let dark=scene_material(w,sc_rgb(430,840,1120),0,3150,0);
    let brick=scene_material(w,sc_rgb(2970,620,190),0,3100,0);
    let bronze=scene_material(w,sc_rgb(3420,2050,910),3600,1330,0);
    let white=scene_material(w,sc_rgb(3850,3910,3950),0,2720,0);
    scene_environment(w,0,sc_rgb(105,195,280));
    scene_box(w,stone,0,-103000,0,410000,7300,326000);
    scene_box(w,dark,0,40000,-211000,410000,170000,8200);
    scene_box(w,brick,234000,43000,-15000,6000,190000,260000);
    scene_box(w,white,0,178000,-30000,310000,6500,219000);
    let arch=0;
    while arch<2 {
        let x=arch*179000-89500;let z=arch*95000-26000;
        let side= -1;
        while side<=1 {
            scene_box(w,stone,x+side*78500,-46500,z,9200,47500,21200);
            scene_box(w,bronze,x+side*78500,5700,z,13200,4900,25800);
            side=side+2;
        }
        let block=0;
        while block<9 {
            let theta=(2*block+1)*3141593/18;
            let material=stone;
            if block%2 {material=brick;}
            let dx=78500*sc_cos(theta)>>16;let dy=78500*sc_sin(theta)>>16;
            scene_rotate(scene_box(w,material,x+dx,11000+dy,z,9900,13100,21000),0,0,theta);
            block=block+1;
        }
        arch=arch+1;
    }
    scene_sphere(w,bronze,-96000,-47800,-98000,47500);
    scene_cylinder(w,white,61000,-59800,-115000,35300,35800);
    scene_sphere(w,brick,61000,13700,-115000,37800);
    scene_bulb(w,-88000,121000,147000,sc_rgb(3990,3330,2450),32200,36300);
    scene_bulb(w,89000,80800,-99500,sc_rgb(1480,2470,4096),18300,22900);
    sc_v(w,2000,11000,483000);sc_identity(w+24);store64(w+88,-65536);store64(w+96,94000);
    return w;
}
