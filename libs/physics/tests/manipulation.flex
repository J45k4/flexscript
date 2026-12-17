import "fixtures.flex";
import "../support.flex";
import "../snapshot.flex";
import "../pose-query.flex";
import "../../robotics.flex";

fn test_contact(world,index,a,b,normal,depth,impulse) {
    let contact=ph_contact(world,index);
    h_zero(contact,256);
    store64(contact,a); store64(contact+8,b);
    ph_vset(contact+40,0,0,normal);
    store64(contact+64,depth); store64(contact+72,impulse);
}

fn test_support() {
    let world=ph_world(8,0,16,0);
    let i=0;
    while i<6 { ph_body_add(world,0,0,0,0,0,0,0,0); i=i+1; }
    let map=alloc(48);
    store64(map,0); store64(map+8,1); store64(map+16,1);
    store64(map+24,2); store64(map+32,3); store64(map+40,-1);
    let up=alloc(24);
    ph_vset(up,0,0,0x3f800000);
    let flags=alloc(8); let output=alloc(8);
    h_zero(flags,8); store8(flags,1);
    let workspace=alloc(ph_support_workspace_bytes(4));
    test_contact(world,0,0,1,0x3f800000,0,0x3f800000);
    test_contact(world,1,3,2,0xbf800000,0,0x3f800000);
    test_contact(world,2,3,4,0x3f800000,0,0);
    test_contact(world,3,0,4,0x3f800000,0xbf800000,0x3f800000);
    test_contact(world,4,2,5,0x3f800000,0,0x3f800000);
    store64(world+24,5);
    let threshold=f64_div(f64_from_i64(4),f64_from_i64(5));
    h_assert(ph_support_reachable(world,map,4,up,threshold,flags,output,workspace)==3,"support reachability");
    h_assert(load8(output+1) && load8(output+2) && !load8(output+3),"support through compound links");
    store64(world+24,0);
    h_assert(ph_support_reachable(world,map,4,up,threshold,flags,output,workspace)==1,"stale support");
    ph_world_close(world);
}

fn test_axial() {
    let world=ph_world(4,0,8,0);
    ph_body_add(world,0,0,0,0,0,0,0,0);
    let id=ph_body_add(world,2,0,0,0,0,0,0,0);
    let mount=rt_axial_tool(0x3c449ba6,0x3c03126f,0x3b03126f,0x3f000000,0);
    let velocity=alloc(24);
    ph_vset(velocity,0,0,0xbf800000);
    test_contact(world,0,0,id,0x3f800000,0,0x3f800000);
    store64(world+24,1);
    h_assert(rt_axial_update(world,id,mount,velocity),"axial tool did not yield");
    h_assert(rt_axial_travel(mount)==load64(world+120),"incorrect axial travel");
    h_assert(!load64(ph_body(world,id)+80),"axial tool drove into contact");
    store64(world+24,0);
    ph_vset(velocity,0,0,0);
    let i=0;
    while i<160 { rt_axial_update(world,id,mount,velocity); i=i+1; }
    h_assert(!rt_axial_travel(mount) && !load64(rt_axial_offset(mount)+16),"axial tool did not recover");
    rt_axial_close(mount); ph_world_close(world);
}

// A descending tool meets the distal pad of a hinged link. Exercise the
// actual contact manifold and impulse, with no synthetic contact records.
fn test_axial_link() {
    let w=ph_world(3,2,4,1);
    let tool=pt_link_tool(w);let link=1;
    let velocity=ph_vset(alloc(24),0,0,0xbf800000);
    let mount=rt_axial_tool(0x3c449ba6,0x3c03126f,0x3b03126f,0x3f000000,0);
    let i=0;
    while i<16 && !load64(w+24) {
        h_assert(!rt_axial_update(w,tool,mount,velocity),"tool yielded before contact");
        h_assert(ph_step(w),"hinged contact step failed");
        i=i+1;
    }
    h_assert(i>1 && load64(w+24)==1 && ph_lt(0,load64(ph_contact(w,0)+72)),"missing solved pad impulse");
    h_assert(rt_axial_update(w,tool,mount,velocity) && ph_lt(0,rt_axial_travel(mount)),"tool ignored link contact");
    h_assert(ph_lt(0xbf800000,load64(ph_body(w,tool)+80)) && ph_lt(load64(ph_body(w,link)+80),0),
        "axial pad and articulated link did not react together");
    rt_axial_close(mount);ph_world_close(w);
}

fn test_snapshot_and_overlap() {
    let world=ph_world(8,8,64,1);
    let replay=ph_world(8,8,64,1);
    ph_box_body(world,0,0,0,0xbf000000,0,0x40000000,0x40000000,0x3f000000);
    ph_box_body(world,1,0,0,0x3f000000,0x3f800000,0x3e000000,0x3e000000,0x3e000000);
    let i=0;
    while i<400 { h_assert(ph_step(world),"snapshot setup fault"); i=i+1; }
    h_assert(load64(world+240)>0,"snapshot test has no warm contacts");
    let bytes=ph_snapshot_size(world); let snapshot=alloc(bytes);
    h_assert(ph_snapshot_save(world,snapshot,bytes)==bytes,"snapshot save failed");
    h_assert(ph_snapshot_restore(replay,snapshot,bytes),"snapshot restore failed");
    h_assert(!ph_snapshot_restore(replay,snapshot,bytes-1),"truncated snapshot accepted");
    let saved=load64(snapshot+72);
    store64(snapshot+72,0);
    h_assert(!ph_snapshot_restore(replay,snapshot,bytes),"damaged snapshot accepted");
    store64(snapshot+72,saved);
    i=0;
    while i<30 {
        h_assert(ph_step(world) && ph_step(replay),"snapshot replay fault");
        let offset=8;
        while offset<=104 {
            h_assert(load64(ph_body(world,1)+offset)==load64(ph_body(replay,1)+offset),"snapshot replay disagreed");
            offset=offset+8;
        }
        i=i+1;
    }
    let samples=alloc(192); let result=alloc(16); let mask=alloc(8);
    let template=ph_shape(world,1); let workspace=alloc(ph_pose_query_workspace_bytes());
    h_copy(samples,template+96,96); h_copy(samples+96,template+96,96);
    store64(samples+16,0x40800000); store64(samples+112,0xbe000000);
    h_assert(ph_pose_overlaps(world,template,samples,2,0,workspace,result)==1,"sampled overlap missed obstacle");
    h_assert(load64(result)==1 && load64(result+8)==0,"sampled overlap reported the wrong hit");
    h_zero(mask,8);
    h_assert(!ph_pose_overlaps(world,template,samples,2,mask,workspace,result),"excluded obstacle was tested");
    ph_world_close(world); ph_world_close(replay);
}

fn main() {
    test_support(); test_axial(); test_axial_link(); test_snapshot_and_overlap();
    let a=alloc(40); let b=alloc(40);
    h_zero(a,40); h_zero(b,40);
    store64(a+24,f64_from_i64(2)); store64(a+32,f64_from_i64(1));
    store64(b+24,f64_from_i64(1)); store64(b+32,f64_from_i64(1));
    store64(b,f64_from_i64(3));
    h_assert(!rt_planar_boxes_apart(a,b),"touching footprints treated as separate");
    store64(b,f64_from_i64(4));
    store64(b+16,f64_div(f64_from_i64(7),f64_from_i64(9)));
    h_assert(rt_planar_boxes_apart(a,b) && rt_planar_boxes_apart(b,a),"rotated footprints were not separated");
    return 0;
}
