import "storage.flex";
import "detail.flex";

fn en_eye(v,k) {return load64(v+64+k)+load64(v+112+k)/1000000;}
fn en_camera_point(v,x,y,z,out) {
    x=x-en_eye(v,0);y=y-en_eye(v,8);z=z-en_eye(v,16);
    return en_vec(out,en_dot(v+136,x,y,z),en_dot(v+160,x,y,z),en_dot(v+184,x,y,z));
}
fn en_near(v) {if render_view_proj(v)==2 {return -load64(v+280);}return load64(v+232);}
fn en_far(v) {if render_view_proj(v)==2 {return load64(v+280);}return load64(v+240);}
// Project one view-space coordinate to a pixel offset, preserving the
// perspective signs for balls straddling a side plane.
fn en_project_coord(v,axis,x,z) {
    if render_view_proj(v)==2 {return x*load64(v+208+axis)/(2*load64(v+264+axis));}
    if render_view_proj(v)==1 {z=render_view_distance(v);}
    let numerator=x*render_view_height(v);let focal=render_view_focal(v);
    // A lens moving across the pupil can pad a far bound by up to 10^9
    // mm. Keep the product with the largest focal and height in int64.
    if render__abs(numerator)>900000000000 {return (numerator/100)*focal/(20000*z);}
    return numerator*focal/(2000000*z);
}
// Output xmin, ymin, xmax, ymax in centred pixels, then depth, reserved
// diameter and camera x/y. Perspective bounds use the nearest and
// farthest depths of the enclosing box, never a centre-only projection.
fn en_project(v,x,y,z,r,out) {
    r=r+load64(v+504);
    let cx=x-en_eye(v,0);let cy=y-en_eye(v,8);let cz=z-en_eye(v,16);
    let depth=en_dot(v+184,cx,cy,cz);
    store64(out+32,depth);
    let near=en_near(v);
    if depth+r<near || depth-r>en_far(v) {return 0;}
    let front=en_max(near,depth-r);let back=depth+r;
    let a=0;
    while a<16 {
        let q=en_dot(v+136+a*3,cx,cy,cz);store64(out+48+a,q);
        let zl=front;let zh=front;
        if q-r>0 {zl=back;}if q+r<0 {zh=back;}
        let lo=en_project_coord(v,a,q-r,zl)-2;
        let hi=en_project_coord(v,a,q+r,zh)+2;
        let edge=load64(v+208+a)/2+1;
        if lo>edge || hi< -edge {return 0;}
        store64(out+a,lo);store64(out+16+a,hi);a=a+8;
    }
    return 1;
}
// A change of sample density must not swap a mesh, move a shadow or
// remove a small part. Evaluate LOD and size culling in display pixels.
fn en_diameter(e,r,depth) {
    let v=e+1024;let w=load64(e+17328);let h=load64(e+17336);
    r=r+load64(v+504);
    if render_view_proj(v)==2 {
        return en_max(r*1000*h/load64(v+272),r*1000*w/load64(v+264));
    }
    let den=en_max(en_near(v),depth-r);if render_view_proj(v)==1 {den=render_view_distance(v);}
    return (r*render_view_focal(v)/1000)*h/den;
}
fn en_group_visible(v,n,out) {
    let lo=n+272;let hi=n+296;
    let x=(load64(lo)+load64(hi))/2;let a=load64(hi)-x+1;
    let y=(load64(lo+8)+load64(hi+8))/2;let b=load64(hi+8)-y+1;
    let z=(load64(lo+16)+load64(hi+16))/2;let c=load64(hi+16)-z+1;
    return en_project(v,x,y,z,fixed3_root(a*a+b*b+c*c)+3,out);
}
// A solid primitive can certify a square on the plane through its centre.
// Only the interior of its inscribed sphere is used. Keep at most the 32
// largest squares. Arbitrary meshes and translucent surfaces never occlude.
fn en_occluder(e,n,rect) {
    let a=en_mesh(e,load64(n+328));
    let r=load64(a+120)*load64(n+224)/1000;
    if r<8 || load64(n+352)!=2 {return 0;}
    let v=e+1024;let d=load64(rect+32);
    if d-r<=en_near(v) || d+r>=en_far(v) {return 0;}
    let dx=en_project_coord(v,0,r/2,d)-3;
    let dy=en_project_coord(v,8,r/2,d)-3;
    if dx<4 || dy<4 {return 0;}
    let score=en_min(dx,8192)*en_min(dy,8192);
    let count=load64(e+448);let list=load64(e+440);let slot=list+count*48;
    if count==32 {
        slot=list;let i=1;
        while i<32 {
            if load64(list+i*48+40)<load64(slot+40) {slot=list+i*48;}
            i=i+1;
        }
        if score<=load64(slot+40) {return 0;}
    }else {store64(e+448,count+1);}
    let x=en_project_coord(v,0,load64(rect+48),d);
    let y=en_project_coord(v,8,load64(rect+56),d);
    en_vec(slot,x-dx,y-dy,x+dx);en_vec(slot+24,y+dy,d+3,score);return 1;
}
fn en_hidden(e,n,rect) {
    let i=0;
    while i<load64(e+448) {
        let o=load64(e+440)+i*48;
        if load64(n+336)-load64(n+264)>load64(o+32) && load64(rect)>=load64(o) &&
           load64(rect+8)>=load64(o+8) && load64(rect+16)<=load64(o+16) &&
           load64(rect+24)<=load64(o+24) {return 1;}
        i=i+1;
    }
    return 0;
}
fn en_visible(e,n,rect) {
    let flags=load64(n+56);let mesh=load64(n+40);let mat=en_mat(e,load64(n+48));
    let opacity=load64(mat+8);if !opacity {return 0;}
    let v=e+1024;
    let seen=en_project(v,load64(n+240),load64(n+248),load64(n+256),load64(n+264),rect);
    let depth=load64(rect+32);let diameter=0;
    if seen {diameter=en_diameter(e,load64(n+264),depth);}
    store64(rect+40,diameter);
    if !(flags&ENGINE_NO_CULL) {
        if !seen || (load64(e+248) && depth-load64(n+264)>load64(e+248)) {return 0;}
        if diameter<load64(e+240)*(3-en_scene_quality(e)) && !(flags&ENGINE_SELECTED) {return 0;}
    }
    if !(flags&ENGINE_SELECTED) && seen {
        let allow=!(flags&ENGINE_OVERLAY) && !en_alpha(mat) && !load64(mat+80);
        mesh=en_display_detail(e,mesh,diameter/(3-en_scene_quality(e)),allow);
    }
    let pass=2;if en_alpha(mat) {pass=3;}if flags&ENGINE_OVERLAY {pass=5;}
    store64(n+328,mesh);store64(n+336,depth);store64(n+352,pass);store64(n+368,diameter);
    // Material colour, emission and gloss are per-instance data. Only the
    // actual binding and mesh split an opaque batch.
    let binding=load64(mat+48);
    if binding {binding=(binding-load64(e+80))/96;}
    let key=pass<<56 | (binding<<24) | mesh;
    if pass==3 {key=(pass<<56)+(1000000000-depth);}
    store64(n+344,key);
    en_vec(n+480,mesh,key,pass);store64(n+504,seen);
    return 1;
}
// Cache the projection, never the occlusion decision. A moving or removed
// foreground object can expose any number of otherwise unchanged nodes.
// Shadow-only commands may temporarily replace the chosen mesh and pass.
fn en_candidate(e,n,epoch) {
    let cached=load64(n+464);
    if cached== -epoch {return 0;}
    if cached==epoch {
        store64(n+328,load64(n+480));store64(n+344,load64(n+488));store64(n+352,load64(n+496));
    }else {
        en_inc(e,ENGINE_TESTED,1);
        if !en_visible(e,n,n+400) {store64(n+464,-epoch);return 0;}
        store64(n+464,epoch);
    }
    if (load64(e+168)&ENGINE_OCCLUSION) && load64(n+504) && !load64(en_mat(e,load64(n+48))+80) {
        en_occluder(e,n,n+400);
    }
    return 1;
}
// Stable merge sort leaves equal-depth alpha objects in deterministic
// traversal order. Skip merging runs already in the correct order.
fn en_sort(items,temp,count) {
    if count<2 {return 0;}
    let split=count/2;let right=items+split*8;
    en_sort(items,temp,split);en_sort(right,temp+split*8,count-split);
    if load64(load64(right-8)+344)<=load64(load64(right)+344) {return 0;}
    let i=0;let j=split;let k=0;
    while k<count {
        if j==count || (i<split && load64(load64(items+i*8)+344)<=load64(load64(items+j*8)+344)) {
            store64(temp+k*8,load64(items+i*8));i=i+1;
        }else {store64(temp+k*8,load64(items+j*8));j=j+1;}
        k=k+1;
    }
    en_copy(items,temp,count*8);return 1;
}
fn en_visibility(e) {
    let root=load64(e+64);let n=load64(root+16);let epoch=load64(e+6848);
    let list=load64(e+416);let count=0;let p=engine_packet(e);
    // Fitting the sensor or changing a memory ceiling can repeat this
    // pass within one frame. Only its final visibility set is current.
    en_stat(e,ENGINE_OCCLUDED,0);en_stat(e,ENGINE_COARSE,0);en_stat(e,ENGINE_GROUPS_CULLED,0);
    store64(e+448,0);store64(p+136,load64(p+136)+1);
    while n {
        let skip=!load64(n+320);
        if !skip && load64(n+16) && !load64(n+376) {
            if render__abs(load64(n+472))!=epoch {
                let stamp=epoch;if !en_group_visible(e+1024,n,e+7168) {stamp= -epoch;}
                store64(n+472,stamp);
            }
            if load64(n+472)<0 {skip=1;en_inc(e,ENGINE_GROUPS_CULLED,1);}
        }
        if !skip && load64(n+40) && en_candidate(e,n,epoch) {
            store64(list+count*8,n);count=count+1;
        }
        if !skip && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    let i=0;let used=0;
    while i<count {
        n=load64(list+i*8);let hidden=0;
        if load64(e+448) && !(load64(n+56)&(ENGINE_NO_CULL|ENGINE_OVERLAY)) {
            hidden=en_hidden(e,n,n+400);
        }
        if hidden {en_inc(e,ENGINE_OCCLUDED,1);}else {
            if load64(n+40)!=load64(n+328) {en_inc(e,ENGINE_COARSE,1);}
            store64(n+360,load64(p+136));store64(list+used*8,n);used=used+1;
        }
        i=i+1;
    }
    en_stat(e,ENGINE_VISIBLE,used);en_stat(e,ENGINE_CULLED,load64(root+320)-used);
    store64(p+144,used);
    if !load64(e+17400) {en_sort(list,load64(e+424),used);}
    return used;
}
fn engine_visible(e,id) {
    let n=en_node(e,id);
    return n && load64(n+360) && load64(n+360)==load64(engine_packet(e)+136);
}
fn engine_display_mesh(e,id) {
    if !engine_visible(e,id) {return 0;}
    return load64(en_node(e,id)+328);
}
