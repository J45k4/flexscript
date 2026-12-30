// Headless movement from the actual spawn points, through the same
// collision checks and 16 ms substeps used by a running match.
import "../../examples/quay/navigation.flex";
import "../../examples/quay/match.flex";
import "../../examples/quay/objectives.flex";
import "../../examples/quay/yard.flex";
import "../../examples/quay/aim.flex";

// The standalone navigation test does not run a match or pose models.
fn qn_hx(i) {return qn_home_x(i);}
fn qn_hz(i) {return qn_home_z(i);}
fn qn_saved(i) {return 0;}

fn nav_trip(i,x,z,gx,gz,interval) {
    h_assert(q_clear(x,z,350) && q_clear(gx,gz,260),"walkable endpoints");
    let reach=400;if !q_clear(gx,gz,350) {reach=700;}
    q_px=x;q_pz=z;
    let elapsed=0;
    while elapsed<20000 && q_dist(q_px-gx,q_pz-gz)>reach {
        let cell=qb_waypoint(i,q_px,q_pz,gx,gz);
        let tx=gx;let tz=gz;
        if cell>=0 {
            tx=q_cx(cell);tz=q_cz(cell);
            h_assert(cell<1344 && q_clear(tx,tz,350),"walkable waypoint");
        }
        let dx=tx-q_px;let dz=tz-q_pz;
        q_yaw=fixed3_atan2_mdeg(dx,-dz);
        let left=interval;
        while left {
            let dt=en_min(16,left);
            q_walk(dt,0,1,0);elapsed=elapsed+dt;left=left-dt;
            h_assert(q_clear(q_px,q_pz,350),"bot outside cover");
        }
    }
    if q_dist(q_px-gx,q_pz-gz)>reach {
        h_print(1,"Stuck from ");h_print(1,h_int(x));h_print(1,",");h_print(1,h_int(z));
        h_print(1," to ");h_print(1,h_int(gx));h_print(1,",");h_print(1,h_int(gz));
        h_print(1," at ");h_print(1,h_int(q_px));h_print(1,",");h_print(1,h_int(q_pz));
        h_print(1," step ");h_print(1,h_int(interval));h_print(1,"\n");return 0;
    }
    return 1;
}
fn nav_map(small) {
    let e=engine_create(160,90,4096,ENGINE_SOFTWARE);q_small_map=small;q_wall_count=0;
    if small {h_assert(e && quay_aim_map(e),"aim map");}
    else {h_assert(e && quay_yard(e),"yard");}
    q_grid_init();q_px=0;q_pz=8000;q_routes();
    let goal=q_goal;let snapshot=alloc(2*10752);
    en_copy(snapshot,q_grid,10752);en_copy(snapshot+10752,q_queue,10752);
    h_assert((qb_waypoint(1,0,8000,0,-8000)>=0)==small,"Aim starts have cover, yard lane stays clear");
    let i=0;let ok=1;
    while i<6 {
        let sx=0;if i%3==1 {sx= -4200;}if i%3==2 {sx=4200;}
        let sz=17500;if i>=3 {sz= -19000;}
        if small {sz=9000;if i>=3 {sz= -9000;}}
        let k=0;
        while k<5 {
            let gx=0;let gz=0;
            if small {gx=(k-2)*4000;gz= -sz;}
            else if k<3 {gx=qn_site_x(k);gz=qn_site_z(k);}
            else {gx=qn_home_x(k-3);gz=qn_home_z(k-3);}
            let dt=80;
            while dt<=140 {
                if !nav_trip(i%5+1,sx,sz,gx,gz,dt) {ok=0;}
                if !nav_trip(i%5+1,gx,gz,sx,sz,dt) {ok=0;}
                dt=dt+30;
            }
            k=k+1;
        }
        i=i+1;
    }
    if !small {
        // The south face of the orange container ends at z=12420.
        // A courier at z=12680 fits here, a player does not.
        h_assert(q_clear(7300,12680,260) && !q_clear(7300,12680,350),"tight courier target");
        i=80;
        while i<=140 {
            if !nav_trip(2,0,-19000,7300,12680,i) {ok=0;}
            i=i+30;
        }
        i=0;
        while i<2 {
            if !nav_trip(i+1,qn_home_x(i),qn_home_z(i),qn_site_x(0),qn_site_z(0),110) {ok=0;}
            i=i+1;
        }
    }
    h_assert(q_goal==goal && en_equal(snapshot,q_grid,10752) &&
             en_equal(snapshot+10752,q_queue,10752),"escort navigation untouched");
    syscall(11,snapshot,2*10752,0,0,0,0);
    engine_close(e);return ok;
}
fn main() {
    h_assert(q_alloc(),"arena setup");
    let yard=nav_map(0);let aim=nav_map(1);
    h_assert(yard && aim,"all waypoint routes complete");
    h_print(1,"Quay navigation checks passed\n");return 0;
}
