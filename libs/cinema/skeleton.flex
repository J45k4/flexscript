import "timeline.flex";

// Same 96-byte Q16 pose as a scene instance at object+40. Translation
// followed by the three columns of Rz * Ry * Rx. The local rotation
// channels are unwrapped X, Y, Z angles in microradians.
global CINE_POSE_CHANNELS = 6;
global CINE_MATRIX_BYTES = 96;
global CINE_BONE_BYTES = 496;

fn cine_transform(out,x,y,z,rx,ry,rz) {
    if !out || !cine__xyz_ok(x,y,z) {return 0;}
    let sx=cine__sin(rx);
    let cx=cine__cos(rx);
    let sy=cine__sin(ry);
    let cy=cine__cos(ry);
    let sz=cine__sin(rz);
    let cz=cine__cos(rz);
    let a=cine__round(cz*sy,CINE_Q);
    let b=cine__round(sz*sy,CINE_Q);
    cine__vec(out,x,y,z);
    cine__vec(out+24,cine__round(cz*cy,CINE_Q),cine__round(sz*cy,CINE_Q),-sy);
    cine__vec(out+48,cine__round(a*sx-sz*cx,CINE_Q),cine__round(b*sx+cz*cx,CINE_Q),cine__round(cy*sx,CINE_Q));
    cine__vec(out+72,cine__round(a*cx+sz*sx,CINE_Q),cine__round(b*cx-cz*sx,CINE_Q),cine__round(cy*cx,CINE_Q));
    return out;
}

fn cine_pose_key(seq,base,ms,x,y,z,rx,ry,rz) {
    if !cine__xyz_ok(x,y,z) || !cine__can_key_range(seq,base,CINE_POSE_CHANNELS,ms) {return 0;}
    cine_key_xyz(seq,base,ms,x,y,z);
    cine_key_xyz(seq,base+3,ms,rx,ry,rz);
    return 1;
}

fn cine_pose_us(out,seq,base,us) {
    if !out || !cine__channels(seq,base,CINE_POSE_CHANNELS) {return 0;}
    return cine_transform(out,
        cine_value_us(cine_channel(seq,base),us),cine_value_us(cine_channel(seq,base+1),us),
        cine_value_us(cine_channel(seq,base+2),us),cine_value_us(cine_channel(seq,base+3),us),
        cine_value_us(cine_channel(seq,base+4),us),cine_value_us(cine_channel(seq,base+5),us));
}

fn cine__axis(m,x,y,z) {
    return cine__round(load64(m+24)*x+load64(m+48)*y+load64(m+72)*z,CINE_Q);
}

fn cine_point(out,m,x,y,z) {
    if !out || !m || !cine__xyz_ok(x,y,z) {return 0;}
    return cine__vec(out,cine__axis(m,x,y,z)+load64(m),
        cine__axis(m+8,x,y,z)+load64(m+8),cine__axis(m+16,x,y,z)+load64(m+16));
}

fn cine__compose(out,parent,local) {
    if !parent {return cine__copy_words(out,local,CINE_MATRIX_BYTES);}
    let j=0;
    while j<96 {
        let i=0;
        while i<24 {
            let v=cine__axis(parent+i,load64(local+j),load64(local+j+8),load64(local+j+16));
            if !j {v=v+load64(parent+i);}
            store64(out+j+i,v);
            i=i+8;
        }
        j=j+24;
    }
    return out;
}

// world * inverse(bind) for a rigid bind pose. Equal rotations get an
// exact identity to prevent quantisation from moving vertices at rest.
fn cine__palette(out,world,bind) {
    let equal=1;
    let i=24;
    while i<96 {
        if load64(world+i)!=load64(bind+i) {equal=0;}
        i=i+8;
    }
    i=0;
    while i<24 {
        let j=0;
        while j<24 {
            let v=(i==j)*CINE_Q;
            if !equal {v=cine__axis(world+i,load64(bind+24+j),load64(bind+48+j),load64(bind+72+j));}
            store64(out+24+j*3+i,v);
            j=j+8;
        }
        store64(out+i,load64(world+i)-cine__axis(out+i,load64(bind),load64(bind+8),load64(bind+16)));
        i=i+8;
    }
    return out;
}

// Header: count, capacity, 96-byte temporary matrix. Bone: parent, channel
// base, local bind, world bind, world pose, skin matrix, staged local pose.
fn cine_skeleton(capacity) {
    if capacity<1 || capacity>1024 {return 0;}
    let s=alloc(112+capacity*CINE_BONE_BYTES);
    if s<=0 {return 0;}
    store64(s+8,capacity);
    return s;
}

fn cine_skeleton_free(s) {
    if !s {return 0;}
    return syscall(11,s,112+load64(s+8)*CINE_BONE_BYTES,0,0,0,0)==0;
}

fn cine__bone(s,index) {
    if !s || index<0 || index>=load64(s) {return 0;}
    return s+112+index*CINE_BONE_BYTES;
}

fn cine_bone_world(s,index) {
    let p=cine__bone(s,index);
    if !p {return 0;}
    return p+208;
}

fn cine_bone_skin(s,index) {
    let p=cine__bone(s,index);
    if !p {return 0;}
    return p+304;
}

fn cine__joint_ok(x,y,z) {
    let limit=1073741824;
    return x>= -limit && x<=limit && y>= -limit && y<=limit && z>= -limit && z<=limit;
}

// Parents must already exist. -1 denotes a root or a static channel base.
// Returns the new zero-based index, or -1 on failure.
fn cine_bind(s,parent,base,x,y,z,rx,ry,rz) {
    if !s || parent< -1 || parent>=load64(s) || base< -1 || base>16384-CINE_POSE_CHANNELS ||
       load64(s)>=load64(s+8) || !cine__joint_ok(x,y,z) {return -1;}
    let index=load64(s);
    let p=s+112+index*CINE_BONE_BYTES;
    store64(p,parent);
    store64(p+8,base);
    cine_transform(p+16,x,y,z,rx,ry,rz);
    let source=0;
    if parent>=0 {source=cine__bone(s,parent)+112;}
    cine__compose(p+112,source,p+16);
    cine__copy_words(p+208,p+112,CINE_MATRIX_BYTES);
    cine_transform(p+304,0,0,0,0,0,0);
    store64(s,index+1);
    return index;
}

// Evaluate all local deltas first. No partially updated palette is exposed
// if any joint refers to a missing channel group or invalid translation.
fn cine_skeleton_us(s,seq,us) {
    if !s || !load64(s) {return 0;}
    let m=s+16;
    let i=0;
    while i<load64(s) {
        let p=cine__bone(s,i);
        let base=load64(p+8);
        if base<0 {cine__copy_words(p+400,p+16,CINE_MATRIX_BYTES);}
        else {
            if !cine_pose_us(m,seq,base,us) || !cine__joint_ok(load64(m),load64(m+8),load64(m+16)) {return 0;}
            cine__compose(p+400,p+16,m);
        }
        i=i+1;
    }
    i=0;
    while i<load64(s) {
        let p=cine__bone(s,i);
        cine__compose(p+208,cine_bone_world(s,load64(p)),p+400);
        cine__palette(p+304,p+208,p+112);
        i=i+1;
    }
    return 1;
}

// Linear blend skinning. Vertices are [position XYZ, normal XYZ] in Q16.
// A weight is [bone index, Q16 influence]. Renormalise by the actual sum
// to accommodate quantised weights. In-place skinning is safe.
fn cine_skin_vertex(out,s,vertex,weights,count) {
    if !out || !s || !vertex || !weights || count<1 || count>4 {return 0;}
    let x=load64(vertex);
    let y=load64(vertex+8);
    let z=load64(vertex+16);
    let nx=load64(vertex+24);
    let ny=load64(vertex+32);
    let nz=load64(vertex+40);
    if !cine__xyz_ok(x,y,z) || !cine__joint_ok(nx,ny,nz) {return 0;}
    let px=0;
    let py=0;
    let pz=0;
    let ax=0;
    let ay=0;
    let az=0;
    let sum=0;
    let i=0;
    while i<count {
        let w=load64(weights+i*16+8);
        let m=cine_bone_skin(s,load64(weights+i*16));
        if !m || w<0 || w>CINE_Q {return 0;}
        px=px+w*(cine__axis(m,x,y,z)+load64(m));
        py=py+w*(cine__axis(m+8,x,y,z)+load64(m+8));
        pz=pz+w*(cine__axis(m+16,x,y,z)+load64(m+16));
        ax=ax+w*cine__axis(m,nx,ny,nz);
        ay=ay+w*cine__axis(m+8,nx,ny,nz);
        az=az+w*cine__axis(m+16,nx,ny,nz);
        sum=sum+w;
        i=i+1;
    }
    if !sum {return 0;}
    cine__vec(out,cine__round(px,sum),cine__round(py,sum),cine__round(pz,sum));
    if !cine__norm(out+24,ax,ay,az) {cine__vec(out+24,0,0,0);}
    return out;
}
