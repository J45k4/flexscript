// Append-only typed DAG. Each edge must reference an earlier node, so
// construction order is also execution order. IDs start at 1, zero is absent.
import "color.flex";
import "layers.flex";
import "filters.flex";
import "motion.flex";
import "lut.flex";

global COMP_RGB=1;
global COMP_MASK=2;
global COMP_DEPTH=3;
global COMP_NORMALS=4;
global COMP_IDS=5;
global COMP_MOTION=6;

global comp__op_exposure=1;
global comp__op_grade=2;
global comp__op_space=3;
global comp__op_tone=4;
global comp__op_lut=5;
global comp__op_id=6;
global comp__op_depth=7;
global comp__op_normal=8;
global comp__op_luma=9;
global comp__op_invert=10;
global comp__op_blur=11;
global comp__op_mix=12;
global comp__op_over=13;
global comp__op_merge=14;
global comp__op_glare=15;
global comp__op_dof=16;
global comp__op_distort=17;
global comp__op_shutter=18;
global comp__op_history=19;
global comp__op_object=20;
global comp__op_masks=21;

// A graph holds w, h, capacity, count, allocated buffers, free count, error and failed ID.
// Each node holds op, kind, pixels, remaining uses, 7 input IDs and 5 parameters.
// The ownership list and free stack follow the nodes. Both have capacity entries.
fn comp_graph_create(w,h,capacity) {
    if !comp__size(w,h) || capacity<1 || capacity>4096 {return 0;}
    let g=alloc(64+capacity*144);
    if g<=0 {return 0;}
    store64(g,w);store64(g+8,h);store64(g+16,capacity);
    return g;
}

fn comp__entry(g,id) {return g+64+(id-1)*128;}
fn comp__pool(g) {return g+64+load64(g+16)*128;}
fn comp__stack(g) {return comp__pool(g)+load64(g+16)*8;}

fn comp_graph_bytes(g) {
    if g<=0 {return 0;}
    return load64(g+32)*load64(g)*load64(g+8)*8;
}

fn comp_graph_trim(g) {
    if g<=0 {return 0;}
    let i=0;let pool=comp__pool(g);
    while i<load64(g+32) {
        comp__release(load64(pool+8*i),load64(g)*load64(g+8)*8);i=i+1;
    }
    store64(g+32,0);store64(g+40,0);
    return 1;
}

fn comp_graph_free(g) {
    if g>0 {comp_graph_trim(g);comp__release(g,64+load64(g+16)*144);}
    return 0;
}

fn comp_graph_error(g) {
    if g<=0 {return "Invalid compositor graph";}
    return load64(g+48);
}

fn comp_graph_failed_node(g) {
    if g<=0 {return 0;}
    return load64(g+56);
}

fn comp__error(g,id,message) {
    if g>0 {store64(g+48,message);store64(g+56,id);}
    return 0;
}

fn comp_graph_type(g,id) {
    if g<=0 || id<1 || id>load64(g+24) {return 0;}
    return load64(comp__entry(g,id)+8);
}

fn comp__node(g,op,kind,a,b,c,p,q,r) {
    if g<=0 {return 0;}
    let id=load64(g+24)+1;
    if id>load64(g+16) {return comp__error(g,0,"Compositor graph capacity reached");}
    let node=comp__entry(g,id);
    store64(node,op);store64(node+8,kind);
    store64(node+32,a);store64(node+40,b);store64(node+48,c);
    store64(node+88,p);store64(node+96,q);store64(node+104,r);
    store64(g+24,id);comp__error(g,0,0);
    return id;
}

fn comp_graph_source(g,kind,plane) {
    if kind<1 || kind>6 || plane<=0 {return comp__error(g,0,"Invalid source plane or type");}
    let id=comp__node(g,0,kind,0,0,0,0,0,0);
    if id {store64(comp__entry(g,id)+16,plane);}
    return id;
}

fn comp_graph_bind(g,id,plane) {
    if !comp_graph_type(g,id) || load64(comp__entry(g,id)) || plane<=0 {
        return comp__error(g,id,"Expected a source node and a valid plane");
    }
    store64(comp__entry(g,id)+16,plane);comp__error(g,0,0);
    return 1;
}

fn comp__arity(op) {
    if op==comp__op_grade {return 5;}
    if op==comp__op_depth || op==comp__op_normal || op==comp__op_glare {return 3;}
    if op==comp__op_space || op==comp__op_tone || op==comp__op_luma || op==comp__op_mix ||
       op==comp__op_dof || op==comp__op_distort || op==comp__op_shutter || op==comp__op_history {return 2;}
    if op==comp__op_exposure || op==comp__op_lut || op==comp__op_id || op==comp__op_blur ||
       op==comp__op_object || op==comp__op_masks {return 1;}
    return 0;
}

// Parameters follow the constructor's non-edge arguments, starting at zero.
fn comp_graph_set(g,id,slot,value) {
    if !comp_graph_type(g,id) || slot<0 || slot>=comp__arity(load64(comp__entry(g,id))) {
        return comp__error(g,id,"Invalid compositor parameter slot");
    }
    store64(comp__entry(g,id)+88+slot*8,value);comp__error(g,0,0);
    return 1;
}

fn comp__bad_edge(g) {return comp__error(g,0,"Missing node or incompatible input type");}

fn comp__unary(g,op,src,input,output,p,q,r) {
    if comp_graph_type(g,src)!=input {return comp__bad_edge(g);}
    return comp__node(g,op,output,src,0,0,p,q,r);
}

fn comp_node_exposure(g,src,gain) {
    return comp__unary(g,comp__op_exposure,src,COMP_RGB,COMP_RGB,gain,0,0);
}

fn comp_node_grade(g,src,slope,offset,saturation,contrast,pivot) {
    let id=comp__unary(g,comp__op_grade,src,COMP_RGB,COMP_RGB,slope,offset,saturation);
    if id {
        let n=comp__entry(g,id);store64(n+112,contrast);store64(n+120,pivot);
    }
    return id;
}

fn comp_node_colorspace(g,src,from,to) {
    return comp__unary(g,comp__op_space,src,COMP_RGB,COMP_RGB,from,to,0);
}

fn comp_node_tonemap(g,src,gain,curve) {
    return comp__unary(g,comp__op_tone,src,COMP_RGB,COMP_RGB,gain,curve,0);
}

fn comp_node_lut(g,src,lut) {
    return comp__unary(g,comp__op_lut,src,COMP_RGB,COMP_RGB,lut,0,0);
}

fn comp_node_id_mask(g,ids,id) {
    return comp__unary(g,comp__op_id,ids,COMP_IDS,COMP_MASK,id,0,0);
}

fn comp_node_object_mask(g,ids,weights,ids2,weights2,id) {
    if comp_graph_type(g,ids)!=COMP_IDS || comp_graph_type(g,weights)!=COMP_MASK ||
       ((ids2 || weights2) && (comp_graph_type(g,ids2)!=COMP_IDS || comp_graph_type(g,weights2)!=COMP_MASK)) {
        return comp__bad_edge(g);
    }
    let node=comp__node(g,comp__op_object,COMP_MASK,ids,weights,ids2,id,0,0);
    if node {store64(comp__entry(g,node)+56,weights2);}
    return node;
}

fn comp_node_mask_combine(g,left,right,op) {
    if comp_graph_type(g,left)!=COMP_MASK || comp_graph_type(g,right)!=COMP_MASK {return comp__bad_edge(g);}
    return comp__node(g,comp__op_masks,COMP_MASK,left,right,0,op,0,0);
}

fn comp_node_depth_mask(g,depth,near,far,feather) {
    return comp__unary(g,comp__op_depth,depth,COMP_DEPTH,COMP_MASK,near,far,feather);
}

fn comp_node_normal_mask(g,normals,axis,lo,hi) {
    return comp__unary(g,comp__op_normal,normals,COMP_NORMALS,COMP_MASK,axis,lo,hi);
}

fn comp_node_luma_mask(g,src,lo,hi) {
    return comp__unary(g,comp__op_luma,src,COMP_RGB,COMP_MASK,lo,hi,0);
}

fn comp_node_invert_mask(g,mask) {
    return comp__unary(g,comp__op_invert,mask,COMP_MASK,COMP_MASK,0,0,0);
}

fn comp_node_blur(g,src,radius) {
    let kind=comp_graph_type(g,src);
    if kind!=COMP_RGB && kind!=COMP_MASK {return comp__bad_edge(g);}
    return comp__node(g,comp__op_blur,kind,src,0,0,radius,0,0);
}

fn comp_node_mix(g,back,front,mask,opacity,mode) {
    if comp_graph_type(g,back)!=COMP_RGB || comp_graph_type(g,front)!=COMP_RGB ||
       (mask && comp_graph_type(g,mask)!=COMP_MASK) {return comp__bad_edge(g);}
    return comp__node(g,comp__op_mix,COMP_RGB,back,front,mask,opacity,mode,0);
}

fn comp_node_over(g,back,front,alpha) {
    if comp_graph_type(g,back)!=COMP_RGB || comp_graph_type(g,front)!=COMP_RGB ||
       comp_graph_type(g,alpha)!=COMP_MASK {return comp__bad_edge(g);}
    return comp__node(g,comp__op_over,COMP_RGB,back,front,alpha,0,0,0);
}

fn comp_node_z_merge(g,a,az,b,bz) {
    if comp_graph_type(g,a)!=COMP_RGB || comp_graph_type(g,b)!=COMP_RGB ||
       comp_graph_type(g,az)!=COMP_DEPTH || comp_graph_type(g,bz)!=COMP_DEPTH {return comp__bad_edge(g);}
    let id=comp__node(g,comp__op_merge,COMP_RGB,a,az,b,0,0,0);
    if id {store64(comp__entry(g,id)+56,bz);}
    return id;
}

fn comp_node_glare(g,src,threshold,gain,radius) {
    return comp__unary(g,comp__op_glare,src,COMP_RGB,COMP_RGB,threshold,gain,radius);
}

fn comp_node_dof(g,src,depth,focus,aperture) {
    if comp_graph_type(g,src)!=COMP_RGB || comp_graph_type(g,depth)!=COMP_DEPTH {return comp__bad_edge(g);}
    return comp__node(g,comp__op_dof,COMP_RGB,src,depth,0,focus,aperture,0);
}

fn comp_node_distort(g,src,k1,k2) {
    return comp__unary(g,comp__op_distort,src,COMP_RGB,COMP_RGB,k1,k2,0);
}

fn comp_node_motion_blur(g,src,motion,shutter,samples) {
    if comp_graph_type(g,src)!=COMP_RGB || comp_graph_type(g,motion)!=COMP_MOTION {return comp__bad_edge(g);}
    return comp__node(g,comp__op_shutter,COMP_RGB,src,motion,0,shutter,samples,0);
}

fn comp_node_temporal(g,current,previous,motion,depth,previous_z,ids,previous_ids,weight,tolerance) {
    if comp_graph_type(g,current)!=COMP_RGB || comp_graph_type(g,previous)!=COMP_RGB ||
       (motion && comp_graph_type(g,motion)!=COMP_MOTION) ||
       ((depth || previous_z) && (comp_graph_type(g,depth)!=COMP_DEPTH || comp_graph_type(g,previous_z)!=COMP_DEPTH)) ||
       ((ids || previous_ids) && (comp_graph_type(g,ids)!=COMP_IDS || comp_graph_type(g,previous_ids)!=COMP_IDS)) {
        return comp__bad_edge(g);
    }
    let id=comp__node(g,comp__op_history,COMP_RGB,current,previous,motion,weight,tolerance,0);
    if id {
        let n=comp__entry(g,id);
        store64(n+56,depth);store64(n+64,previous_z);store64(n+72,ids);store64(n+80,previous_ids);
    }
    return id;
}

fn comp__input(g,id) {
    if !id {return 0;}
    return load64(comp__entry(g,id)+16);
}

fn comp__dispatch(g,node,dst) {
    let w=load64(g);let h=load64(g+8);let op=load64(node);
    let a=comp__input(g,load64(node+32));let b=comp__input(g,load64(node+40));
    let c=comp__input(g,load64(node+48));
    let p=load64(node+88);let q=load64(node+96);let r=load64(node+104);
    if op==comp__op_exposure {return comp_exposure(w,h,a,dst,p);}
    if op==comp__op_grade {return comp_grade(w,h,a,dst,p,q,r,load64(node+112),load64(node+120));}
    if op==comp__op_space {return comp_colorspace(w,h,a,dst,p,q);}
    if op==comp__op_tone {return comp_tonemap(w,h,a,dst,p,q);}
    if op==comp__op_lut {return comp_lut_apply(w,h,a,dst,p);}
    if op==comp__op_id {return comp_id_mask(w,h,a,dst,p);}
    if op==comp__op_object {return comp_object_mask(w,h,a,b,c,comp__input(g,load64(node+56)),dst,p);}
    if op==comp__op_masks {return comp_mask_combine(w,h,a,b,dst,p);}
    if op==comp__op_depth {return comp_depth_mask(w,h,a,dst,p,q,r);}
    if op==comp__op_normal {return comp_normal_mask(w,h,a,dst,p,q,r);}
    if op==comp__op_luma {return comp_luma_mask(w,h,a,dst,p,q);}
    if op==comp__op_invert {return comp_invert_mask(w,h,a,dst);}
    if op==comp__op_blur {return comp_blur(w,h,a,dst,p);}
    if op==comp__op_mix {return comp_mix(w,h,a,b,c,dst,p,q);}
    if op==comp__op_over {return comp_over(w,h,a,0,b,c,dst,0);}
    if op==comp__op_merge {return comp_z_merge(w,h,a,b,c,comp__input(g,load64(node+56)),dst,0);}
    if op==comp__op_glare {return comp_glare(w,h,a,dst,p,q,r);}
    if op==comp__op_dof {return comp_dof(w,h,a,b,dst,p,q);}
    if op==comp__op_distort {return comp_distort(w,h,a,dst,p,q);}
    if op==comp__op_shutter {return comp_motion_blur(w,h,a,b,dst,p,q);}
    if op==comp__op_history {
        return comp_temporal(w,h,a,b,c,comp__input(g,load64(node+56)),comp__input(g,load64(node+64)),
                             comp__input(g,load64(node+72)),comp__input(g,load64(node+80)),dst,p,q);
    }
    return 0;
}

fn comp__take(g) {
    let available=load64(g+40);
    if available {
        store64(g+40,available-1);
        return load64(comp__stack(g)+(available-1)*8);
    }
    let p=alloc(load64(g)*load64(g+8)*8);
    if p<=0 {return 0;}
    let count=load64(g+32);
    store64(comp__pool(g)+count*8,p);store64(g+32,count+1);
    return p;
}

// Count only edges contributing to the selected output. Decrement once per
// edge, including repeated use of the same input in a single node.
fn comp__refs(g,node,delta) {
    let offset=32;
    while offset<=80 {
        let id=load64(node+offset);
        if id {
            let input=comp__entry(g,id);
            let uses=load64(input+24)+delta;store64(input+24,uses);
            if !uses && load64(input) {
                let top=load64(g+40);
                store64(comp__stack(g)+top*8,load64(input+16));store64(g+40,top+1);
            }
        }
        offset=offset+8;
    }
    return 0;
}

fn comp_graph_run(g,target,dst) {
    if !comp_graph_type(g,target) || dst<=0 {return comp__error(g,target,"Invalid graph output");}
    // Reset from the ownership list even after a failed partial evaluation.
    store64(g+40,load64(g+32));
    bytes_copy(comp__stack(g),comp__pool(g),load64(g+32)*8);
    let i=1;
    while i<=target {store64(comp__entry(g,i)+24,0);i=i+1;}
    store64(comp__entry(g,target)+24,1);
    i=target;
    while i {
        let node=comp__entry(g,i);
        if load64(node+24) {comp__refs(g,node,1);}
        i=i-1;
    }
    i=1;
    while i<=target {
        let node=comp__entry(g,i);
        if load64(node+24) && load64(node) {
            let buffer=comp__take(g);
            if !buffer {return comp__error(g,i,"Cannot allocate compositor image");}
            if !comp__dispatch(g,node,buffer) {return comp__error(g,i,"Invalid node parameters or filter allocation failure");}
            store64(node+16,buffer);
            comp__refs(g,node,-1);
        }
        i=i+1;
    }
    // Commit once. Failure leaves dst unchanged, and dst can alias a source.
    bytes_copy(dst,comp__input(g,target),load64(g)*load64(g+8)*8);
    comp__error(g,0,0);
    return 1;
}
