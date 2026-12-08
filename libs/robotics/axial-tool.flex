// Contact-driven axial travel for a kinematic tool's local +Z mount.
import "../physics/physics.flex";

fn rt_axial_tool(stroke,return_speed,contact_height,normal_limit,overlap_slack) {
    h_assert(ph_positive(stroke) && ph_finite(return_speed) && !ph_lt(return_speed,0),"invalid axial travel");
    h_assert(ph_finite(contact_height) && ph_finite(normal_limit) && !ph_lt(normal_limit,0)
        && !ph_lt(0x3f800000,normal_limit) && ph_finite(overlap_slack) && !ph_lt(overlap_slack,0),"invalid contact limits");
    let mount=alloc(72);
    h_assert(mount>0,"cannot allocate axial tool");
    store64(mount,stroke);
    store64(mount+8,return_speed);
    store64(mount+16,contact_height);
    store64(mount+24,normal_limit);
    store64(mount+32,overlap_slack);
    h_zero(mount+40,32);
    return mount;
}

fn rt_axial_travel(mount) { return load64(mount+40); }
fn rt_axial_offset(mount) { return mount+48; }
fn rt_axial_reset(mount) { return h_zero(mount+40,32); }
fn rt_axial_close(mount) { return syscall(11,mount,72,0,0,0,0); }

// Apply before ph_step. The caller owns the uncompressed actuator velocity.
// Returns one when the tool is compressed or moving back to full extension.
fn rt_axial_update(world,body_id,mount,commanded_velocity) {
    h_assert(body_id>=0 && body_id<load64(world+8),"invalid axial tool body");
    let tool=ph_body(world,body_id);
    h_assert(load64(tool)==2,"axial tool body must be kinematic");
    let axis=tool+304;
    let dt=load64(world+120);
    let before=rt_axial_travel(mount);
    let next=ph_max(0,ph_sub(before,ph_mul(dt,load64(mount+8))));
    ph_vcopy(tool+64,commanded_velocity);
    let i=0;
    while i<load64(world+24) {
        let c=ph_contact(world,i);
        let a=load64(c); let b=load64(c+8);
        if (a==body_id || b==body_id) && !ph_lt(load64(c+64),0) && ph_lt(0,load64(c+72)) {
            let facing=ph_vdot(c+40,axis);
            let other=a;
            if a==body_id { facing=ph_neg(facing); other=b; }
            let height=ph_dot(ph_sub(load64(c+16),load64(tool+8)),ph_sub(load64(c+24),load64(tool+16)),
                              ph_sub(load64(c+32),load64(tool+24)),load64(axis),load64(axis+8),load64(axis+16));
            if ph_lt(load64(mount+24),facing) && ph_lt(height,load64(mount+16)) {
                let opposing=ph_vdot(ph_body(world,other)+64,axis);
                let approach=ph_sub(ph_max(0,opposing),ph_vdot(tool+64,axis));
                let overlap=ph_max(0,ph_sub(load64(c+64),load64(mount+32)));
                next=ph_max(next,ph_add(before,ph_add(ph_mul(dt,approach),ph_mul(overlap,0x3f000000))));
            }
        }
        i=i+1;
    }
    next=ph_min(next,load64(mount));
    if !next && !before { return 0; }
    store64(mount+40,next);
    i=0;
    while i<3 {
        let address=rt_axial_offset(mount)+i*8;
        let offset=ph_mul(next,load64(axis+i*8));
        let speed=ph_div(ph_sub(offset,load64(address)),dt);
        store64(tool+64+i*8,ph_add(load64(commanded_velocity+i*8),speed));
        store64(address,offset);
        i=i+1;
    }
    return 1;
}
