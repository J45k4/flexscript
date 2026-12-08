// Copy and restore the relocatable numerical world, including contact history.
import "physics.flex";

fn ph_snapshot_size(world) { return load64(world+112); }

fn ph_snapshot_save(world,buffer,capacity) {
    let bytes=ph_snapshot_size(world);
    if bytes>capacity || load64(world+192) { return 0; }
    if world!=buffer { h_copy(buffer,world,bytes); }
    return bytes;
}

// Restore into an initialized world with the same arena capacities. Caller
// allocations must be distinct or identical, with no partial overlap.
fn ph_snapshot_restore(world,buffer,bytes) {
    if bytes<256 || bytes!=ph_snapshot_size(world) || load64(buffer+112)!=bytes
        || load64(buffer)!=load64(world) || load64(buffer+192) { return 0; }
    let offset=40;
    while offset<=112 {
        if load64(world+offset)!=load64(buffer+offset) { return 0; }
        offset=offset+8;
    }
    if load64(world+248)!=load64(buffer+248) { return 0; }
    let count=8;
    let capacity=40;
    while count<=32 {
        let used=load64(buffer+count);
        if used<0 || used>load64(buffer+capacity) { return 0; }
        count=count+8;
        capacity=capacity+8;
    }
    let warm=load64(buffer+240);
    if warm<0 || warm>load64(buffer+56) { return 0; }
    if world!=buffer { h_copy(world,buffer,bytes); }
    return 1;
}
