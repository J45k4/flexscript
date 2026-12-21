import "../../libs/physics/fluids/demo.flex";
import "../../scripts/lib/host.flex";

global test_dir=0;
fn test_gas(n) {
    let s=gas_new(n,test_dir);
    if !s {h_die(hsa_error());}
    return s;
}
fn metric(label,v) {h_print(1,h_cat3(label,h_int(v),"\n"));return 0;}
fn ok(rc) {h_assert(!rc,"fluid operation failed");return 0;}
fn cell_index(n,x,y,z) {return x+n*(y+n*z);}
fn check_fields() {
    let n=17;let count=n*n*n;let s=test_gas(n);
    let src=h_take(count*8);let vel=h_take(count*8);
    let dst=h_take(count*8+16)+8;
    store64(dst-8,617);store64(dst+count*8,1923);
    let i=0;
    while i<count {
        let c=gas_cell(i,2*i,3*i,0);
        if i%31==0 {c=gas_cell(0,3200,0,1);}
        store64(src+i*8,c);
        store64(vel+i*8,gas_velocity(i-7300,3*i-452,-i*8));
        i=i+1;
    }
    ok(gas_upload_cells(s,src));ok(gas_upload_velocity(s,vel));
    let first=load64(src);store64(src,gas_cell(0,0,0,4));
    h_assert(gas_upload_cells(s,src),"reserved ghost material");
    store64(src,first);
    ok(gas_download_cells(s,dst));h_assert(h_bytes(src,dst,count*8),"cell indexing");
    ok(gas_download_velocity(s,dst));h_assert(h_bytes(vel,dst,count*8),"velocity indexing");
    h_assert(gas_peak_velocity(s)==(count-1)*8,"partial final speed reduction");
    ok(gas_demo_download(s,dst));
    i=0;
    while i<count {
        let want=i|(gas_min(4096,2*i)<<16);
        if i%31==0 {want=0;}
        h_assert(load64(dst+i*8)==want,"render packing");
        i=i+1;
    }
    h_assert(load64(dst-8)==617 && load64(dst+count*8)==1923,"download overrun");
    let points=h_take(count*8);let results=h_take(count*48);
    i=0;
    while i<count {
        store64(points+8*i,gas_xyz(i%n,(i/n)%n,i/(n*n)));
        i=i+1;
    }
    ok(gas_probe_many(s,points,count,results));
    i=0;
    while i<count {
        h_assert(load64(results+48*i)==load64(src+8*i),"batched probe coordinates");
        let u=i-7300;let v=3*i-452;let w= -8*i;
        let a=0;let b=0;let c=0;
        if i%n {a=u-1;}
        if (i/n)%n {b=v-3*n;}
        if i>=n*n {c=w+8*n*n;}
        let expected=gas_velocity((u+a)>>1,(v+b)>>1,(w+c)>>1);
        h_assert(load64(results+48*i+8)==expected,"centred probe velocity");
        i=i+1;
    }
    // An external writer uses the padded GPU views, then invalidates the
    // reduction cache. The next gather must see both edits at the same cell.
    let at=gas_offset(n,2,3,4);
    store64(results,gas_velocity(98765,-321,9));store64(results+8,gas_cell(41,42,43,0));
    ok(hsa_upload(gas_velocity_gpu(s)+at,results,8));
    ok(hsa_upload(gas_cells_gpu(s)+at,results+8,8));ok(gas_velocity_changed(s));
    h_assert(gas_peak_velocity(s)==98765,"external velocity invalidation");
    store64(points,gas_xyz(2,3,4));ok(gas_probe_many(s,points,1,results));
    h_assert(load64(results)==gas_cell(41,42,43,0),"padded external scalar update");
    store64(points,gas_xyz(n,0,0));h_assert(gas_probe_many(s,points,1,results),"probe bounds");
    h_assert(gas_box(s,0,0,0,2,n+1,2,0,0),"box bounds");
    h_assert(gas_splat(s,0,0,0,0,1,2,3,4,5,6),"zero radius");
    h_assert(gas_solver(s,0,8,4096,0),"invalid step");
    h_assert(gas_step(s,-1),"negative delta");
    ok(gas_close(s));h_assert(hsa_is_open,"gas_close shut down HSA");
    h_print(1,"17^3 field, speed reduction, packed snapshot and 4913 probe records passed\n");
    return 0;
}

// Independent host finite-volume divergence. Blocked faces are already zero.
fn divergence_squared(n,vel) {
    let i=0;let sum=0;
    while i<n*n*n {
        let v=load64(vel+i*8);let d=gas_u(v)+gas_v(v)+gas_w(v);
        if i%n {d=d-gas_u(load64(vel+8*(i-1)));}
        if (i/n)%n {d=d-gas_v(load64(vel+8*(i-n)));}
        if i>=n*n {d=d-gas_w(load64(vel+8*(i-n*n)));}
        sum=sum+d*d;i=i+1;
    }
    return sum;
}
fn kinetic(n,vel) {
    let i=0;let sum=0;
    while i<n*n*n {
        let v=load64(vel+i*8);
        sum=sum+gas_u(v)*gas_u(v)+gas_v(v)*gas_v(v)+gas_w(v)*gas_w(v);
        i=i+1;
    }
    return sum;
}
fn random_face(i) {
    let v=(i*747796405+2891336453)&4294967295;
    return (((v^(v>>16))*277803737)>>16&65535)-32768;
}
fn projection_wall(x,y,z) {return x==9 && y>=3 && y<15 && z>=2 && z<14;}
fn check_projection() {
    let n=19;let count=n*n*n;let s=test_gas(n);
    let v=h_take(count*8);let p=h_take(count*8);
    ok(gas_box(s,9,3,2,10,15,14,gas_cell(0,0,0,1),0));
    // 96 half-sweeps deliberately cross the 64-entry kernarg ring.
    ok(gas_solver(s,20000,48,7000,1));
    let i=0;
    while i<count {
        let x=i%n;let y=(i/n)%n;let z=i/(n*n);
        let a=0;let b=0;let c=0;
        if !projection_wall(x,y,z) {
            if x+1<n && !projection_wall(x+1,y,z) {a=random_face(3*i);}
            if y+1<n && !projection_wall(x,y+1,z) {b=random_face(3*i+1);}
            if z+1<n && !projection_wall(x,y,z+1) {c=random_face(3*i+2);}
        }
        store64(v+8*i,gas_velocity(a,b,c));i=i+1;
    }
    let before=divergence_squared(n,v);let initial=kinetic(n,v);
    ok(gas_upload_velocity(s,v));ok(gas_project(s));
    ok(gas_download_velocity(s,v));ok(gas_download_pressure(s,p));
    let after=divergence_squared(n,v);
    metric("divergence squared before projection = ",before);
    metric("divergence squared after projection  = ",after);
    h_assert(before>0 && after*500<before,"projection residual");
    h_assert(kinetic(n,v)<initial,"projection energy");
    let point=h_take(8);let result=h_take(48);
    store64(point,gas_xyz(9,8,8));ok(gas_probe_many(s,point,1,result));
    let at=cell_index(n,9,8,8)*8;
    let force=load64(p+at-8)-load64(p+at+8);
    h_assert(force!=0 && load64(result+24)==force,"solid pressure reaction");
    h_assert(!load64(result+32) && !load64(result+40),"interior wall reactions");
    i=0;
    while i<count {
        let x=i%n;let y=(i/n)%n;let z=i/(n*n);let q=load64(v+8*i);
        if projection_wall(x,y,z) {h_assert(!q,"inside solid");}
        if x==n-1 || projection_wall(x+1,y,z) {h_assert(!gas_u(q),"closed U");}
        if y==n-1 || projection_wall(x,y+1,z) {h_assert(!gas_v(q),"closed V");}
        if z==n-1 || projection_wall(x,y,z+1) {h_assert(!gas_w(q),"closed W");}
        i=i+1;
    }
    ok(gas_close(s));return 0;
}

fn total(n,field,shift) {
    let sum=0;let i=0;
    while i<n*n*n {
        sum=sum+((load64(field+8*i)>>shift)&65535);i=i+1;
    }
    return sum;
}
fn moment(n,field,stride) {
    let sum=0;let i=0;
    while i<n*n*n {
        sum=sum+gas_smoke(load64(field+i*8))*((i/stride)%n);i=i+1;
    }
    return sum*1000/total(n,field,0);
}
fn check_transport() {
    let n=20;let count=n*n*n;let s=test_gas(n);
    let x=h_take(count*8);let speed=gas_velocity(8192,-4096,6144);
    ok(gas_box(s,0,0,0,n,n,n,0,speed));
    ok(gas_box(s,6,6,6,10,11,9,gas_cell(4096,3000,3500,0),speed));
    ok(gas_download_cells(s,x));
    let mx=moment(n,x,1);let my=moment(n,x,n);let mz=moment(n,x,n*n);
    ok(gas_transport(s,400));ok(gas_download_cells(s,x));
    h_assert(total(n,x,0)==60*4096 && total(n,x,16)==60*3000 && total(n,x,32)==60*3500,"transport conservation");
    let dx=moment(n,x,1)-mx;let dy=moment(n,x,n)-my;let dz=moment(n,x,n*n)-mz;
    metric("advected x displacement, milli-cells = ",dx);
    metric("advected y displacement, milli-cells = ",dy);
    metric("advected z displacement, milli-cells = ",dz);
    h_assert(gas_abs(dx-1000)<15 && gas_abs(dy+500)<15 && gas_abs(dz-750)<15,"advection centroid");
    speed=gas_velocity(16384,0,0);
    ok(gas_box(s,0,0,0,n,n,n,0,speed));
    ok(gas_box(s,8,6,6,10,11,9,gas_cell(2048,3100,1200,0),speed));
    ok(gas_box(s,10,0,0,11,n,n,gas_cell(0,0,0,1),0));
    ok(gas_transport(s,600));ok(gas_download_cells(s,x));
    let j=0;
    while j<count {
        if j%n>=10 {h_assert(!(load64(x+8*j)&0xffffffffffff),"wall leakage");}
        j=j+1;
    }
    h_assert(total(n,x,0)==30*2048 && total(n,x,16)==30*3100,"trapped mass");
    ok(gas_close(s));return 0;
}
fn check_velocity_transport() {
    let n=20;let count=n*n*n;let s=test_gas(n);
    let v=h_take(count*8);let i=0;
    // A linear W shear convects in +X by exactly a quarter of a cell.
    while i<count {
        store64(v+8*i,gas_velocity(8192,0,(i%n)*800-7000));
        i=i+1;
    }
    ok(gas_upload_velocity(s,v));ok(gas_advect_velocity(s,100));ok(gas_download_velocity(s,v));
    let checked=0;i=0;
    while i<count {
        let x=i%n;let y=(i/n)%n;let z=i/(n*n);
        if x>0 && x<n-1 && y>0 && y<n-1 && z>0 && z<n-1 {
            let got=load64(v+8*i);
            h_assert(gas_u(got)==8192 && !gas_v(got) && gas_w(got)==x*800-7200,"linear MAC shear");
            checked=checked+1;
        }
        i=i+1;
    }
    metric("exact trilinear MAC shear samples = ",checked);
    ok(gas_close(s));return 0;
}
fn check_heat() {
    let n=13;let count=n*n*n;let s=test_gas(n);let dst=h_take(count*8);
    let at=cell_index(n,6,6,6)*8;
    ok(gas_combustion(s,700,0,0,0,0,0));ok(gas_solver(s,100000,8,6144,1));
    ok(gas_diffusion(s,4096,4096));
    ok(gas_box(s,6,6,6,7,7,7,gas_cell(0,8192,0,0),0));
    ok(gas_thermal(s,100));ok(gas_download_cells(s,dst));
    h_assert(total(n,dst,16)==8192,"heat conservation");
    h_assert(gas_energy(load64(dst+at))==3278,"discrete heat equation");
    let i=1;
    while i<=n*n {
        h_assert(gas_energy(load64(dst+at-8*i))==819 && gas_energy(load64(dst+at+8*i))==819,"isotropic diffusion");
        i=i*n;
    }
    metric("heat after six-face diffusion = ",total(n,dst,16));
    ok(gas_box(s,0,0,0,n,n,n,0,0));
    ok(gas_box(s,6,6,6,7,7,7,gas_cell(0,4096,0,1),0));
    ok(gas_diffusion(s,4096,8192));ok(gas_thermal(s,50));ok(gas_download_cells(s,dst));
    h_assert(total(n,dst,16)==4096 && gas_energy(load64(dst+at+8))==273,"solid contact conductance");
    h_assert(gas_material(load64(dst+at))==1 && gas_energy(load64(dst+at))==2458,"solid cooling");
    ok(gas_diffusion(s,0,0));
    ok(gas_box(s,6,6,6,7,7,7,gas_cell(1000,2048,4096,0),0));
    ok(gas_box(s,7,6,6,8,7,7,gas_cell(1000,699,4096,0),0));
    ok(gas_combustion(s,700,8192,8192,4096,0,0));
    ok(gas_thermal(s,100));ok(gas_download_cells(s,dst));
    h_assert(load64(dst+at)==gas_cell(1819,3686,3277,0),"combustion stoichiometry");
    h_assert(load64(dst+at+8)==gas_cell(1000,699,4096,0),"cold unburnt fuel");
    ok(gas_combustion(s,700,0,0,0,4096,4096));
    ok(gas_thermal(s,100));ok(gas_download_cells(s,dst));
    h_assert(load64(dst+at)==gas_cell(1637,3317,3277,0),"cooling and smoke decay");
    let wall=gas_cell(0,3584,0,2);
    h_assert(gas_temperature(wall)==3072 && gas_melt_fraction(wall)==2048,"latent fusion");
    h_assert(gas_temperature(gas_cell(0,8100,0,2))==5120,"latent vaporization");
    ok(gas_combustion(s,700,0,0,0,0,0));
    ok(gas_box(s,6,6,6,7,7,7,gas_cell(0,8180,0,2),0));
    ok(gas_splat(s,2048,2048,2048,200,999,32,999,12345,-930,222));
    ok(gas_download_velocity(s,dst));h_assert(!load64(dst+at),"solid impulse rejection");
    ok(gas_thermal(s,1));ok(gas_download_cells(s,dst));
    h_assert(load64(dst+at)==gas_cell(2048,5140,1024,0),"boil-off and latent energy");
    ok(gas_box(s,0,0,0,n,n,n,0,0));
    ok(gas_box(s,6,6,6,7,7,7,gas_cell(0,512,0,0),0));
    ok(gas_solver(s,1000,8,6144,1));ok(gas_diffusion(s,1024,1024));
    ok(gas_thermal(s,64));ok(gas_download_cells(s,dst));
    h_assert(total(n,dst,16)==512 && gas_energy(load64(dst+at))<490,"sub-quantum thermal flow");
    ok(gas_box(s,0,0,0,n,n,n,0,0));
    ok(gas_box(s,6,6,6,7,7,7,gas_cell(0,11,0,0),0));
    ok(gas_solver(s,100000,8,6144,1));ok(gas_diffusion(s,6144,6144));
    ok(gas_thermal(s,1000));ok(gas_download_cells(s,dst));
    h_assert(total(n,dst,16)==11,"rounded six-face outflow overdraw");
    ok(gas_close(s));return 0;
}
fn check_coupled() {
    let n=25;let bytes=n*n*n*8;let s=test_gas(n);
    let cell=h_take(bytes);
    ok(gas_diffusion(s,0,0));ok(gas_combustion(s,4096,0,0,0,0,0));
    ok(gas_forces(s,4096,0,0,0));
    ok(gas_box(s,10,10,10,15,15,15,gas_cell(1024,4096,0,0),0));
    ok(gas_step(s,20));ok(gas_download_velocity(s,cell));
    let rise=gas_v(load64(cell+cell_index(n,12,12,12)*8));
    metric("buoyancy centre velocity Q16 = ",rise);
    h_assert(rise>400 && rise<=1311,"buoyancy sign and scale");
    ok(gas_splat(s,2048,2048,2048,550,0,0,0,175000,-52000,123000));
    let steps=gas_substeps(s);
    ok(gas_step(s,100));
    metric("adaptive substeps over 100 ms = ",gas_substeps(s)-steps);
    h_assert(gas_substeps(s)-steps>5 && gas_time_us(s)==120000,"adaptive CFL and time accounting");
    ok(gas_download_cells(s,cell));
    h_assert(total(n,cell,0)==125*1024 && total(n,cell,16)==125*4096,"closed coupled conservation");
    ok(gas_close(s));return 0;
}
fn check_sparse() {
    let n=35;let bytes=n*n*n*8;
    let a=test_gas(n);let b=test_gas(n);let x=h_take(bytes);let y=h_take(bytes);
    ok(gas_solver(a,20000,8,6400,1));ok(gas_solver(b,20000,8,6400,0));
    let pass=0;
    while pass<2 {
        let s=a;if pass {s=b;}
        ok(gas_splat(s,1810,1230,1700,320,4800,3900,2500,8300,16600,-5000));
        ok(gas_box(s,24,17,14,25,19,17,gas_cell(0,3800,0,1),0));
        ok(gas_step(s,140));
        pass=pass+1;
    }
    let active=gas_active_tiles(a);
    metric("active tiles including halo = ",active);metric("total tiles = ",gas_tile_count(a));
    h_assert(active>0 && active<gas_tile_count(a)/2,"brick culling");
    ok(gas_download_cells(a,x));ok(gas_download_cells(b,y));
    h_assert(h_bytes(x,y,bytes),"sparse scalars differ from dense");
    ok(gas_download_velocity(a,x));ok(gas_download_velocity(b,y));
    h_assert(h_bytes(x,y,bytes),"sparse velocity differs from dense");
    // Clear one buffer, alternate passes and confirm no stale tile reappears.
    ok(gas_box(a,0,0,0,n,n,n,0,0));
    ok(gas_thermal(a,60));ok(gas_download_cells(a,x));
    h_assert(!total(n,x,0) && !total(n,x,16) && !total(n,x,32),"stale sparse brick");
    h_assert(!gas_active_tiles(a),"dormant cleared domain");
    ok(gas_close(a));ok(gas_close(b));return 0;
}
fn check_quanta() {
    let n=10;let s=test_gas(n);let dst=h_take(n*n*n*8);
    let speed=gas_velocity(4096,0,0);
    ok(gas_box(s,0,0,0,n,n,n,0,speed));
    ok(gas_box(s,2,4,4,3,5,5,gas_cell(1,1,1,0),speed));
    let i=0;
    while i<32 {ok(gas_transport(s,100));i=i+1;}
    ok(gas_download_cells(s,dst));
    h_assert(total(n,dst,0)==1 && moment(n,dst,1)>=3000,"single-count tracer advection");
    ok(gas_solver(s,100000,8,6144,1));ok(gas_diffusion(s,0,0));
    ok(gas_combustion(s,0,4096,0,0,4096,4096));ok(gas_thermal(s,2400));
    ok(gas_download_cells(s,dst));
    h_assert(!total(n,dst,0) && !total(n,dst,16) && !total(n,dst,32),"single-count reaction and decay");
    // Discontinuous opposing velocities exercise simultaneous outflows.
    let v=h_take(n*n*n*8);i=0;
    while i<n*n*n {
        let q=1+(i%9);
        store64(dst+8*i,gas_cell(q,2*q,3*q,0));
        store64(v+8*i,gas_velocity(random_face(3*i),random_face(3*i+1),random_face(3*i+2)));
        i=i+1;
    }
    let mass=total(n,dst,0);
    ok(gas_upload_cells(s,dst));ok(gas_upload_velocity(s,v));ok(gas_transport(s,750));
    ok(gas_download_cells(s,dst));
    h_assert(total(n,dst,0)==mass && total(n,dst,16)==2*mass && total(n,dst,32)==3*mass,"two-outflow conservation");
    ok(gas_close(s));return 0;
}
fn check_vent() {
    let n=20;let s=test_gas(n);let dst=h_take(n*n*n*8);
    let flow=gas_velocity(0,8192,0);
    ok(gas_box(s,0,0,0,n,n,n,0,flow));
    ok(gas_box(s,8,n-1,8,9,n,9,gas_cell(4096,0,0,0),flow));
    ok(gas_transport(s,100));ok(gas_download_cells(s,dst));
    h_assert(total(n,dst,0)==4096,"closed top flux");
    ok(gas_vent(s,1));ok(gas_transport(s,100));ok(gas_download_cells(s,dst));
    h_assert(total(n,dst,0)==3072,"vent flux");
    ok(gas_close(s));return 0;
}
fn check_demo() {
    let n=32;let count=n*n*n;
    let s=gas_demo_new(n,test_dir);h_assert(s,"demo startup");
    let dst=h_take(count*8);let packed=h_take(count*8);
    let t=0;let start=0;let previous=0;
    while t<=3000 {
        if t {
            let frame=0;
            while frame<30 {ok(gas_demo_step(s,50));frame=frame+1;}
        }
        ok(gas_demo_step(s,0));ok(gas_demo_download(s,dst));
        let snapshot=gas_snapshot_gpu(s);h_assert(snapshot,"GPU volume bridge");
        ok(hsa_download(packed,snapshot,count*8));
        h_assert(h_bytes(dst,packed,count*8),"GPU and host snapshot agreement");
        let i=0;let mass=0;let y=0;let x=0;let z=0;let hot=0;let cool=0;let active=0;let top=0;
        while i<count {
            let q=load64(dst+i*8);let d=gas_smoke(q);let heat=gas_energy(q);
            h_assert((q>>32)==0 && heat<=4096,"snapshot bit bounds");
            let row=(i/n)%n;
            mass=mass+d;y=y+d*(2*row+1);x=x+d*(2*(i%n)+1);z=z+d*(2*(i/(n*n))+1);
            if heat>3100 {hot=hot+1;}
            if d>124 {
                active=active+1;top=gas_max(top,row);
                if heat<700 {cool=cool+1;}
            }
            i=i+1;
        }
        h_assert(mass && hot>30,"sustained combustion");
        let cy=y*1000/(mass*2*n);
        h_assert(cy>previous+40,"rising smoke centroid");
        h_assert(gas_abs(x*1000/(mass*2*n)-500)<60 && gas_abs(z*1000/(mass*2*n)-500)<60,"plume centering");
        h_assert(gas_time_us(s)==t*1000,"plume simulation clock");
        if !t {start=active;}
        if t==3000 {
            h_assert(active>start*4 && cool>600 && top>=24,"plume expansion and cooling");
            metric("smoke voxels over threshold at 3 s = ",active);
            metric("cool smoke voxels at 3 s = ",cool);
        }
        metric(h_cat3("plume centroid per mille at ",h_int(t)," ms = "),cy);
        previous=cy;t=t+1500;
    }
    ok(gas_demo_close(s));h_assert(hsa_is_open,"demo closed caller HSA session");
    return 0;
}
fn main(argc,argv) {
    h_assert(argc==2,"pass a kernel directory ending in /");test_dir=load64(argv+8);
    h_assert(!gas_new(8,test_dir),"caller must open HSA");
    if !hsa_open() {h_die(hsa_error());}
    h_print(1,h_cat3("HSA ",hsa_device_name(),"\n"));
    h_assert(h_equal(hsa_device_name(),"gfx1201"),"requires gfx1201");
    h_assert(!gas_new(0,test_dir) && !gas_new(257,test_dir),"grid bounds");
    h_assert(!gas_new(8,"/missing-fluid-kernels/"),"kernel loading");
    check_fields();check_projection();check_transport();
    check_velocity_transport();check_heat();check_coupled();check_sparse();
    check_quanta();check_vent();check_demo();
    hsa_close();h_print(1,"Fluid GPU checks passed\n");return 0;
}
