import "../../libs/physics/fluids/fields.flex";
import "../../libs/geometry/geometry.flex";
import "ship.flex";
import "sequence.flex";
// Sparse belt of rotating ice, including grazing light catches close to
// the camera. Two field graphs generate instanced fracture surfaces.
fn orb_rock(seed) {
    let g=geo_graph_new(10);
    let rock=geo_sphere(g,-7900,1200,0,45600,1);
    let lobe=geo_capsule(g,4100,0,-4110,26500,13400,-5690,32600,1);
    let body=geo_smooth_union(g,rock,lobe,8700);
    let shape=geo_noise(g,geo_noise(g,body,38300,16200,seed),17100,5940,seed+7);
    let plane=geo_plane(g,10000,-23000,0,9600,-33000,4400,1);
    let mesh=geo_tessellate(geo_intersection(g,shape,plane),0,0,0,11900,4);
    h_assert(geo_count(mesh)>0,"ice tessellation");
    let handle=path_mesh(geo_triangles(mesh),geo_count(mesh),0);h_assert(handle,"ice geometry");
    geo_mesh_free(mesh);geo_graph_free(g);return handle;
}
fn orb_ice(s,w,t,prev) {
    if !load64(s+56) {store64(s+56,orb_rock(791));store64(s+64,orb_rock(255));}
    let frost=orb_paint(w,1420,1870,2190,925,1250,5,14);
    let shale=orb_paint(w,259,336,387,1700,1800,5,9);
    let mark=h_mark();let pose=h_take(96);let i=0;
    while i<184 {
        let a=orb_hash(7902+i);let b=orb_hash(i+5330);let c=orb_hash(i+9202);
        let x=(a-2048)*10;let y=(b-2048)*6;let z=(c-3110)*11;
        let size=15+(a*b>>17);let mat=frost;
        if i%7==0 {size=size*4;mat=shale;}
        if i>110 {
            // The ring has swept a channel through the core of the belt.
            z=(c-2310)*4;y=(b-2048)*4;
            if i%4==0 {x=x/2;}else {x=x*3/4;}
            size=size/2+6;
        }
        let dx=(a-2048)/12;let dy=(c-2048)/16;let dz=(b-2048)/8;
        let ax=x+t*dx/1000;let ay=y+t*dy/1000;let az=z+t*dz/1000;
        if sc_abs(x+3370)+sc_abs(y-115)+sc_abs(z+1450)<7500 {size=size/3;}
        if i%7==0 && z> -6200 {size=size/4+20;}
        let o=scene_instance(w,load64(s+56+(i&1)*8),mat,mm(ax),mm(ay),mm(az),mm(gas_max(size,5)));
        h_assert(o,"ice instance");
        scene_rotate(o,a*1669+t*dy*3,b*1811+t*dz,c*2991+t*dx);
        store64(o+16,131072+i);
        if prev!=t {
            sc_v(pose,mm(x+prev*dx/1000),mm(y+prev*dy/1000),mm(z+prev*dz/1000));
            sc_euler(pose+24,a*1669+prev*dy*3,b*1811+prev*dz,c*2991+prev*dx);
            scene_previous(w,o,pose);
        }
        i=i+1;
    }
    h_reset(mark);return 0;
}
fn orb_smooth(t,a,b) {
    if t<=a {return 0;}if t>=b {return 65536;}
    let v=(t-a)*65536/(b-a);
    return ((v*v>>16)*(196608-2*v))>>16;
}
fn orb_escort_pose(p,q,index,us) {
    let side=1;if index&1 {side= -1;}
    let t=us/1000;let row=index/2;
    if t<12000 {
        // The pilot pair lead the crossing. Their staggered entry leaves
        // a clear lane for the player-sized craft on the centre line.
        let dt=t-4600-350*index;
        let x= -3370-1330*dt/1000+side*422;
        let y=115-767*dt/1000+side*546;
        let z= -1450-1430*dt/1000;
        return cine_transform(p,mm(x),mm(y),mm(z),-576000+sc_sin(t*1460+index*912000)*5,2320000,509000);
    }
    let join=orb_smooth(t,14900+row*1080,19000+row*940);
    let distance=(row+1)*2960+((65536-join)*(row+1)*9700>>16);
    let lag=(row+1)*2020+((65536-join)*4880>>16);
    let a=us-(180+row*170)*1000;
    let x=cine_value_us(cine_channel(q,ORB_ACTOR),a);
    let y=cine_value_us(cine_channel(q,ORB_ACTOR+1),a);
    let z=cine_value_us(cine_channel(q,ORB_ACTOR+2),a);
    x=x+mm((distance*side*735-lag*679)/1000);
    y=y+mm(1490-row*2250+((65536-join)*side*1840>>16));
    z=z+mm((distance*side*679+lag*735)/1000);
    let bank=cine_value_us(cine_channel(q,ORB_ACTOR+3),a);
    let yaw=cine_value_us(cine_channel(q,ORB_ACTOR+4),a);
    let pitch=cine_value_us(cine_channel(q,ORB_ACTOR+5),a);
    return cine_transform(p,x,y,z,bank+side*(135000+3*sc_sin(t*1430)),yaw+(65536-join)*side*4,pitch);
}
fn orb_traffic(s,w,us,old) {
    let q=load64(s);let i=0;let count=2;if us>=12000000 {count=4;}
    let mark=h_mark();let pose=h_take(96);
    while i<count {
        let size=205+i*12;
        if us>=12000000 {size=479-i/2*110;}
        let o=scene_instance(w,load64(s+8),0,0,0,0,mm(size));h_assert(scene_id(o,65537+i),"escort");
        orb_escort_pose(o+40,q,i,us);
        if us!=old {orb_escort_pose(pose,q,i,old);scene_previous(w,o,pose);}
        let start=load64(w+488);
        let drive=3100;if us>=12000000 {drive=cine_value_us(cine_channel(q,ORB_DRIVE),us);}
        else {drive=drive*(65536-orb_smooth(us/1000,5510,6800))>>16;}
        if drive>2 {
            ship_exhaust(w,o,drive);
            let j=start;
            while j<load64(w+488) {
                let jet=w+1024+j*72;store64(jet+64,sc_rgb(350,2890,3610));j=j+1;
            }
        }
        i=i+1;
    }
    h_reset(mark);return 0;
}
