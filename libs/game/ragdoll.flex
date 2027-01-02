import "controller.flex";
import "physics.flex";
import "../math/fixed3.flex";

// A Y-up humanoid, advanced at a fixed tick. Each world owns its scratch,
// including the nearby box list. It borrows a live game_solids set.
// Body layout in bytes, all signed words:
//   0 current, 264 previous, 528 yaw, 536 launch height, 544 age, 552 scale,
//   560 six limb dimensions, 608 local rest pose. This prefix has no pointers.
//   872 launch spin scale, 880 character, 888/896 velocity addresses,
//   904 private character and 960/968 private velocity words for standalone bodies.
fn game_ragdoll_pose_bytes() {return 264;}
// Current + previous, yaw and initial hip height, excluding the clock and rig.
fn game_ragdoll_motion_bytes() {return 544;}
fn game_ragdoll_state_bytes() {return 880;}
fn game_ragdoll_previous(r) {return r+264;}
fn game_ragdoll_yaw(r) {return load64(r+528);}
fn game_ragdoll_age(r) {return load64(r+544);}
fn game_ragdoll_scale(r) {return load64(r+552);}
fn game_ragdoll_rest(r) {return r+608;}
fn game_ragdoll_character(r) {if !r {return 0;}return load64(r+880);}
fn game_ragdoll_joint(pose,index) {
    if !pose || index<0 || index>=11 {return 0;}
    return pose+index*24;
}
// Named joints also work on rest, previous and interpolated poses.
// Each side (-1 left, +1 right) stores elbow, hand, knee and foot.
fn game_ragdoll_chest(pose) {return pose+24;}
fn game_ragdoll_head(pose) {return pose+48;}
fn game_ragdoll_elbow(pose,side) {return pose+72+(side+1)*48;}
fn game_ragdoll_hand(pose,side) {return game_ragdoll_elbow(pose,side)+24;}
fn game_ragdoll_knee(pose,side) {return game_ragdoll_elbow(pose,side)+48;}
fn game_ragdoll_foot(pose,side) {return game_ragdoll_knee(pose,side)+24;}

// Fixed slots, then one reusable physics arena per world. Poses are the
// canonical state: we reconstruct each solve from the two integer samples.
// Interleaving other falls cannot change a body's warm starts or LAN hash.
// Scratch: axes +40, socket +112, target +136, arena +400, props +408,
// local origin +416, endpoint velocities +440, endpoints +704 and +728,
// nearby box count +752 and box pointers +760.
fn game_ragdolls(count,solids) {return game_ragdolls_with_props(count,solids,0);}
fn game_ragdolls_with_props(count,solids,props) {
    if props<0 || props>1024 {return 0;}
    if count<1 || count>4096 || !solids {return 0;}
    let capacity=load64(solids+8);
    if capacity<1 || capacity>65536 {return 0;}
    let header=760+capacity*8;
    // Every link has one sphere. Each sphere can touch each box at
    // most once. Only the space for nearby boxes is initialized per step.
    let boxes=capacity+props;
    let w=alloc(header+count*976+16+props*32+ph_world_bytes_raw(12+props,10+boxes,10*boxes,10));
    store64(w,count);store64(w+8,solids);store64(w+16,12);store64(w+24,1000000000);
    let bodies=w+header;store64(w+32,bodies);
    let list=bodies+count*976;store64(list,0);store64(list+8,props);
    store64(w+400,list+16+props*32);store64(w+408,list);
    let i=0;
    while i<count {store64(bodies+i*976+880,0);i=i+1;}
    return w;
}
fn game_ragdoll(w,id) {
    if !w || id<0 || id>=load64(w) {return 0;}
    return load64(w+32)+id*976;
}
// Queue a movable box for the next step only. Its character and velocity
// words are borrowed until that step returns. Do not stage held objects.
fn game_ragdoll_prop(w,p,vx,vz,kg) {
    if !w || !p || !vx || !vz || kg<1 || kg>1000000 || load64(p+24)<1 || load64(p+32)<1 {return 0;}
    let list=load64(w+408);let count=load64(list);
    if count>=load64(list+8) {return 0;}
    let q=list+16+count*32;
    store64(q,p);store64(q+8,vx);store64(q+16,vz);store64(q+24,kg);
    store64(list,count+1);return 1;
}
fn game_ragdoll_clear_props(w) {
    if !w {return 0;}
    store64(load64(w+408),0);return 1;
}
fn game_ragdoll_limits(w,gravity,ceiling) {
    if !w || gravity<1 || gravity>1000 || ceiling< -1000000000 || ceiling>1000000000 {return 0;}
    store64(w+16,gravity);store64(w+24,ceiling);return 1;
}
fn game_ragdoll_release(r) {
    if !game_ragdoll_character(r) {return 0;}
    store64(r+880,0);return 1;
}
fn game_ragdoll_face(r,yaw) {
    if !game_ragdoll_character(r) {return 0;}
    store64(r+528,yaw%360000);return 1;
}
fn game_ragdoll_limbs(r,shoulder,upper,forearm,hip,thigh,shank) {
    if !game_ragdoll_character(r) || shoulder<1 || shoulder>500 || hip<1 || hip>500 ||
       upper<1 || upper>1000 || forearm<1 || forearm>1000 ||
       thigh<1 || thigh>1000 || shank<1 || shank>1000 {return 0;}
    game_vector(r+560,shoulder,upper,forearm);game_vector(r+584,hip,thigh,shank);
    return 1;
}
fn game_rag__blend(a,b,t) {return a+(b-a)*t/1000;}
fn game_ragdoll_mix(v,goal,t) {
    game_vector(v,game_rag__blend(game_x(v),game_x(goal),t),game_rag__blend(game_y(v),game_y(goal),t),
        game_rag__blend(game_z(v),game_z(goal),t));
}
fn game_ragdoll_sample(out,r,t) {
    if !out || !game_ragdoll_character(r) || t<0 || t>1000 {return 0;}
    let i=0;
    while i<264 {
        store64(out+i,game_rag__blend(load64(r+264+i),load64(r+i),t));i=i+8;
    }
    return out;
}
// Rotate the rest frame from vertical onto the spine by the shortest arc.
// The same right axis locates the shoulders in the solver and on the mesh.
fn game_ragdoll_frame(axes,yaw,hip,chest) {
    let up=axes+24;
    game_vector(up,(game_x(chest)-game_x(hip))*1000,(game_y(chest)-game_y(hip))*1000,
        (game_z(chest)-game_z(hip))*1000);
    if !fixed3_normalize(up) {game_vector(up,0,1000000,0);}
    let sn=fixed3_sin(yaw);let cs=fixed3_cos(yaw);
    let dot=(cs*game_x(up)+sn*game_z(up))/1000000;
    let d=game_max(1,1000000+game_y(up));
    game_vector(axes,cs-dot*game_x(up)/d,-dot,sn-dot*game_z(up)/d);
    fixed3_cross(axes+48,axes,up);
}
fn game_ragdoll_offset(out,from,axis,offset) {
    return game_vector(out,game_x(from)+game_x(axis)*offset/1000000,
        game_y(from)+game_y(axis)*offset/1000000,game_z(from)+game_z(axis)*offset/1000000);
}
// The rest pose is in model millimetres, relative to the feet at scale 1000.
// Change it independently of the world-space pose captured at impact.
fn game_rag__goal(out,r) {
    let p=game_ragdoll_character(r);let size=game_ragdoll_scale(r);
    let yaw=game_ragdoll_yaw(r);let sn=fixed3_sin(yaw);let cs=fixed3_cos(yaw);
    let i=0;
    while i<264 {
        let v=game_ragdoll_rest(r)+i;
        let x=game_x(v);let y=game_y(v);let z=game_z(v);
        game_vector(out+i,game_x(p)+(cs*x-sn*z)*size/1000000000,game_y(p)+y*size/1000,
            game_z(p)+(sn*x+cs*z)*size/1000000000);
        i=i+24;
    }
}
fn game_rag__remember(r) {
    let i=0;
    while i<264 {store64(r+264+i,load64(r+i));i=i+8;}
}
fn game_ragdoll_pose(r) {
    if !game_ragdoll_character(r) {return 0;}
    game_rag__goal(r,r);game_rag__remember(r);
    store64(r+536,game_y(r)-game_y(game_ragdoll_character(r)));
    store64(r+544,-1);return 1;
}
// Borrow an existing character and its two horizontal velocity words.
// Vertical speed and grounded state stay on the character throughout a fall.
fn game_ragdoll_attach(r,p,vx,vz,yaw,size) {
    if !r || !p || !vx || !vz || size<100 || size>4000 || load64(p+24)<1 || load64(p+32)<1 {return 0;}
    store64(r+872,1000);store64(r+880,p);store64(r+888,vx);store64(r+896,vz);
    game_ragdoll_face(r,yaw);store64(r+552,size);
    game_ragdoll_limbs(r,225,325,315,95,432,382);
    let rest=game_ragdoll_rest(r);
    game_vector(rest,0,900,0);game_vector(rest+24,0,1397,0);game_vector(rest+48,0,1638,-24);
    let s= -1;
    while s<=1 {
        let arm=game_ragdoll_elbow(rest,s);let leg=game_ragdoll_knee(rest,s);
        game_vector(arm,s*354,1130,-35);game_vector(arm+24,s*391,972+s*85,-285);
        game_vector(leg,s*124,462,-64);game_vector(leg+24,s*149,94,0);
        s=s+2;
    }
    return game_ragdoll_pose(r);
}
fn game_ragdoll_spawn(r,x,y,z,yaw,size) {
    if !r || size<100 || size>4000 {return 0;}
    let p=game_place(r+904,x,y,z);
    store64(p+24,320*size/1000);store64(p+32,1800*size/1000);
    store64(r+960,0);store64(r+968,0);
    return game_ragdoll_attach(r,p,r+960,r+968,yaw,size);
}
// Re-launching preserves the current shape, including a custom initial pose.
fn game_ragdoll_launch(r,vx,vy,vz) {return game_ragdoll_launch_spin(r,vx,vy,vz,1000);}
// Scale differential velocity independently of the pelvis throw. This lets
// a slow, heavy rig rotate on impact while travelling a shorter distance.
fn game_ragdoll_launch_spin(r,vx,vy,vz,spin) {
    if spin<0 || spin>3000 {return 0;}
    let p=game_ragdoll_character(r);
    if !p || vx< -10000 || vx>10000 || vy< -10000 || vy>10000 || vz< -10000 || vz>10000 {return 0;}
    store64(r+536,game_y(r)-game_y(p));store64(r+544,0);store64(r+872,spin);
    game_rag__remember(r);
    store64(load64(r+888),vx);store64(load64(r+896),vz);store64(p+40,vy);store64(p+48,0);
    return 1;
}

// Rebuild the broad phase every tick so edits to the solid set are visible
// immediately. The radius covers the longest allowed chain at this scale.
fn game_rag__nearby(w,p,size) {
    let solids=load64(w+8);let walls=w+752;
    let reach=size*32/10;let i=0;let count=0;
    while i<load64(solids) {
        let b=solids+16+i*48;
        if game_overlap(game_x(p)-reach,game_x(p)+reach,b,0) &&
            game_overlap(game_z(p)-reach,game_z(p)+reach,b,16) &&
            game_overlap(game_y(p)-reach,game_y(p)+reach+size,b,8) {
            store64(walls+8+count*8,b);count=count+1;
        }
        i=i+1;
    }
    store64(walls,count);return walls;
}
// One body per link. The hip follows the swept controller. The solver
// advances all ten dynamic links, including gravity and contact impulses.
fn game_rag__parent(index) {
    if index==1 {return 0;}
    if index==2 {return 1;}
    let limb=(index-3)%4;
    if limb==0 {return 1;}
    if limb==2 {return 0;}
    return index-1;
}
fn game_rag__socket(w,r,index,size) {
    let source=r+24*game_rag__parent(index);
    if index<3 || !(index%2) {return source;}
    let s= -1;if index>=7 {s=1;}
    let width=load64(r+560);if (index-3)%4==2 {width=load64(r+584);}
    return game_ragdoll_offset(w+112,source,w+40,width*s*size/1000);
}
fn game_rag__length(r,index,size) {
    let length=497;
    if index==2 {length=244;}
    if index>=3 {
        let limb=(index-3)%4;
        if limb>=2 {limb=limb+1;}
        length=load64(r+568+limb*8);
    }
    return game_max(1,length*size/1000);
}
fn game_rag__radius(index,size) {
    let radius=85;
    if index==1 {radius=204;}
    else if index==2 {radius=182;}
    else if !(index%2) {radius=93;}
    return radius*size/1000;
}
fn game_rag__mass(index) {
    if index==1 {return 24;}
    if index==2 {return 5;}
    let limb=(index-3)%4;
    if limb==0 {return 3;}
    if limb==1 {return 2;}
    if limb==2 {return 8;}
    return 4;
}
// The first tick distributes the spell impulse across the torso and
// extremities. Later ticks reconstruct velocities, with light air drag.
fn game_rag__velocities(w,r,p,hip,launch,visual) {
    if !visual {game_ph_velocity(w+440,game_x(p)-game_x(r),hip-game_y(r),game_z(p)-game_z(r));}
    let cs=0;let sn=0;
    if launch {cs=fixed3_cos(game_ragdoll_yaw(r));sn=fixed3_sin(game_ragdoll_yaw(r));}
    let i=24;
    while i<264 {
        let v=r+i;let last=v+264;
        let vx=(game_x(v)-game_x(last))*960/1000;
        let vy=game_y(v)-game_y(last);
        // Damp vertical motion relative to the hip. The last two samples
        // give a mean speed. Advance by half a substep to recover end speed.
        vy=vy-(vy-game_y(r)+game_y(r+264))/25-load64(w+16)/4;
        let vz=(game_z(v)-game_z(last))*960/1000;
        if launch {
            let push=1800;let lift=0;let split=0;
            if i>=72 {
                let s= -1;if i>=168 {s=1;}
                let limb=(i-72)%96;
                push=900;lift=10+s*34;split=s*79;
                if limb>=48 {push=740;lift=-10+s*22;split=s*19;}
                if limb%48 {push=push-125;lift=lift+15;split=split*3/2;}
            }
            push=1000+(push-1000)*load64(r+872)/1000;
            vx=load64(load64(r+888))*push/1000+cs*split/1000000;
            vz=load64(load64(r+896))*push/1000+sn*split/1000000;
            vy=load64(p+40)+lift;
        }
        if visual {
            // Keep the displacement in mm/tick. After the launch tick the
            // reconstructed vertical velocity already includes 1/4 g.
            let g=load64(w+16);
            if !launch {g=g-g/4;}
            game_vector(w+440+i,vx,vy-g,vz);
        }else {game_ph_velocity(w+440+i,vx,vy,vz);}
        i=i+24;
    }
}
// A purely visual body needs the static collision queries but does not
// transfer forces. Build just those shapes in the same local coordinates.
fn game_rag__scenery(w,r) {
    let world=load64(w+400);let walls=load64(w+752);
    ph_world_init_raw(world,1,game_max(1,walls),1,0);
    let fixed=ph_body_add_raw(world,0,0,0,0,0,0,0,0);
    ph_cache_body(ph_body(world,fixed));
    game_vector(w+416,game_x(r),game_y(r),game_z(r));
    let i=0;
    while i<walls {
        if game_ph_box(world,fixed,load64(w+760+i*8),w+416)<0 {return 0;}
        ph_cache_shape(world,ph_shape(world,i));
        i=i+1;
    }
    return 1;
}
fn game_rag__simulate(w,r,size,links) {
    let world=load64(w+400);let walls=load64(w+752);
    let list=load64(w+408);let props=load64(list);game_ragdoll_clear_props(w);
    let boxes=walls+props;
    ph_world_init_raw(world,12+props,10+boxes,game_max(1,10*boxes),10);
    // Two 120 Hz substeps per game tick, friction 0.65.
    ph_settings_raw(world,0x3c088889,5,0x3f266666,0);
    game_ph_gravity(world,load64(w+16));
    let base=ph_body_add_raw(world,2,0,0,0,0,0,0,0);
    ph_vcopy(ph_body(world,base)+64,w+440);
    game_vector(w+416,game_x(r),game_y(r),game_z(r));
    game_ragdoll_frame(w+40,game_ragdoll_yaw(r),r,r+24);
    let i=1;
    while i<11 {
        let socket=game_rag__socket(w,r,i,size);
        let point=r+i*24;let parent=game_rag__parent(i);
        let a=game_ph_point(w+704,socket,w+416);
        let b=game_ph_point(w+728,point,w+416);
        let length=game_rag__length(r,i,size);let radius=game_rag__radius(i,size);
        let mass=gpu_f32_from_i64(game_rag__mass(i));
        if links {
            let link=links+(i-1)*24;
            length=game_x(link);radius=game_y(link);
            mass=ph_div(gpu_f32_from_i64(game_z(link)),gpu_f32_from_i64(1000));
        }
        // A custom pose may place the tip exactly at its socket.
        if game_x(point)==game_x(socket) && game_y(point)==game_y(socket) && game_z(point)==game_z(socket) {
            store64(b+16,ph_add(load64(a+16),game_ph_metres(length)));
        }
        let id=ph_link_add_raw(world,parent,a,b,game_ph_metres(radius),mass);
        if id!=i {return 0;}
        ph_link_velocity_raw(world,id,a,b,w+440+parent*24,w+440+i*24);
        // Elbows flex toward the front, knees toward the back. The
        // head can nod up to 45 degrees either way relative to the spine.
        if !(i%2) {
            let sign=1;
            if i==6 || i==10 {sign= -1;}
            let axis=ph_vset(w+704,gpu_f32_from_i64(game_x(w+40)*sign),
                gpu_f32_from_i64(-game_z(w+40)*sign),gpu_f32_from_i64(game_y(w+40)*sign));
            let lo=0;let hi=0x4019999a;
            if i==2 {lo=0xbf490fdb;hi=0x3f490fdb;}
            if !ph_link_hinge_raw(world,i-1,axis,lo,hi) {return 0;}
            ph_joint_set_motor_raw(world,i-1,0,0,0,0,0,0x3f000000);
        }
        ph_body_set_filter_raw(world,id,1,2);
        i=i+1;
    }
    let fixed=ph_body_add_raw(world,0,0,0,0,0,0,0,0);
    ph_body_set_filter_raw(world,fixed,2,1);
    i=0;
    while i<walls {
        if game_ph_box(world,fixed,load64(w+760+i*8),w+416)<0 {return 0;}
        i=i+1;
    }
    // The filter allows link-box contacts only. Props retain their own
    // world sweeps and cannot push one another a second time here.
    i=0;
    while i<props {
        let q=list+16+32*i;
        let id=game_ph_dynamic_box(world,w+416,load64(q),load64(q+8),load64(q+16),load64(q+24));
        if id<0 {return 0;}
        ph_body_set_filter_raw(world,id,2,1);
        i=i+1;
    }
    if !ph_advance(world,2) {return 0;}
    i=0;
    while i<props {
        let q=list+16+32*i;
        game_ph_return_velocity(world,12+i,load64(q),load64(q+8),load64(q+16));
        i=i+1;
    }
    return 1;
}
// A final mesh-space contact can arise from rounding, recovery or a fast
// tip crossing a thin wall. Reuse the solver's box/sphere distance query.
fn game_rag__collide(v,radius,w,first) {
    let world=load64(w+400);let t=ph_scratch(world);
    let i=0;
    while i<load64(w+752) {
        let b=load64(w+760+i*8);
        let old=v+264;
        if game_overlap(game_min(game_x(v),game_x(old))-radius,game_max(game_x(v),game_x(old))+radius,b,0) &&
            game_overlap(game_min(game_y(v),game_y(old))-radius,game_max(game_y(v),game_y(old))+radius,b,8) &&
            game_overlap(game_min(game_z(v),game_z(old))-radius,game_max(game_z(v),game_z(old))+radius,b,16) &&
            ph_box_sphere_path(ph_shape(world,first+i),game_ph_point(w+704,old,w+416),
                game_ph_point(w+728,v,w+416),game_ph_metres(radius),t) {
            ph_scale(t,t,load64(t+96));
            game_vector(v,game_x(v)+game_ph_mm(load64(t)),game_y(v)+game_ph_mm(load64(t+16)),
                game_z(v)-game_ph_mm(load64(t+8)));
        }
        i=i+1;
    }
}
// A joint squeezed straight into a wall has no tangential velocity left
// to rotate the bone. Recover its reach in the contact plane, then check
// the adjusted point against the other faces at a corner.
fn game_rag__tip(a,b,length,radius,w,first) {
    let x=game_x(b);let y=game_y(b);let z=game_z(b);
    game_rag__collide(b,radius,w,first);
    let dx=game_abs(game_x(b)-x);let dy=game_abs(game_y(b)-y);let dz=game_abs(game_z(b)-z);
    if !(dx || dy || dz) {return 0;}
    let axis=0;
    if dy>dx {axis=8;}
    if dz>game_max(dx,dy) {axis=16;}
    let i=(axis+8)%24;let j=(axis+16)%24;
    let along=load64(b+axis)-load64(a+axis);
    let u=load64(b+i)-load64(a+i);let v=load64(b+j)-load64(a+j);
    let want=fixed3_root(length*length-along*along);let have=fixed3_root((u*u+v*v)*1000000);
    if !want || game_abs(want-have/1000)<2 {return 0;}
    if have<24000 {
        u=1;v=0;have=1000;
        if j==8 {u=0;v=1;}
    }
    store64(b+i,load64(a+i)+u*want*1000/have);
    store64(b+j,load64(a+j)+v*want*1000/have);
    game_rag__collide(b,radius,w,first);
    // Two perpendicular walls can remove both horizontal degrees of
    // freedom. Fold upward in the remaining space rather than shorten
    // the spine against the ground.
    dx=game_x(b)-game_x(a);dy=game_y(b)-game_y(a);dz=game_z(b)-game_z(a);
    if dx*dx+dy*dy+dz*dz<(length-3)*(length-3) {
        store64(b+8,game_y(a)+fixed3_root(length*length-dx*dx-dz*dz));
        game_rag__collide(b,radius,w,first);
    }
}
fn game_rag__plane(v,socket,axis,side,limit) {
    let d=((game_x(v)-game_x(socket))*game_x(axis)+(game_y(v)-game_y(socket))*game_y(axis)
        +(game_z(v)-game_z(socket))*game_z(axis))*side/1000000;
    if d<limit {game_ragdoll_offset(v,v,axis,side*(limit-d));}
}
// Forward kinematics on the solved orientations removes small joint drift.
// Enforce the rig's anatomical envelope and blend back to its animated pose.
fn game_rag__pose_links(w,r,size,recover,visual,links) {
    let world=load64(w+400);let axes=w+40;let axis=w+704;
    let first=10;if visual {first=0;}
    let i=1;
    while i<11 {
        let v=r+24*i;let a=game_rag__socket(w,r,i,size);
        let length=game_rag__length(r,i,size);let radius=game_rag__radius(i,size);
        if links {length=game_x(links+(i-1)*24);radius=game_y(links+(i-1)*24);}
        if visual {
            // Predict the free endpoint from the last two samples. The
            // same bone lengths, anatomical planes and wall sweeps apply.
            let speed=w+440+i*24;
            game_vector(v,game_x(v)+game_x(speed),game_y(v)+game_y(speed),game_z(v)+game_z(speed));
        }else {
            let b=ph_body(world,i);
            ph_qmatrix(b+256,b+32);
            ph_scale(axis,b+304,0x49742400);
            game_vector(axis,game_ph_round(load64(axis)),game_ph_round(load64(axis+16)),-game_ph_round(load64(axis+8)));
            game_ragdoll_offset(v,a,axis,length);
        }
        if recover {game_ragdoll_mix(v,w+136+24*i,recover);}
        if i==1 {store64(v+8,game_max(game_y(v),game_y(r)-size/11));}
        else if i==2 {
            game_ragdoll_offset(axis,a,axes+24,length);
            game_ragdoll_mix(v,axis,340);
        }else {
            let side= -1;if i>=7 {side=1;}
            let base=a;
            if !(i%2) {base=game_rag__socket(w,r,i-1,size);}
            game_rag__plane(v,base,axes,side,-size/28);
            if (i-3)%4>=2 {game_rag__plane(v,base,axes+24,-1,0);}
        }
        game_vector(axis,(game_x(v)-game_x(a))*1000,(game_y(v)-game_y(a))*1000,(game_z(v)-game_z(a))*1000);
        if !fixed3_normalize(axis) {game_vector(axis,0,1000000,0);}
        game_ragdoll_offset(v,a,axis,length);
        game_rag__tip(a,v,length,radius,w,first);
        if i==1 {game_ragdoll_frame(axes,game_ragdoll_yaw(r),r,v);}
        i=i+1;
    }
}
// A conservative hit volume in game_solid order, separate from the sweep.
fn game_ragdoll_bounds(box,r) {
    if !box || !game_ragdoll_character(r) {return 0;}
    let size=game_ragdoll_scale(r);let a=0;
    while a<24 {
        let lo=load64(r+a)-size/4;let hi=load64(r+a)+size/4;
        let i=24;
        while i<264 {
            let pad=size/9;if i<=48 {pad=size/4;}
            let n=load64(r+i+a);
            lo=game_min(lo,n-pad);hi=game_max(hi,n+pad);
            i=i+24;
        }
        store64(box+a,lo);store64(box+24+a,hi);
        a=a+8;
    }
    return box;
}
// Sweep the full character first, reserving room to get back up. The
// pelvis settles toward the floor over 13 ticks. The caller chooses when
// and how strongly to blend the body toward its rest pose (0..1000).
fn game_ragdoll_step(w,id,recover) {return game_rag__step(w,id,recover,0,0);}
// Fixed-step, one-way contact for cosmetic falls. Uses the same rig and
// sampling API. No motors, recovery or interaction with queued props.
fn game_ragdoll_step_visual(w,id) {return game_rag__step(w,id,0,1,0);}
// Optional measured rig. Ten (length mm, contact radius mm, mass g)
// vectors in joint order, excluding the pelvis. Borrowed for this tick.
// Check the reach assumed by the broad phase and conservative hit box.
fn game_ragdoll_step_fitted(w,id,recover,visual,links) {
    let r=game_ragdoll(w,id);
    if !game_ragdoll_character(r) || !links || (visual!=0 && visual!=1) || (visual && recover) {return 0;}
    let size=game_ragdoll_scale(r);let i=0;
    while i<10 {
        let v=links+24*i;let radius=size/9;if i<2 {radius=size/4;}
        if game_x(v)<1 || game_x(v)>size || game_y(v)<1 || game_y(v)>radius ||
           game_z(v)<1 || game_z(v)>1000000 {return 0;}
        i=i+1;
    }
    // A fully extended arm can reach the sum of the torso, shoulder
    // offset, upper arm and forearm. Keep even custom fits inside the
    // contact search performed by game_rag__nearby before advancing time.
    i=0;
    while i<2 {
        let arm=links+48+i*96;
        if game_x(links)+load64(r+560)*size/1000+game_x(arm)+game_x(arm+24)+game_y(arm+24)>size*32/10 {return 0;}
        i=i+1;
    }
    return game_rag__step(w,id,recover,visual,links);
}
fn game_rag__step(w,id,recover,visual,links) {
    let r=game_ragdoll(w,id);let p=game_ragdoll_character(r);
    if !p || game_ragdoll_age(r)<0 || recover<0 || recover>1000 {return 0;}
    let solids=load64(w+8);let size=game_ragdoll_scale(r);let goal=w+136;
    let age=game_ragdoll_age(r)+1;
    let x=game_x(p);let y=game_y(p);let z=game_z(p);let grounded=game_grounded(p);
    let vx=load64(load64(r+888));let vz=load64(load64(r+896));let vy=load64(p+40)-load64(w+16);
    if game_sweep(p,solids,0,vx)!=vx {vx= -vx/4;}
    if game_sweep(p,solids,16,vz)!=vz {vz= -vz/4;}
    if game_sweep(p,solids,8,vy)!=vy {vy=0;}
    if game_y(p)>load64(w+24) {store64(p+8,load64(w+24));vy=0;}
    if recover {game_rag__goal(goal,r);}
    let t=game_min(age,13)*1000/13;
    let hip=game_y(p)+game_rag__blend(load64(r+536),size/4,t*t*(3000-2*t)/1000000);
    if recover {hip=game_rag__blend(hip,game_y(goal),recover);}
    game_rag__nearby(w,p,size);
    game_rag__velocities(w,r,p,hip,age==1,visual);
    let ok=0;
    if visual {ok=game_rag__scenery(w,r);}else {ok=game_rag__simulate(w,r,size,links);}
    if !ok {
        // Keep the controller and last valid pose together on a solver fault.
        game_vector(p,x,y,z);store64(p+48,grounded);return 0;
    }
    store64(r+544,age);game_rag__remember(r);
    game_vector(r,game_x(p),hip,game_z(p));
    game_rag__pose_links(w,r,size,recover,visual,links);
    let drag=984;if game_grounded(p) {drag=710;}
    store64(load64(r+888),vx*drag/1000);store64(load64(r+896),vz*drag/1000);store64(p+40,vy);
    return 1;
}
