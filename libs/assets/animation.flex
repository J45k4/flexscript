// Bake one glTF animation into an ordinary world-space asset. Channels are
// evaluated before hierarchy composition, skin palettes and geometry emission.
import "deform.flex";
import "../../lib/f64-math.flex";

fn ag_normalize_quat(q) {
    let len=0;let k=0;
    while k<32 {let v=load64(q+k);len=f64_add(len,f64_mul(v,v));k=k+8;}
    if !f64_is_finite(len) || !f64_magnitude(len) {return 0;}
    let inv=f64_div(0x3ff0000000000000,f64_sqrt(len));
    k=0;while k<32 {store64(q+k,f64_mul(load64(q+k),inv));k=k+8;}return 1;
}
fn ag_slerp(dst,a,b,t) {
    if !ag_normalize_quat(a) || !ag_normalize_quat(b) {return 0;}
    let dot=0;let k=0;let one=0x3ff0000000000000;
    while k<32 {dot=f64_add(dot,f64_mul(load64(a+k),load64(b+k)));k=k+8;}
    let flip=f64_lt(dot,0);dot=f64_magnitude(dot);
    let u=f64_sub(one,t);let v=t;
    // Interpolate on the arc even for small rotations. The linear limit is
    // only needed when the normalized dot is within 2^-40 of one.
    if dot<0x3fefffffffffe000 {
        let sine=f64_sqrt(f64_sub(one,f64_mul(dot,dot)));let angle=f64_atan2(sine,dot);
        u=f64_div(f64_sin(f64_mul(u,angle)),sine);
        v=f64_div(f64_sin(f64_mul(v,angle)),sine);
    }
    if flip {v=f64_math_neg(v);}
    k=0;while k<32 {
        store64(dst+k,f64_add(f64_mul(load64(a+k),u),f64_mul(load64(b+k),v)));k=k+8;
    }
    return ag_normalize_quat(dst);
}
fn ag_hermite(a,b,m0,m1,t,dt) {
    let one=0x3ff0000000000000;let u=f64_sub(one,t);
    let t2=f64_mul(t,t);let u2=f64_mul(u,u);
    let h0=f64_mul(u2,f64_add(one,f64_add(t,t)));let h1=f64_mul(t2,f64_add(one,f64_add(u,u)));
    let slopes=f64_sub(f64_mul(f64_mul(t,u2),m0),f64_mul(f64_mul(t2,u),m1));
    return f64_add(f64_add(f64_mul(a,h0),f64_mul(b,h1)),f64_mul(slopes,dt));
}
fn ag_key(out,row,lane,scalars) {
    if scalars {return ag_fetch(out,row*scalars+lane,0);}return ag_fetch(out,row,lane);
}
fn ag_sample_track(g,sampler,time,dst,width,mask) {
    let input=ag_ref(g,56,aj_int(sampler,"input",-1),80);
    let out=ag_ref(g,56,aj_int(sampler,"output",-1),80);
    if !input || !out || load64(input+32)!=5126 || load64(input+40)!=1 || !width {return 0;}
    let type=load64(out+32);
    if type!=5126 && (!(mask&10) || !load64(out+48)) {return 0;}
    let mode=aj_string(sampler,"interpolation");
    if !aj_get(sampler,"interpolation") {mode="LINEAR";}
    let step=ax_same(mode,"STEP");let cubic=ax_same(mode,"CUBICSPLINE");
    if !step && !cubic && !ax_same(mode,"LINEAR") {return 0;}
    let n=load64(input+16);let stride=1+2*cubic;let scalars=0;
    if mask==8 {scalars=width;}
    let elements=n*stride;
    if scalars {elements=elements*scalars;if load64(out+40)!=1 {return 0;}}
    else if load64(out+40)!=width {return 0;}
    if load64(out+16)!=elements || (cubic && n<2) {return 0;}
    let work=load64(g+176)+n+elements*load64(out+40);if work>67108864 {return 0;}store64(g+176,work);
    // Validate the selected clip even when sampling before its first key.
    // A bad value on a later frame must not silently poison a cache bake.
    let row=0;
    while row<elements {
        let lane=0;let nonzero=0;
        while lane<load64(out+40) {
            let component=ag_fetch(out,row,lane);
            if !f64_is_finite(component) {return 0;}
            nonzero=nonzero|f64_magnitude(component);lane=lane+1;
        }
        if mask==2 && !nonzero && (!cubic || row%3==1) {return 0;}row=row+1;
    }
    let prev=0;let i=0;let index=0;
    while i<n {
        let key=ag_fetch(input,i,0);
        if !f64_is_finite(key) || f64_lt(key,0) || (i && !f64_gt(key,prev)) {return 0;}
        if f64_le(key,time) {index=i;}prev=key;i=i+1;
    }
    let next=index;let t=0;let dt=0;let start=ag_fetch(input,index,0);
    if !step && index+1<n && f64_gt(time,start) {
        next=index+1;dt=f64_sub(ag_fetch(input,next,0),start);t=f64_div(f64_sub(time,start),dt);
    }
    let k=0;
    if mask==2 && !cubic {
        let tmp=load64(g+144);
        while k<4 {store64(tmp+k*8,ag_fetch(out,index,k));store64(tmp+32+k*8,ag_fetch(out,next,k));k=k+1;}
        return ag_slerp(dst,tmp,tmp+32,t);
    }
    while k<width {
        let x=ag_key(out,index*stride+cubic,k,scalars);let y=ag_key(out,next*stride+cubic,k,scalars);
        let value=x;
        if index!=next {
            if cubic {
                let left=ag_key(out,index*3+2,k,scalars);let right=ag_key(out,next*3,k,scalars);
                value=ag_hermite(x,y,left,right,t,dt);
            }else {value=f64_add(x,f64_mul(t,f64_sub(y,x)));}
        }
        if !f64_is_finite(value) {return 0;}store64(dst+k*8,value);k=k+1;
    }
    if mask==2 {return ag_normalize_quat(dst);}return 1;
}
// A material pointer changes numeric properties in the private parsed tree.
// Material validation and Q12/Q16 conversion then run once on the baked pose.
// Numeric JSON nodes have no children, so their count word is a write marker.
fn ag_sample_property(g,sampler,time,obj,key,width) {
    let field=aj_get(obj,key);if !field || (width>1 && aj_count(field)!=width) {return 0;}
    let values=load64(g+144);
    if !ag_sample_track(g,sampler,time,values,width,16) {return 0;}
    let k=0;while k<width {
        let n=field;if width>1 {n=aj_at(field,k);}
        if aj_kind(n)!=4 || load64(n+24) {return 0;}
        store64(n+24,1);store64(n+16,load64(values+8*k));k=k+1;
    }
    return 1;
}
fn ag_after(path,prefix) {
    if !path || !ax_starts(path,prefix) {return 0;}return path+ax_len(prefix);
}
fn ag_material_property(g,sampler,time,obj,path) {
    let pbr=ag_after(path,"pbrMetallicRoughness/");
    if pbr {
        obj=aj_get(obj,"pbrMetallicRoughness");path=pbr;
        if ax_same(path,"baseColorFactor") {return ag_sample_property(g,sampler,time,obj,path,4);}
        if ax_same(path,"roughnessFactor") || ax_same(path,"metallicFactor") {
            return ag_sample_property(g,sampler,time,obj,path,1);
        }
    }else {
        if ax_same(path,"emissiveFactor") {return ag_sample_property(g,sampler,time,obj,path,3);}
        if ax_same(path,"alphaCutoff") {return ag_sample_property(g,sampler,time,obj,path,1);}
        if ax_same(path,"extensions/KHR_materials_emissive_strength/emissiveStrength") {
            let ext=aj_get(aj_get(obj,"extensions"),"KHR_materials_emissive_strength");
            return ag_sample_property(g,sampler,time,ext,"emissiveStrength",1);
        }
        if ax_same(path,"extensions/KHR_materials_ior/ior") {
            let ext=aj_get(aj_get(obj,"extensions"),"KHR_materials_ior");
            return ag_sample_property(g,sampler,time,ext,"ior",1);
        }
        if ax_same(path,"extensions/KHR_materials_transmission/transmissionFactor") {
            let ext=aj_get(aj_get(obj,"extensions"),"KHR_materials_transmission");
            return ag_sample_property(g,sampler,time,ext,"transmissionFactor",1);
        }
        if ax_same(path,"normalTexture/scale") {
            return ag_sample_property(g,sampler,time,aj_get(obj,"normalTexture"),"scale",1);
        }
        if ax_same(path,"occlusionTexture/strength") {
            return ag_sample_property(g,sampler,time,aj_get(obj,"occlusionTexture"),"strength",1);
        }
    }
    let texture=0;let tail=0;
    if pbr && ax_starts(path,"baseColorTexture/") {texture="baseColorTexture";}
    if pbr && ax_starts(path,"metallicRoughnessTexture/") {texture="metallicRoughnessTexture";}
    if !pbr && ax_starts(path,"normalTexture/") {texture="normalTexture";}
    if !pbr && ax_starts(path,"occlusionTexture/") {texture="occlusionTexture";}
    if !pbr && ax_starts(path,"emissiveTexture/") {texture="emissiveTexture";}
    if !pbr && ax_starts(path,"extensions/KHR_materials_transmission/transmissionTexture/") {
        obj=aj_get(aj_get(obj,"extensions"),"KHR_materials_transmission");
        path=ag_after(path,"extensions/KHR_materials_transmission/");texture="transmissionTexture";
    }
    if !texture {return 0;}
    tail=ag_after(path+ax_len(texture),"/extensions/KHR_texture_transform/");
    let tr=aj_get(aj_get(aj_get(obj,texture),"extensions"),"KHR_texture_transform");
    if ax_same(tail,"rotation") {return ag_sample_property(g,sampler,time,tr,tail,1);}
    if ax_same(tail,"scale") || ax_same(tail,"offset") {return ag_sample_property(g,sampler,time,tr,tail,2);}
    return 0;
}
fn ag_channel(g,target,sampler,time) {
    if !sampler {return 0;}
    let path=aj_string(target,"path");let id=aj_int(target,"node",-1);
    if ax_same(path,"pointer") {
        if aj_get(target,"node") {return 0;}
        let ext=aj_get(aj_get(target,"extensions"),"KHR_animation_pointer");
        let pointer=aj_string(ext,"pointer");let p=ag_after(pointer,"/materials/");let material=p!=0;
        if !p {p=ag_after(pointer,"/nodes/");}
        if !p || !ax_digit(load8(p)) || (load8(p)==48 && ax_digit(load8(p+1))) {return 0;}
        id=0;while ax_digit(load8(p)) {id=id*10+load8(p)-48;if id>=65536 {return 0;}p=p+1;}
        if load8(p)!=47 {return 0;}path=p+1;
        if material {
            let obj=aj_at(aj_get(load64(g+16),"materials"),id);
            return obj && ag_material_property(g,sampler,time,obj,path);
        }
    }
    let node=ag_ref(g,72,id,320);if !node {return 0;}
    let local=load64(node+40);let dst=local+128;let mask=1;let width=3;
    if ax_same(path,"rotation") {dst=local+152;mask=2;width=4;}
    else if ax_same(path,"scale") {dst=local+184;mask=4;}
    else if ax_same(path,"weights") {dst=load64(local+208);mask=8;width=load64(local+216);}
    else if !ax_same(path,"translation") {return 0;}
    if (load64(local+232)&mask) || (mask!=8 && aj_get(load64(node),"matrix")) {return 0;}
    store64(local+232,load64(local+232)|mask);
    return ag_sample_track(g,sampler,time,dst,width,mask);
}
fn ag_animate(g,animation,seconds) {
    if animation== -1 {return 1;}
    let clip=aj_at(aj_get(load64(g+16),"animations"),animation);
    let channels=aj_get(clip,"channels");let samplers=aj_get(clip,"samplers");
    if !aj_count(channels) || !aj_count(samplers) || !ax_coord(seconds) {return ag_fail(g,"Bad glTF clip or time");}
    let time=ax_from_q16(seconds);let i=0;
    while i<aj_count(channels) {
        let channel=aj_at(channels,i);let sampler=aj_at(samplers,aj_int(channel,"sampler",-1));
        if !ag_channel(g,aj_get(channel,"target"),sampler,time) {
            return ag_fail(g,"Invalid glTF sampler or unsupported animation target");
        }
        i=i+1;
    }
    i=0;while i<ag_size(g,72) {
        let local=load64(ag_ref(g,72,i,320)+40);
        if load64(local+232)&7 && !ax_trs(local,local+128,local+152,local+184) {return 0;}
        i=i+1;
    }
    return 1;
}
