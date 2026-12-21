// glTF triangle assembly, hierarchy, scene selection and instancing.
import "deform.flex";

fn ag_attribute(g,attrs,key,kind,count) {
    let a=ag_ref(g,56,aj_int(attrs,key,-1),80);
    if !ag_vertex_ok(a,kind,load64(g+136)) || (count && load64(a+16)!=count) {return 0;}
    return a;
}
// Primitive descriptor: position, normal, UV, indices, mode, 1-based material
// (0 means default), triangle count, morph pairs/count, skin attributes, UV1.
fn ag_primitive(g,p,obj,materials) {
    let mode=aj_int(obj,"mode",4);if mode<0 || mode>6 {return 0;}
    if mode<4 {return 1;}
    let attrs=aj_get(obj,"attributes");let pos=ag_attribute(g,attrs,"POSITION",0,0);if !pos {return 0;}
    let count=load64(pos+16);let normal=0;let uv=0;let index=0;
    if aj_get(attrs,"NORMAL") {normal=ag_attribute(g,attrs,"NORMAL",1,count);if !normal {return 0;}}
    if aj_get(attrs,"TEXCOORD_0") {uv=ag_attribute(g,attrs,"TEXCOORD_0",2,count);if !uv {return 0;}}
    if aj_get(attrs,"TEXCOORD_1") {
        let more=ag_attribute(g,attrs,"TEXCOORD_1",2,count);if !uv || !more {return 0;}store64(p+80,more);
    }
    if aj_get(obj,"indices") {
        index=ag_ref(g,56,aj_int(obj,"indices",-1),80);if !ag_index_ok(index) {return 0;}
        count=load64(index+16);
    }
    if count<3 || (mode==4 && count%3) {return 0;}
    let mat=aj_int(obj,"material",-1);if mat< -1 || mat>=materials {return 0;}
    let tris=count-2;if mode==4 {tris=count/3;}
    ax_xyz(p,pos,normal,uv);ax_xyz(p+24,index,mode,mat+1);store64(p+48,tris);
    return ag_morphs(g,p,obj) && ag_blends(g,p,attrs);
}
fn ag_meshes(g) {
    if !ag_table(g,64,"meshes",32,65536) {return 0;}
    let mats=aj_get(load64(g+16),"materials");
    if (mats && aj_kind(mats)!=2) || aj_count(mats)>65536 {return 0;}
    let i=0;while i<ag_size(g,64) {
        let m=ag_ref(g,64,i,32);let arr=aj_get(load64(m),"primitives");let n=aj_count(arr);
        if !n {return ag_fail(g,"Empty glTF mesh");}
        let list=ax_take(load64(g),n*88);if !list {return 0;}
        let j=0;let total=0;
        while j<n {
            let p=list+88*j;
            if !ag_primitive(g,p,aj_at(arr,j),aj_count(mats)) {return ag_fail(g,"Invalid glTF primitive or attributes");}
            if aj_count(aj_get(aj_at(arr,j),"targets"))!=aj_count(aj_get(aj_at(arr,0),"targets")) {return 0;}
            total=total+load64(p+48);j=j+1;
        }
        ax_xyz(m+8,list,n,total);i=i+1;
    }
    return 1;
}
fn ag_local(obj,m,tmp) {
    if aj_get(obj,"matrix") {
        if aj_get(obj,"translation") || aj_get(obj,"rotation") || aj_get(obj,"scale") {return 0;}
        return aj_vec(obj,"matrix",m,16) && ax_affine(m);
    }
    let one=0x3ff0000000000000;
    ax_xyz(tmp,0,0,0);ax_xyz(tmp+24,0,0,0);store64(tmp+48,one);ax_xyz(tmp+56,one,one,one);
    if !aj_vec(obj,"translation",tmp,3) || !aj_vec(obj,"rotation",tmp+24,4) ||
        !aj_vec(obj,"scale",tmp+56,3) {return 0;}
    return ax_trs(m,tmp,tmp+24,tmp+56);
}
// Node: JSON, parent, mesh id, child JSON, selected, local matrix pointer,
// world matrix, cofactor matrix, orientation, scene validation marker.
fn ag_nodes(g) {
    if !ag_table(g,72,"nodes",320,65536) {return 0;}
    if !ag_table(g,152,"skins",40,16384) {return 0;}
    let n=ag_size(g,72);
    // Standalone meshes (no scene graph) get one implicit identity node each.
    if !n && !aj_get(load64(g+16),"scenes") && ag_size(g,64) {
        n=ag_size(g,64);let t=ax_take(load64(g),8+n*320);if !t {return 0;}
        store64(t,n);store64(g+72,t);
    }
    if !n {return ag_fail(g,"No glTF nodes");}
    let order=ax_take(load64(g),n*8);if !order {return 0;}store64(g+128,order);
    let i=0;
    while i<n {
        let node=ag_ref(g,72,i,320);let obj=load64(node);
        let mesh=aj_int(obj,"mesh",-1);if !obj {mesh=i;}
        let children=aj_get(obj,"children");
        if mesh< -1 || mesh>=ag_size(g,64) || (children && aj_kind(children)!=2) {return 0;}
        ax_xyz(node+8,-1,mesh,children);
        let local=ax_take(load64(g),248);if !local || !ag_local(obj,local,local+128) {
            return ag_fail(g,"Invalid glTF local transform");
        }
        store64(node+40,local);
        if !ag_state(g,node) {return ag_fail(g,"Invalid node skin or morph weights");}i=i+1;
    }
    i=0;while i<n {
        let arr=load64(ag_ref(g,72,i,320)+24);let j=0;
        while j<aj_count(arr) {
            let child=ag_ref(g,72,aj_index(aj_at(arr,j)),320);
            if !child || load64(child+8)!= -1 {return ag_fail(g,"Invalid or shared glTF child");}
            store64(child+8,i);j=j+1;
        }
        i=i+1;
    }
    // Validate unselected components too, including cycles without a root.
    i=0;while i<n {
        let parent=i;let depth=0;
        while parent>=0 {
            if depth>=128 {return ag_fail(g,"Cyclic or too deep glTF hierarchy");}
            parent=load64(ag_ref(g,72,parent,320)+8);depth=depth+1;
        }
        i=i+1;
    }
    return 1;
}
fn ag_visit(g,id) {
    let node=ag_ref(g,72,id,320);if !node || load64(node+32) {return 0;}
    store64(node+32,1);let parent=load64(node+8);
    if parent<0 {ax_copy(node+48,load64(node+40),128);}else {
        if !ax_compose(node+48,ag_ref(g,72,parent,320)+48,load64(node+40)) {return 0;}
    }
    let orientation=ax_cofactor(node+176,node+48);if orientation== -2 {return 0;}
    store64(node+304,orientation);
    let count=load64(g+80);store64(load64(g+128)+count*8,id);store64(g+80,count+1);
    let mesh=ag_ref(g,64,load64(node+16),32);
    if mesh {
        let work=load64(g+160)+load64(mesh+16);
        if work>4194304 {return ag_fail(g,"Instanced primitive limit");}store64(g+160,work);
        let total=load64(g+88)+load64(mesh+24);
        if total>2097152 {return ag_fail(g,"glTF triangle limit");}
        store64(g+88,total);
        let j=0;while j<load64(mesh+16) {
            let p=load64(mesh+8)+88*j;
            let cost=load64(g+168)+load64(p+48)*load64(p+64);
            if cost>33554432 {return ag_fail(g,"Morph work limit");}store64(g+168,cost);
            if load64(p+48) && !load64(p+40) {store64(g+96,1);}j=j+1;
        }
    }
    let children=load64(node+24);let i=0;
    while i<aj_count(children) {
        if !ag_visit(g,aj_index(aj_at(children,i))) {return 0;}i=i+1;
    }
    return 1;
}
fn ag_select(g,selection) {
    let root=load64(g+16);let scenes=aj_get(root,"scenes");let n=aj_count(scenes);
    let def=aj_int(root,"scene",-1);
    if (scenes && !n) || selection< -1 || selection>=n || def< -1 || def>=n {return ag_fail(g,"Invalid glTF scene");}
    if selection== -1 {selection=ax_max(0,def);}
    let i=0;while i<n {
        let scene=aj_at(scenes,i);let list=aj_get(scene,"nodes");
        if aj_kind(scene)!=1 || (list && aj_kind(list)!=2) {return 0;}
        let k=0;while k<aj_count(list) {
            let id=aj_index(aj_at(list,k));let node=ag_ref(g,72,id,320);
            if !node || load64(node+8)>=0 || load64(node+312)==i+1 {return ag_fail(g,"Invalid glTF scene root");}
            store64(node+312,i+1);
            if selection==i && !ag_visit(g,id) {return 0;}k=k+1;
        }
        i=i+1;
    }
    if !n {
        i=0;while i<ag_size(g,72) {
            if load64(ag_ref(g,72,i,320)+8)<0 && !ag_visit(g,i) {return 0;}i=i+1;
        }
    }
    if !load64(g+88) {return ag_fail(g,"No triangle primitives in selected scene");}
    return 1;
}
fn ag_metadata(g,a) {
    let pool=load64(a+64);let count=ag_size(g,72);let data=ax_take(pool,count*160);
    if !data {return 0;}store64(a+72,count);store64(a+80,data);
    let i=0;while i<count {
        let src=ag_ref(g,72,i,320);let dst=data+i*160;
        let name=aj_string(load64(src),"name");if !name {name="";}else {name=ax_string(pool,name);if !name {return 0;}}
        ax_xyz(dst,load64(src+8),load64(src+16),name);store64(dst+24,load64(src+32));
        if load64(src+32) {
            let k=0;while k<128 {
                let v=ax_q16(load64(src+48+k));if !ax_coord(v) {return ag_fail(g,"glTF world matrix outside Q16 range");}
                store64(dst+32+k,v);k=k+8;
            }
        }
        i=i+1;
    }
    return 1;
}
fn ag_corner(p,node,prim,i,tmp) {
    let pos=load64(prim);let normal=load64(prim+8);let uv=load64(prim+16);
    let index=load64(prim+24);i=ag_index(index,i);
    if i>=load64(pos+16) || (index && i==(1<<(load64(index+56)*8))-1) {return 0;}
    let local=load64(node+40);let world=node+48;let cof=node+176;let sign=load64(node+304);
    let skin=load64(local+224);
    if skin {
        if !ag_blend_matrix(tmp,skin,load64(prim+72),i) {return 0;}
        world=tmp;cof=tmp+128;sign=ax_cofactor(cof,world);if sign== -2 {return 0;}
    }
    if !ax_point64(p,world,ag_component_at(prim,local,i,0,0),ag_component_at(prim,local,i,1,0),
        ag_component_at(prim,local,i,2,0)) {return 0;}
    if normal && sign {
        if !ax_normal64(p+40,cof,ag_component_at(prim,local,i,0,8),ag_component_at(prim,local,i,1,8),
            ag_component_at(prim,local,i,2,8)) {return 0;}
    }
    let u=0;let v=0;
    if uv {
        u=ax_q16(ag_fetch(uv,i,0));v=ax_q16(ag_fetch(uv,i,1));
        if !ax_coord(u) || !ax_coord(v) {return 0;}
    }
    store64(p+24,u);store64(p+32,v);
    uv=load64(prim+80);
    if uv {
        u=ax_q16(ag_fetch(uv,i,0));v=ax_q16(ag_fetch(uv,i,1));
        if !ax_coord(u) || !ax_coord(v) {return 0;}
        store64(p+64,u);store64(p+72,v);
    }
    if !sign {return 3;}if sign<0 {return 2;}return 1;
}
fn ag_emit(g,id,prim) {
    if !load64(prim+48) {return 1;}
    let a=load64(g+104);let node=ag_ref(g,72,id,320);
    let mat=load64(prim+40);if !mat {mat=asset_material_count(a);}
    let mask=(load64(prim+16)!=0)+2*(load64(prim+8)!=0)+4*(load64(prim+80)!=0);
    let slot=0;while slot<6 {
        let t=asset_material_texture(a,mat,slot);
        if t && !(mask&(1<<(2*asset_texture_set(t)))) {return ag_fail(g,"Missing glTF texture coordinates");}
        slot=slot+1;
    }
    let mode=load64(prim+32);let p=load64(g+144);let i=0;
    while i<load64(prim+48) {
        let x=i*3;let y=x+1;let z=x+2;
        if mode==5 {x=i+(i&1);y=i+1-(i&1);z=i+2;}
        if mode==6 {x=0;y=i+1;z=i+2;}
        let sx=ag_corner(p,node,prim,x,p+240);let sy=ag_corner(p+80,node,prim,y,p+240);
        let sz=ag_corner(p+160,node,prim,z,p+240);
        if !sx || !sy || !sz {return ag_fail(g,"Bad index, component, skin weight or transformed point");}
        let flags=mask;if sx==3 || sy==3 || sz==3 {flags=flags&5;}
        let b=p+80;let c=p+160;if sx==2 && sy==2 && sz==2 {b=p+160;c=p+80;}
        if !ax_emit(a,p,b,c,mat,id,flags) {return 0;}i=i+1;
    }
    return 1;
}
fn ag_geometry(g) {
    let i=0;while i<load64(g+80) {
        let id=load64(load64(g+128)+8*i);let node=ag_ref(g,72,id,320);
        let m=ag_ref(g,64,load64(node+16),32);
        if m {
            let k=0;while k<load64(m+16) {
                if !ag_emit(g,id,load64(m+8)+k*88) {return 0;}k=k+1;
            }
        }
        i=i+1;
    }
    return asset_count(load64(g+104))==load64(g+88);
}
