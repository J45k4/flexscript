// Visible parts shared by the live simulation and the cached effect.
// The mesh cache uses world-space metres with the rotation already baked.
import "station.flex";
import "../../libs/physics/fluids/fields.flex";

global ORB_MODULE_X= -5250;
global ORB_MODULE_Y= -1830;
global ORB_MODULE_Z=3400;
global ORB_MODULE_SCALE=446;
global ORB_VOLUME_X= -229376;
global ORB_VOLUME_Y= -196608;
global ORB_VOLUME_Z= -131072;
global ORB_VOLUME_EDGE=458752;
global ORB_VOLUME_DENSITY=119000;
global ORB_VOLUME_HEAT=418;
global ORB_VOLUME_DETAIL=4390;

fn orb_module_turn(o) {return scene_rotate(o,-185000,393000,-698000);}
fn orb_flash_hue(flash) {return sc_rgb(4096,1400+flash*18,420+flash*19);}
fn orb_flash_place(light,root,scale) {
    return sc_v(light+8,load64(root+40)+(load64(root+112)*scale>>17),
        load64(root+48)+(load64(root+120)*scale>>17),load64(root+56)+(load64(root+128)*scale>>17));
}
fn orb_ember_paint(w) {
    let bright=scene_material(w,sc_rgb(4096,1480,340),0,1000,52300);
    scene_material(w,sc_rgb(4096,580,80),0,1100,18000);
    scene_material(w,sc_rgb(4096,240,40),0,1100,4200);
    return bright;
}
fn orb_shell_paint(w) {
    let plate=orb_paint(w,1030,1230,1380,2440,1900,2,9);
    // Element enthalpy controls the colour and radiance of each torn
    // sheet, including after it has left the gas volume.
    let i=0;
    while i<10 {
        let k=i+1;
        let hue=sc_rgb(2500+gas_min(1590,i*510),295+118*i,75+5*i*i);
        let emission=10+2*k*k*k*k;
        h_assert(scene_material(w,hue,gas_max(160,2180-380*i),1100,emission),"hot alloy");
        i=i+1;
    }
    return plate;
}

// Refinery service truss. A reservoir, pipes and shutters frame the
// moving pressure shell. The shell's own live events drive the ejecta.
fn orb_service(w,root,quality) {
    let sign= -1;
    while sign<=1 {
        orb_part(w,root,2,sign*1090,0,-240,172,1110,345);
        orb_part(w,root,1,sign*1090,0,80,164,960,90);
        orb_part(w,root,8,sign*1090,793,168,160,80,30);
        orb_part(w,root,8,sign*1090,-793,168,160,80,30);
        orb_part(w,root,2,0,sign*930,-230,1445,210,280);
        orb_part(w,root,4,0,sign*930,65,1120,167,61);
        orb_part(w,root,3,0,sign*753,125,1060,36,64);
        orb_part(w,root,12,0,sign*955,-635,1360,332,184);
        if quality {
            let i=0;
            while i<15 {
                let x=(i-7)*149;
                orb_part(w,root,2,x,sign*925,168,63,100,62);
                orb_part(w,root,3,x,sign*925,238,55,80,9);
                if i%3 {orb_part(w,root,6,x,sign*925,253,9,65,10);}
                orb_part(w,root,10,sign*1090,(i-7)*91,214,105,31,42);
                orb_part(w,root,12,sign*1290,(i-7)*91,270,98,25,18);
                i=i+1;
            }
            i=0;while i<3 {
                let pipe=scene_cylinder(w,5,mm(sign*(1500+i*72)),0,mm(-190),mm(34),mm(1200));
                scene_attach(pipe,root);i=i+1;
            }
        }
        sign=sign+2;
    }
    return 0;
}
fn orb_hardware(w,root,quality) {
    orb_service(w,root,quality);orb_cowling(w,root);
    if quality {orb_backplane(w,root);}
    return root;
}
// Layered pressure cowling, radiators, tank shoulders, status bars and
// diagonal cross bracing. The exposed centre is simulated separately.
fn orb_cowling(w,root) {
    let sign= -1;
    while sign<=1 {
        let barrel=scene_cylinder(w,12,mm(sign*1330),0,mm(-330),mm(450),mm(1070));
        scene_attach(barrel,root);
        let side= -1;
        while side<=1 {
            let frame=orb_part(w,root,2,sign*1240,side*850,85,160,174,128);
            let edge=orb_part(w,frame,11,0,0,138,97,135,13);
            orb_part(w,edge,8,0,0,21,28,133,18);
            let valve=scene_cylinder(w,3,mm(sign*1330),mm(side*1020),mm(-330),mm(498),mm(120));
            scene_attach(valve,root);
            let cap=scene_sphere(w,2,mm(sign*1330),mm(side*1160),mm(-330),mm(410));
            scene_attach(cap,root);
            let bar=scene_box(w,2,mm(sign*980),mm(side*760),mm(140),mm(274),mm(52),mm(87));
            scene_rotate(bar,0,0,side*sign*-740000);scene_attach(bar,root);
            orb_part(w,bar,8,0,0,94,251,48,14);
            orb_part(w,bar,7,0,0,114,82,10,7);
            side=side+2;
        }
        let j=0;
        while j<6 {
            let y= -765+j*306;
            let hoop=scene_cylinder(w,2,mm(sign*1330),mm(y),mm(-330),mm(481),mm(39));
            scene_attach(hoop,root);
            let orb=orb_part(w,root,1,sign*1640,y,48,167,122,75);
            orb_part(w,orb,10,0,0,82,120,99,47);
            orb_part(w,orb,6,0,0,139,92,9,10);
            j=j+1;
        }
        let mast=orb_part(w,root,2,sign*1125,0,-979,245,901,400);
        orb_part(w,mast,3,0,0,-400,121,785,49);
        sign=sign+2;
    }
    return 0;
}

// Sealed bus on the back of the service module, visible after the turn.
// The central aperture stays open for the exit path of the projectile.
fn orb_backplane(w,root) {
    let sign= -1;
    while sign<=1 {
        orb_part(w,root,4,0,sign*938,-840,1200,248,77);
        let x=sign*1110;
        orb_part(w,root,10,x,0,-1030,251,1020,28);
        orb_part(w,root,2,x,0,-1080,225,988,25);
        orb_part(w,root,3,x+sign*210,0,-1106,13,970,38);
        orb_part(w,root,3,x-sign*210,0,-1106,13,970,38);
        let i=0;
        while i<10 {
            let at=i*193-870;
            let block=orb_part(w,root,4,x,at,-1124,175,88,43);
            orb_part(w,block,10,0,0,-46,151,64,5);
            if i%3 {
                orb_part(w,block,6,0,20,-55,113,9,7);
            }else {
                orb_part(w,block,8,0,0,-56,86,40,9);
            }
            let tile=orb_part(w,root,2,at,sign*960,-945,78,217,66);
            orb_part(w,tile,12,0,0,-75,57,195,18);
            if i==3 || i==6 {orb_part(w,tile,7,0,0,-98,21,153,13);}
            i=i+1;
        }
        let pipe=scene_cylinder(w,3,mm(sign*800),0,mm(-763),mm(57),mm(944));scene_attach(pipe,root);
        let rail=scene_cylinder(w,4,mm(sign*641),0,mm(-621),mm(88),mm(946));scene_attach(rail,root);
        i=0;
        while i<5 {
            let y=356*i-712;
            let collar=scene_cylinder(w,2,mm(sign*641),mm(y),mm(-621),mm(123),mm(38));
            scene_attach(collar,root);i=i+1;
        }
        sign=sign+2;
    }
    return 0;
}
