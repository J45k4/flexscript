// The Meridian instrument. The same scene and animation run on the desktop
// and in WebAssembly. Only the two entry points know about the host.
import "engine";

global orrery_blue=0;
global orrery_ringed=0;
global orrery_moon=0;
global orrery_drive=0;
global orrery_sun=0;
global orrery_earth=0;
global orrery_saturn=0;
global orrery_meridian=0;
global orrery_sapphire=0;
global orrery_error=0;
global orrery_brass=0;
global orrery_gilt=0;
global orrery_bronze=0;
global orrery_ink=0;

// Periodic value noise keeps the enamel continuous at the UV seam.
fn or_hash(x,y) {
    let n=(x*92837111+y*689287499+31741)&0x7fffffff;
    n=((n^(n>>13))*1103515245)&0x7fffffff;
    return (n^(n>>16))&1023;
}
fn or_mix(a,b,t) {return a+(b-a)*t/1024;}
fn or_smooth(t) {return t*t*(3072-2*t)/1048576;}
fn or_noise(x,y,period) {
    let ix=(x>>10)&(period-1);let jx=(ix+1)&(period-1);let iy=y>>10;
    let u=or_smooth(x&1023);let v=or_smooth(y&1023);
    return or_mix(or_mix(or_hash(ix,iy),or_hash(jx,iy),u),
                  or_mix(or_hash(ix,iy+1),or_hash(jx,iy+1),u),v);
}
fn or_cloud(x,y) {
    let i=0;let v=0;
    while i<6 {
        v=v+(or_noise(x<<i,y<<i,8<<i)>>i);
        i=i+1;
    }
    return v/2;
}
fn or_colour(p,a,b,t) {
    t=render__limit(t,0,1024);
    store8(p,or_mix(a>>16,b>>16,t));
    store8(p+1,or_mix((a>>8)&255,(b>>8)&255,t));
    store8(p+2,or_mix(a&255,b&255,t));store8(p+3,255);return 1;
}
fn or_map(e,data,kind,relief) {
    let w=512;let h=256;let y=0;
    while y<h {
        let x=0;
        while x<w {
            let p=data+(y*w+x)*4;let u=x*16;let v=y*16;
            let a=or_cloud(u,v);
            let b=or_cloud(u+a*2,v-a+2048);
            if kind<3 {
                // Every longitude meets at a single point on either pole.
                let fade=or_smooth(render__limit(en_min(y,255-y)*56,0,1024));
                a=or_mix(495,a,fade);b=or_mix(540,b,fade);
            }
            let vein=fixed3_sin((b*5+a*2+v)*400);
            if kind==0 {
                // Veined amber alabaster, illuminated from within.
                or_colour(p,0xc9470a,0xffebad,(b-300)*2+vein/6000);
            }else if kind==1 {
                // Deep ocean enamel with a gold leaf coastline.
                let altitude=a*2+b+or_hash(x,y)/16;
                store8(relief+y*w+x,render__limit(altitude-1612,0,56));
                if altitude>1640 {or_colour(p,0xf5c772,0x897645,(altitude-1640)*4);}
                else {or_colour(p,0x062b5b,0x42c7c7,(altitude-890)*3/2);}
            }else if kind==2 {
                let t=v*42+b*6+a*3;
                let bands=fixed3_sin(t*11)/4000+fixed3_sin(t*3)/5000+fixed3_sin(t*37)/12000;
                or_colour(p,0x873116,0xffe6ae,535+bands+(b-512)/2);
            }else {
                let line=render__limit((vein-880000)/1200,0,100);
                or_colour(p,0x111921,0x536069,b/2+line+or_hash(x,y)/25);
            }
            x=x+1;
        }
        y=y+1;
    }
    return engine_texture(e,data,w,h);
}
// Inlay sits slightly proud of the enamel. Encode the lip of the gold
// leaf in tangent space and give the two surfaces different roughness
// and metalness. The point samples wrap across the longitude seam.
fn or_enamel(e,data) {
    let relief=engine_buffer(512*256);if !relief {return 0;}
    let colour=or_map(e,data,1,relief);
    let i=0;
    while i<512*256 {
        let x=i%512;let y=i/512;let p=data+i*4;
        let t=load8(relief+i);
        store8(p,255);store8(p+1,174+t+or_hash(x,y)/52);
        store8(p+2,43+t*3);store8(p+3,255);i=i+1;
    }
    let orm=engine_texture(e,data,512,256);i=0;
    while i<512*256 {
        let x=i%512;let row=i-x;let p=data+i*4;
        let dx=load8(relief+row+((x+511)&511))-load8(relief+row+((x+1)&511));
        let dy=load8(relief+en_min(row+512,512*255)+x)-load8(relief+en_max(row-512,0)+x);
        store8(p,128+dx/3);store8(p+1,128+dy/3);store8(p+2,255);store8(p+3,255);i=i+1;
    }
    engine_buffer_free(relief,512*256);
    let normal=engine_texture(e,data,512,256);
    if !colour || !orm || !normal {return 0;}
    return engine_maps(e,engine_pbr(e,0xffffff,980,425,490,0,colour),normal,orm);
}

// Circumferential machining marks. The two maps share the turned parts'
// UVs. Keep high-frequency changes small so highlights stay stable in motion.
fn or_finish_map(e,data,normal) {
    let y=0;
    while y<256 {
        let x=0;
        while x<512 {
            let p=data+(y*512+x)*4;
            let line=or_noise(x*32,y*241,16)-512;
            let grain=or_hash(x,y)-512;
            let cut=or_noise(x*8,y*910,4)-512;
            if normal {
                store8(p,128+grain/200);
                store8(p+1,128+line/140+cut/130+grain/230);
                store8(p+2,255);
            }else {
                store8(p,247+grain/76);
                store8(p+1,199+line/26+cut/27+grain/65);
                store8(p+2,248+cut/91);
            }
            store8(p+3,255);x=x+1;
        }
        y=y+1;
    }
    return engine_texture(e,data,512,256);
}

fn or_part(e,parent,mesh,mat,x,y,z) {
    let id=engine_add(e,parent,mesh,mat);
    if !id || !mesh || !mat || !engine_position(e,id,x,y,z) {orrery_error=1;}
    return id;
}
fn or_group(e,parent,x,y,z) {
    let g=engine_group(e,parent);
    if !g || !engine_position(e,g,x,y,z) {orrery_error=1;}
    return g;
}
fn or_disc(e,parent,outer,inner,h,b,y,m) {
    let seg=128;if outer<200 {seg=48;}
    return or_part(e,parent,engine_drum(e,outer,inner,h,b,seg),m,0,y,0);
}
fn or_wire(e,parent,r,tube,y,m) {
    return or_part(e,parent,engine_torus(e,r,tube,144,10),m,0,y,0);
}
// A single repeated mesh per tick size, with independently tinted accents.
fn or_dial(e,parent,r,y,count,length,width,h,material) {
    let mark=engine_box(e,length,h,width);
    let major=engine_box(e,length*2,h,width*2);
    let i=0;
    while i<count {
        let angle=i*360000/count;let shape=mark;let dist=r;
        if !(i%5) {shape=major;dist=r-length/2;}
        let id=or_part(e,parent,shape,material,dist*fixed3_cos(angle)/1000000,y,-dist*fixed3_sin(angle)/1000000);
        engine_rotation(e,id,0,angle,0);
        if !(i%15) {engine_tint(e,id,0xffda88);}
        i=i+1;
    }
    return 1;
}
fn or_hour(i) {
    if i==0 {return "XII";}if i==1 {return "I";}if i==2 {return "II";}
    if i==3 {return "III";}if i==4 {return "IV";}if i==5 {return "V";}
    if i==6 {return "VI";}if i==7 {return "VII";}if i==8 {return "VIII";}
    if i==9 {return "IX";}if i==10 {return "X";}return "XI";
}
fn or_hours(e,parent) {
    let stroke=engine_box(e,5,4,33);let slant=engine_box(e,5,4,37);
    let i=0;
    while i<12 {
        let group=or_group(e,parent,0,0,0);engine_rotation(e,group,0,-30000*i,0);
        let s=or_hour(i);let width=0;let j=0;
        while load8(s+j) {
            if load8(s+j)==73 {width=width+13;}else {width=width+28;}
            j=j+1;
        }
        j=0;let x= -width/2;
        while load8(s+j) {
            let c=load8(s+j);
            if c==73 {or_part(e,group,stroke,orrery_gilt,x+6,10,-836);x=x+13;}
            else {
                let gap=0;if c==86 {gap=8;}
                let a=or_part(e,group,slant,orrery_gilt,x+14-gap,10,-836);
                let b=or_part(e,group,slant,orrery_gilt,x+14+gap,10,-836);
                engine_rotation(e,a,0,27000,0);engine_rotation(e,b,0,-27000,0);x=x+28;
            }
            j=j+1;
        }
        let mark=or_part(e,group,engine_box(e,12,4,12),orrery_gilt,216,10,-808);
        engine_rotation(e,mark,0,30000,0);
        i=i+1;
    }
    return 1;
}
// Recessed jewels, brass bezels and slotted screws on the chapter ring.
fn or_bezels(e) {
    let rim=engine_drum(e,31,16,12,4,28);let gem=engine_sphere(e,17,18);
    let screw=engine_drum(e,16,0,9,3,18);let slot=engine_box(e,22,2,4);
    let i=0;
    while i<12 {
        let g=or_group(e,0,0,0,0);engine_rotation(e,g,0,i*30000,0);
        or_part(e,g,rim,orrery_gilt,0,299,588);
        or_part(e,g,gem,orrery_sapphire,0,298,588);
        let head=or_part(e,g,screw,orrery_gilt,155,296,575);
        engine_rotation(e,head,0,i*137508,0);
        or_part(e,head,slot,orrery_ink,0,5,0);
        i=i+1;
    }
    return 1;
}
fn or_base(e,stone) {
    let b=orrery_brass;let g=orrery_gilt;let ink=orrery_ink;
    or_disc(e,0,1030,0,78,18,40,ink);
    or_disc(e,0,1040,0,20,6,86,g);
    or_disc(e,0,997,0,132,13,157,stone);
    or_wire(e,0,998,5,114,b);or_wire(e,0,998,5,201,b);
    or_dial(e,0,1000,157,180,7,9,62,b);
    or_disc(e,0,1020,0,30,7,226,b);
    or_disc(e,0,980,0,42,12,258,ink);
    or_wire(e,0,961,12,277,g);or_wire(e,0,805,6,281,g);
    or_dial(e,0,915,280,240,54,5,5,g);
    or_disc(e,0,780,0,15,4,284,stone);
    or_wire(e,0,700,5,294,b);or_wire(e,0,540,6,294,b);
    or_dial(e,0,660,292,120,40,4,4,b);
    or_bezels(e);
    or_disc(e,0,450,0,50,12,312,ink);
    or_disc(e,0,415,0,14,4,342,g);
    orrery_drive=or_group(e,0,0,378,0);
    or_disc(e,orrery_drive,350,0,42,7,0,b);
    // Equal tooth pitch with a rounded crown to catch the grazing light.
    let tooth=engine_rounded_box(e,29,37,13,2,2);let j=0;
    while j<90 {
        let a=j*4000;
        let part=or_part(e,orrery_drive,tooth,b,356*fixed3_cos(a)/1000000,0,-356*fixed3_sin(a)/1000000);
        engine_rotation(e,part,0,a,0);j=j+1;
    }
    or_disc(e,orrery_drive,320,0,12,3,26,ink);
    or_dial(e,orrery_drive,294,34,36,32,12,8,g);
    or_disc(e,0,200,0,62,18,435,b);
    or_disc(e,0,105,0,405,5,663,ink);
    or_disc(e,0,126,0,59,8,584,b);
    or_wire(e,0,118,5,556,g);or_wire(e,0,118,5,612,g);
    or_disc(e,0,115,0,66,8,684,b);
    or_disc(e,0,128,0,72,8,810,b);
    or_disc(e,0,156,0,46,15,866,g);
    let i=0;
    while i<3 {or_wire(e,0,106,5,484+i*24,g);i=i+1;}
    return 1;
}
fn or_arm(e,r,y,lift) {
    let arm=or_group(e,0,0,y,0);
    or_part(e,arm,engine_rounded_box(e,r,36,64,7,3),orrery_brass,r/2,0,0);
    or_part(e,arm,engine_rounded_box(e,r-50,10,66,2,2),orrery_ink,r/2,0,0);
    or_part(e,arm,engine_rounded_box(e,r-50,5,24,2,1),orrery_ink,r/2,19,0);
    let pin=engine_drum(e,8,0,5,1,12);let i=0;
    while i<9 {
        or_part(e,arm,pin,orrery_gilt,202+i*106,22,0);i=i+1;
    }
    let hub=or_group(e,arm,r,0,0);
    or_disc(e,hub,77,0,67,10,0,orrery_gilt);
    or_disc(e,hub,51,0,90,8,0,orrery_ink);
    or_disc(e,hub,19,0,lift,3,lift/2,orrery_brass);
    or_disc(e,hub,31,0,65,6,76,orrery_gilt);
    or_disc(e,hub,46,0,26,7,lift-12,orrery_gilt);
    or_disc(e,hub,57,0,11,3,lift-24,orrery_brass);
    or_disc(e,hub,35,0,18,4,lift-40,orrery_bronze);
    or_disc(e,hub,34,0,10,3,87,orrery_bronze);
    return arm;
}
// Radial stays support the rings from below. The lunar track is clear
// above the rail so the satellite can travel around it.
fn or_stays(e,parent,inner,outer,count) {
    let rail=engine_rounded_box(e,outer-inner+10,8,13,3,2);
    let stud=engine_drum(e,9,0,12,2,16);
    let i=0;
    while i<count {
        let stay=or_group(e,parent,0,0,0);
        engine_rotation(e,stay,0,360000*i/count+37000,0);
        or_part(e,stay,rail,orrery_bronze,(outer+inner)/2,-7,0);
        or_part(e,stay,stud,orrery_gilt,outer,-4,0);
        or_part(e,stay,stud,orrery_gilt,inner+12,-4,0);
        i=i+1;
    }
    return 1;
}
fn or_celestial(e,sun,ocean,sand) {
    let b=orrery_brass;let g=orrery_gilt;
    orrery_sun=or_part(e,0,engine_sphere(e,340,96),sun,0,1220,0);
    // Keep the fixed chapter ring behind the toothed drive and both
    // moving arms. Two brass shoes secure it to the back of the plinth.
    let seat=or_group(e,0,0,0,-624);
    engine_rotation(e,seat,0,-16000,0);
    let foot= -1;
    while foot<=1 {
        let mount=or_group(e,seat,foot*211,292,80);
        or_disc(e,mount,58,0,10,3,5,b);or_disc(e,mount,50,0,34,4,25,orrery_ink);
        or_disc(e,mount,51,0,7,2,43,g);foot=foot+2;
    }
    let halo=or_group(e,seat,0,1220,0);
    engine_rotation(e,halo,85000,0,0);
    or_disc(e,halo,946,869,38,7,0,b);
    or_disc(e,halo,931,880,42,4,0,orrery_ink);
    or_wire(e,halo,947,9,0,g);or_wire(e,halo,864,9,0,g);
    or_dial(e,halo,913,22,360,17,4,5,g);
    or_disc(e,halo,866,808,16,3,0,orrery_ink);
    or_hours(e,halo);
    or_wire(e,halo,813,4,0,b);
    let bolt=engine_sphere(e,19,16);let i=0;
    while i<24 {
        let a=i*15000;
        or_part(e,halo,bolt,g,905*fixed3_cos(a)/1000000,25,905*fixed3_sin(a)/1000000);
        i=i+1;
    }
    let arc=or_group(e,0,0,1220,0);
    engine_rotation(e,arc,62000,54000,19000);
    or_wire(e,arc,677,10,0,g);or_wire(e,arc,641,4,0,b);
    orrery_meridian=or_group(e,0,0,1220,0);
    or_wire(e,orrery_meridian,580,13,0,b);
    or_wire(e,orrery_meridian,561,4,0,g);
    // Paired collars hold the concentric wire rings together.
    i=0;
    while i<4 {
        let yoke=or_group(e,arc,0,0,0);engine_rotation(e,yoke,0,i*90000+35000,0);
        or_part(e,yoke,engine_box(e,24,16,40),b,0,0,660);
        or_part(e,yoke,bolt,g,0,3,677);i=i+1;
    }
    let axis=or_group(e,0,0,1220,0);
    engine_rotation(e,axis,0,0,-16000);
    or_disc(e,axis,11,0,323,2,487,b);
    or_part(e,axis,engine_sphere(e,38,24),g,0,654,0);
    or_disc(e,axis,26,0,66,6,373,g);
    orrery_blue=or_arm(e,1190,683,152);
    let earth=or_group(e,orrery_blue,1190,407,0);
    orrery_earth=or_part(e,earth,engine_sphere(e,260,80),ocean,0,0,0);
    let sky=or_group(e,earth,0,0,0);engine_rotation(e,sky,19000,0,-21000);
    or_wire(e,sky,280,4,0,g);
    or_stays(e,sky,254,280,3);
    let track=or_group(e,earth,0,0,0);engine_rotation(e,track,7000,0,4000);
    orrery_moon=or_group(e,track,0,0,0);
    or_part(e,orrery_moon,engine_sphere(e,71,40),engine_pbr(e,0xe8c898,390,400,0,0,0),381,0,0);
    or_wire(e,track,381,4,0,b);
    or_stays(e,track,256,381,3);
    // Swing below the inner rings even at their lowest point. The taller
    // spindle keeps the centre of the planet at 1,342 mm above the desk.
    orrery_ringed=or_arm(e,1220,584,535);
    let saturn=or_group(e,orrery_ringed,1220,758,0);
    engine_rotation(e,saturn,13000,0,-24000);
    orrery_saturn=or_part(e,saturn,engine_sphere(e,228,80),sand,0,0,0);
    or_disc(e,saturn,351,281,9,3,0,b);
    or_wire(e,saturn,268,4,0,g);or_wire(e,saturn,318,4,4,g);
    or_disc(e,saturn,397,368,6,2,0,g);or_wire(e,saturn,418,4,0,b);
    or_stays(e,saturn,222,418,4);
    return 1;
}
// A continuous studio sweep with a tangent transition from polished stone
// to the back wall. The planar reflection is confined to the flat portion.
fn or_sweep(e) {
    let columns=48;let rows=60;let count=columns*rows*6;
    let buf=engine_buffer(count*32);if !buf {return 0;}
    let i=0;
    while i<count {
        let c=i%6;let x=i/6%columns+(c==1 || c==2 || c==5);
        let row=i/6/columns+(c==1 || c==4 || c==5);
        let z=5600-row*370;let y=0;let ny=1000;let nz=0;
        if row>26 {
            let a=render__limit(row-26,0,24)*3750;
            ny=fixed3_cos(a)/1000;nz=fixed3_sin(a)/1000;
            y=1180-1180*ny/1000;z= -4020-1180*nz/1000;
            if row>50 {y=y+(row-50)*600;}
        }
        engine_vertex(buf,i,(x-24)*440,y,z,0,ny,nz,x*1000/columns,row*1000/rows);
        i=i+1;
    }
    let mesh=engine_mesh(e,buf,count);engine_buffer_free(buf,count*32);return mesh;
}
fn or_room(e,stone) {
    let panel=engine_pbr(e,0x152832,140,810,0,0,0);
    let buf=engine_buffer(256*4);if !buf {orrery_error=1;return 0;}
    let j=0;
    while j<256 {
        let blend=render__limit((j-72)*24,0,1024);let p=buf+j*4;
        store8(p,or_mix(255,132,blend));store8(p+1,or_mix(149,255,blend));
        store8(p+2,or_mix(54,225,blend));store8(p+3,255);j=j+1;
    }
    let surface=engine_texture(e,buf,1,256);engine_buffer_free(buf,256*4);
    let desk=engine_maps(e,engine_pbr(e,0x698b9e,650,1000,0,0,stone),0,surface);
    let top=or_part(e,0,or_sweep(e),desk,0,0,0);
    engine_flags(e,top,ENGINE_NO_SHADOW);engine_reflector(e,top,0,470);
    let rib=engine_box(e,140,8000,160);
    let trim=engine_box(e,14,8000,180);
    let i= -5;
    while i<=5 {
        let x=i*1020+240;
        engine_flags(e,or_part(e,0,rib,panel,x,1400,-5020),ENGINE_NO_SHADOW);
        engine_flags(e,or_part(e,0,trim,orrery_bronze,x,1400,-5010),ENGINE_NO_SHADOW);
        i=i+1;
    }
    let star=engine_sphere(e,19,10);let amber=engine_pbr(e,0xffab5b,0,500,0,1430,0);
    i=0;
    while i<76 {
        let x=or_hash(i,91)*9-4608;let y=or_hash(i,62)*4;
        if x< -1470 || x>1470 || y>2850 {
            let s=or_part(e,0,star,amber,x,y,-2950-or_hash(i,5)*2);
            engine_scale(e,s,300+or_hash(i,3)*2);engine_flags(e,s,ENGINE_NO_SHADOW);
            if i%4==0 {engine_tint(e,s,0x66cced);}
        }
        i=i+1;
    }
    return 1;
}
fn orrery_pose(e,t) {
    // Eight-second retrograde cycle. The two stops keep the radial arms
    // on opposite sides of the fixed chapter ring throughout the motion.
    let phase=(t%8000)*45;let swing=fixed3_sin(phase);
    engine_rotation(e,orrery_ringed,0,-22000+13500*fixed3_cos(phase+35000)/1000000,0);
    engine_rotation(e,orrery_blue,0,207000+18000*fixed3_sin(phase-20000)/1000000,0);
    engine_rotation(e,orrery_earth,0,-phase,0);
    engine_rotation(e,orrery_moon,0,30000+phase,0);
    engine_rotation(e,orrery_drive,0,phase,0);
    engine_rotation(e,orrery_sun,0,swing/27,0);
    engine_rotation(e,orrery_meridian,115000,-40000-swing/61,-12000);
    return 1;
}
fn orrery_tour(e,t) {
    let phase=(t%8000)*45;
    let x=350+fixed3_sin(phase)/1300;let z=5520-x*x/11040;
    let y=2370+(1000000-fixed3_cos(phase))/6400;
    return engine_camera(e,x,y,z,0,937,0,3770000,100,25000);
}
// Take over at the current point on the tour, without a change of framing.
fn orrery_inspect(e,t,yaw,pitch,zoom) {
    let phase=(t%8000)*45;let x=350+fixed3_sin(phase)/1300;let z=5520-x*x/11040;
    let y=1433+(1000000-fixed3_cos(phase))/6400;
    let a=fixed3_atan2_mdeg(x,z);let b=fixed3_atan2_mdeg(y,fixed3_root(x*x+z*z));
    let d=fixed3_root(x*x+y*y+z*z);
    return engine_orbit_camera(e,0,937,0,render__limit(a+yaw,-53000,53000),
        render__limit(b+pitch,3000,72000),d,3770*render__limit(zoom,800,2300),100,25000);
}
// Focus on the front of the instrument or the near face of each part.
fn orrery_focus(shot) {
    if shot==1 {return 1740;}
    if shot==2 {return 1650;}
    if shot==3 {return 1810;}
    return 5550;
}
// The SDK tracks each part after resolving its parent chain.
fn orrery_view(e,shot,t,inspect,yaw,pitch,zoom) {
    if !shot {
        if inspect<0 {return orrery_tour(e,t);}
        return orrery_inspect(e,inspect,yaw,pitch,zoom);
    }
    let subject=orrery_earth;let az=-26000;let el=16000;let distance=1920;
    if shot==2 {subject=orrery_drive;az=28000;el=28500;distance=1850;}
    if shot==3 {subject=orrery_saturn;az=31000;el=11500;distance=1960;}
    return engine_track(e,subject,az+yaw,render__limit(el+pitch,0,85000),distance,
                        3750*render__limit(zoom,800,2300),30,25000);
}
// Relight the instrument without changing its meshes or surface maps.
fn or_key_card(e,rgb,range,intensity) {
    return engine_softbox(e,1,1830,2920,-1560,0,960,0,1850,640,16000,rgb,range,intensity);
}
fn or_edge_card(e,rgb,intensity) {
    return engine_softbox(e,3,-1850,260,1510,0,740,0,1290,270,-8000,rgb,2400,intensity);
}
fn orrery_light(e,index) {
    if index==1 {
        return engine_sun(e,700000,350000,-540000,120,560) && engine_sun_colour(e,0xff9a53) &&
            engine_emitter(e,0,0,1220,0,0xff5616,2800,340,750) &&
            or_key_card(e,0xffbd63,3650,240) &&
            engine_emitter(e,2,-3100,2270,-3560,0x6a4fe2,3850,1060,460) &&
            or_edge_card(e,0xff7034,95);
    }
    if index==2 {
        return engine_sun(e,-690000,460000,-350000,155,810) && engine_sun_colour(e,0x84baff) &&
            engine_emitter(e,0,0,1220,0,0xff952d,2050,340,305) &&
            or_key_card(e,0x85eaff,4300,320) &&
            engine_emitter(e,2,-3100,2270,-3560,0x243bff,5200,1060,780) &&
            or_edge_card(e,0x3e9aea,117);
    }
    return engine_sun(e,-480000,740000,510000,230,680) && engine_sun_colour(e,0xffecda) &&
        engine_emitter(e,0,0,1220,0,0xff7528,2080,340,485) &&
        or_key_card(e,0x428cff,3650,125) &&
        engine_emitter(e,2,-3100,2270,-3560,0x2679a2,3850,1060,455) &&
        or_edge_card(e,0xff8849,115);
}
fn orrery_scene(e) {
    orrery_error=0;
    let buf=engine_buffer(512*256*4);if !buf {return 0;}
    let norm=or_finish_map(e,buf,1);let orm=or_finish_map(e,buf,0);
    orrery_brass=engine_brush(e,engine_maps(e,engine_pbr(e,0xcf903c,930,384,100,0,0),norm,orm),-760);
    orrery_gilt=engine_brush(e,engine_maps(e,engine_pbr(e,0xffd686,925,266,145,0,0),norm,orm),-480);
    orrery_bronze=engine_pbr(e,0x895027,900,360,0,0,0);
    orrery_ink=engine_pbr(e,0x10252b,630,265,580,0,0);
    orrery_sapphire=engine_pbr(e,0x079bac,350,195,980,0,0);
    let sun=engine_pbr(e,0xffffff,0,430,675,1550,or_map(e,buf,0,0));
    let ocean=or_enamel(e,buf);
    let sand=engine_pbr(e,0xffffff,140,430,230,0,or_map(e,buf,2,0));
    let marble=or_map(e,buf,3,0);
    engine_buffer_free(buf,512*256*4);
    let stone=engine_pbr(e,0xffffff,120,440,220,0,marble);
    or_room(e,marble);or_base(e,stone);or_celestial(e,sun,ocean,sand);
    orrery_pose(e,0);
    return !orrery_error && norm && orm && engine_studio(e) && orrery_tour(e,0) && orrery_light(e,0) &&
        engine_sun_radius(e,55) && engine_effects(e,ENGINE_OCCLUSION|ENGINE_SHADOW|ENGINE_POST,1536,940);
}
