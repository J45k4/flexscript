import "controller.flex";

// Optional XZ broad phase for a static game_solids list. Put each box
// in exactly one bucket by its centre. Wider spans go in a shared list.
// A query expands by half a bucket, so even boundary contacts are found.
// One scratch result per index. Rebuild after a batch of world changes.
fn game_spatial(s,width,size,limit) {
    if !s || width<1 || width>512 || size<1 || limit<1 || limit>65536 {return 0;}
    let bins=width*width+1;
    let b=alloc(48+8*(bins+load64(s+8)+limit));
    store64(b,s);store64(b+8,width);store64(b+16,size);store64(b+24,-1);
    store64(b+32,game_solids(limit));store64(b+40,b+48+8*(bins+load64(s+8)));
    return b;
}
fn game_bucket(pos,width,size) {
    return game_clamp((pos+width*size/2)/size,0,width-1);
}
fn game_spatial_build(b) {
    let s=load64(b);let width=load64(b+8);let size=load64(b+16);
    let links=b+48+width*width*8;let i=0;
    while i<=width*width {store64(b+48+i*8,0);i=i+1;}
    i=load64(s);store64(b+24,i);
    while i {
        let p=s+16+(i-1)*48;
        let x=game_x(p);let z=game_z(p);let u=load64(p+24);let v=load64(p+40);
        let head=links;
        if u-x<=size && v-z<=size {
            let col=game_bucket((x+u)/2,width,size);let row=game_bucket((z+v)/2,width,size);
            head=b+48+(row*width+col)*8;
        }
        store64(links+i*8,load64(head));store64(head,i);i=i-1;
    }
}
// The returned solid list can be passed directly to game_walk/game_sweep.
// If the index is stale or the region is too dense, use the whole list.
// Order is spatial. Resolve equal-time contacts by the original index.
fn game_region(b,x,z,u,v) {
    let s=load64(b);let width=load64(b+8);let size=load64(b+16);
    if load64(s)!=load64(b+24) || x>u || z>v {return s;}
    let r=(size+1)/2;
    let left=game_bucket(x-r,width,size);let right=game_bucket(u+r,width,size);
    let row=game_bucket(z-r,width,size);let end=game_bucket(v+r,width,size);
    if (right-left+1)*(end-row+1)>width*width/3 {return s;}
    let out=load64(b+32);let ids=load64(b+40);let links=b+48+width*width*8;
    let count=0;let head=links;let col=left-1;
    while row<=end {
        let id=load64(head);
        while id {
            let p=s+16+(id-1)*48;
            if game_x(p)<=u && game_z(p)<=v && load64(p+24)>=x && load64(p+40)>=z {
                if count==load64(out+8) {return s;}
                let dst=out+16+count*48;
                game_vector(dst,game_x(p),game_y(p),game_z(p));
                game_vector(dst+24,load64(p+24),load64(p+32),load64(p+40));
                store64(ids+count*8,id-1);count=count+1;
            }
            id=load64(links+id*8);
        }
        col=col+1;
        if col>right {row=row+1;col=left;}
        head=b+48+(row*width+col)*8;
    }
    store64(out,count);return out;
}
fn game_region_id(b,result,i) {
    if result==load64(b) {return i;}
    return load64(load64(b+40)+i*8);
}
