import "../../libs/scene.flex";
// The orbital foundry. Layout dimensions in millimetres, angles in
// microradians. Every component is a normal scene instance.
global ORB_STATION_X= -3370;
global ORB_STATION_Y=115;
global ORB_STATION_Z= -1450;
global ORB_STATION_RX= -390000;
global ORB_STATION_RY=994000;
global ORB_STATION_RZ=410000;
global ORB_OUTER_RATE=21;
global ORB_INNER_RATE= -64;
fn mm(a) {return a*65536/1000;}
fn orb_hash(i) {
    let v=(i*747796405+2891336453)&4294967295;
    v=((v^(v>>16))*277803737)&4294967295;
    return (v^(v>>15))&4095;
}
fn orb_paint(w,r,g,b,metal,rough,pattern,repeat) {
    let m=scene_material(w,sc_rgb(r,g,b),metal,rough,0);
    h_assert(m,"station materials");scene_finish(w,m,pattern,repeat*65536);return m;
}
fn orb_palette(w) {
    let base=orb_paint(w,2380,2110,1630,1630,1580,2,16);
    orb_paint(w,470,510,550,3080,1400,2,10);
    orb_paint(w,2980,1320,310,3470,1190,2,14);
    orb_paint(w,170,235,285,1560,1860,3,7);
    orb_paint(w,3850,3700,3420,3950,520,0,1);
    scene_material(w,sc_rgb(620,2910,4050),50,1250,17400);
    scene_material(w,sc_rgb(4070,1380,295),0,1000,22400);
    orb_paint(w,2350,370,60,1120,1470,2,12);
    orb_paint(w,580,1050,1430,3770,510,0,1);
    orb_paint(w,81,75,97,1950,980,2,20);
    orb_paint(w,3650,3370,3090,760,1470,4,5);
    orb_paint(w,798,860,892,1670,1680,4,6);
    orb_paint(w,1050,1820,2810,2730,640,0,1);
    return base;
}
fn orb_part(w,root,m,x,y,z,a,b,c) {
    let o=scene_box(w,m,mm(x),mm(y),mm(z),mm(a),mm(b),mm(c));
    h_assert(o,"scene capacity");return scene_attach(o,root);
}
fn orb_frame(o,root,angle,r,z) {
    let x=sc_cos(angle)*r/1000;let y=sc_sin(angle)*r/1000;
    sc_v(o+40,x,y,mm(z));sc_v(o+208,x,y,mm(z));sc_euler(o+64,0,0,angle);
    if root {scene_attach(o,root);}return o;
}
fn orb_spin(w,root,start,delta) {
    if !delta {return 0;}
    let mark=h_mark();
    let rot=sc_axis_rotation(h_take(72),load64(root+112),load64(root+120),load64(root+128),delta);
    scene_previous_group(w,start,load64(w+512),root+40,rot);
    h_reset(mark);return 0;
}
fn orb_habitat(w,root,frame,base,t,quality,old) {
    let group=load64(w+512);
    let i=0;
    while i<80 {
        let theta=i*6283185/80+t*ORB_OUTER_RATE;
        let h=orb_hash(i);
        orb_frame(frame,root,theta,4710,0);
        let m=base;if i%10==0 {m=base+7;}else if i%5==1 {m=base+2;}
        orb_part(w,frame,base+3,0,0,0,460,191,325);
        orb_part(w,frame,m,110,0,325,282,172,78+h/80);
        orb_part(w,frame,base+1,-374,0,341,82,164,92);
        if quality>0 {
            orb_part(w,frame,base+2,435,0,322,25,206,35);
            orb_part(w,frame,base+1,231,96,431+h/80,132,34,32);
            orb_part(w,frame,base+3,99,-44,429+h/80,209,71,23);
            if i%4!=3 {orb_part(w,frame,base+5,-378,0,443,11,101,12);}
            if h>2300 {
                orb_part(w,frame,base+1,95,0,-410,207,120,112);
                orb_part(w,frame,base+7,155,0,-535,91,105,14);
            }
        }
        if i%5==0 {
            orb_part(w,frame,base+1,-980,0,0,561,79,133);
            orb_part(w,frame,base+2,-957,0,158,554,21,30);
            // Keep the radiator sweep clear of the service module.
            if i<35 || i>45 {
            orb_part(w,frame,base+3,665,0,0,275,116,200);
            orb_part(w,frame,m,785,0,0,131,152,159);
            if quality>0 {
                let j=0;
                while j<6 {
                    orb_part(w,frame,base+9,1045+j*124,0,0,50,72,448);
                    orb_part(w,frame,base+2,1045+j*124,0,465,52,77,17);
                    j=j+1;
                }
                orb_part(w,frame,base+1,1460,0,0,561,34,50);
                orb_part(w,frame,base+6,2030,0,0,18,31,37);
            }
            }
        }
        i=i+1;
    }
    orb_spin(w,root,group,(old-t)*ORB_OUTER_RATE);group=load64(w+512);
    i=0;
    while i<96 {
        orb_frame(frame,root,i*6283185/96+t*ORB_INNER_RATE,3120,0);
        orb_part(w,frame,base+1,0,0,0,120,106,223);
        orb_part(w,frame,base+2,-138,0,80,40,103,170);
        orb_part(w,frame,base+5,-185,0,177,10,87,40);
        if quality>0 {
            orb_part(w,frame,base,14,0,246,82,88,45);
            if i%6==0 {
                orb_part(w,frame,base+3,180,0,327,86,184,81);
                orb_part(w,frame,base+6,180,0,418,32,115,13);
            }
        }
        i=i+1;
    }
    orb_spin(w,root,group,(old-t)*ORB_INNER_RATE);return group;
}
fn orb_station_pose(root,x,y,z) {
    sc_v(root+40,mm(x),mm(y),mm(z));sc_v(root+208,mm(x),mm(y),mm(z));
    sc_euler(root+64,ORB_STATION_RX,ORB_STATION_RY,ORB_STATION_RZ);return root;
}
fn orb_station(w,x,y,z,t,quality) {return orb_station_at(w,x,y,z,t,quality,t);}
fn orb_station_at(w,x,y,z,t,quality,old) {
    let mark=h_mark();let root=h_zero(h_take(256),256);let frame=h_zero(h_take(256),256);
    let base=orb_palette(w);
    orb_station_pose(root,x,y,z);
    orb_habitat(w,root,frame,base,t,quality,old);
    h_reset(mark);return base;
}
