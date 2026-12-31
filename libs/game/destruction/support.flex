import "contact.flex";

fn destruction_first_edge(origin,delta){
    if !delta {return 1000001;}
    let r=(origin%200+200)%200;
    if delta>0 {return (200-r)*1000000/delta;}
    if !r {r=200;}
    return r*1000000/(-delta);
}
fn ds_ground_impulse(arena,i,x,y,z,d){
    let g=destruction_surface(arena);
    let w=destruction_physics(arena);let pt=ph_scratch(w);let normal=pt+24;
    ds_metres(pt,x,y,z);
    ds_metres(normal,destruction_height(g,x-82,z)-destruction_height(g,x+82,z),164,destruction_height(g,x,z-82)-destruction_height(g,x,z+82));
    ph_normalize(normal,normal);
    ph_emit(w,0,i+1,pt,normal,game_ph_metres(game_max(0,d)));
    let island=load64(ds_state(arena,i)+160);if island {store64(island+176,1);}
}
fn ds_over_soil(g,s){
    if destruction_peak(g)>2 {return 1;}
    let tiles=load64(g)/32;
    let z=game_max(0,(load64(s+96)-load64(g+16))/6400);
    let z1=game_min(tiles-1,(load64(s+120)-load64(g+16))/6400);
    let x0=game_max(0,(load64(s+80)-load64(g+8))/6400);
    let x1=game_min(tiles-1,(load64(s+104)-load64(g+8))/6400);
    while z<=z1 {
        let x=x0;while x<=x1 {
            if load8(destruction_tiles(g)+z*tiles+x) {return 1;}
            x=x+1;
        }
        z=z+1;
    }
    return 0;
}
// Include the far neighbour of the last cell. The triangle under an
// edge can use that vertex even if it is outside the plate's bounds.
fn ds_ceiling(g,s){
    let stride=load64(g)/8+1;let soilPeaks=destruction_peaks(g);
    let z=game_max(0,(load64(s+96)-load64(g+16))/1600);
    let z1=game_min(stride-1,(load64(s+120)-load64(g+16)+199)/1600);
    let x0=game_max(0,(load64(s+80)-load64(g+8))/1600);
    let x1=game_min(stride-1,(load64(s+104)-load64(g+8)+199)/1600);
    let high=0;
    while z<=z1 {
        let p=soilPeaks+(z*stride+x0)*8;
        let end=soilPeaks+(z*stride+x1)*8;
        while p<=end {
            if load64(p)>high {high=load64(p);}
            p=p+8;
        }
        z=z+1;
    }
    return high+destruction_peak(g)+1;
}
fn ds_advance_edge(t,step,start){
    if t<start {return t+(start-t+step-1)/step*step;}
    return t;
}
// A broad panel can span two banks. A single deepest point lets the
// panel rock between the banks and eventually sleep partway through one.
// The first record is the weaker contact (the scan's rejection threshold).
// The second is the strongest. Keep their lever arms at least 75 cm apart.
fn ds_rim_sample(best,d,x,y,z){
    let high=best+32;
    let target=high;
    if load64(high)>load64(best) {
        let dx=x-load64(high+8);let dz=z-load64(high+24);
        let far=dx*dx+dz*dz>=750*750;
        if d<=load64(high) {
            if !far {return 0;}
            target=best;
        }else if far {gr_copy(best,high,32);}
    }
    store64(target,d);game_vector(target+8,x,y,z);
}
// Interpolate thousands of edge crossings per tick. Split the millionths
// divisor into 64 * 15625 and use ceil(2^44/15625) for the second factor.
// Exact through the full map width, including truncation toward zero.
fn destruction_edge_step(delta,t){
    let d=(((game_abs(delta)*t)>>6)*1125899907)>>44;
    if delta<0 {return -d;}
    return d;
}
// Gap is linear inside each terrain triangle. Its minimum over a shard
// face lies at a shard vertex, a crossing of two edges, or a terrain node
// under the face. The last two cases let a wide plate bridge a crater.
fn ds_crossings(g,a,b,best,ceiling){
    let x=game_x(a);let y=game_y(a);let z=game_z(a);
    let dx=game_x(b)-x;let dy=game_y(b)-y;let dz=game_z(b)-z;
    if y>ceiling && game_y(b)>ceiling {return 0;}
    let ex=destruction_first_edge(x-load64(g+8),dx);let ez=destruction_first_edge(z-load64(g+16),dz);let ed=destruction_first_edge(x+z-load64(g+8)-load64(g+16),dx+dz);
    let sx=200000000/game_max(1,game_abs(dx));let sz=200000000/game_max(1,game_abs(dz));
    let sd=200000000/game_max(1,game_abs(dx+dz));
    if y>ceiling {
        let start=(y-ceiling)*1000000/(-dy);
        ex=ds_advance_edge(ex,sx,start);ez=ds_advance_edge(ez,sz,start);ed=ds_advance_edge(ed,sd,start);
    }
    let t=game_min(ed,game_min(ex,ez));
    while t<1000000 {
        let h=y+destruction_edge_step(dy,t);
        if h<=ceiling {
            let u=x+destruction_edge_step(dx,t);let v=z+destruction_edge_step(dz,t);
            let d=destruction_soil(g,u,v)-h;
            if destruction_peak(g) && d+destruction_peak(g)>load64(best) {d=d+destruction_offset(g,u,v);}
            if d>load64(best) {ds_rim_sample(best,d,u,h,v);}
        }else if dy>=0 {return 0;}
        if ex==t {ex=ex+sx;}
        if ez==t {ez=ez+sz;}
        if ed==t {ed=ed+sd;}
        t=game_min(ed,game_min(ex,ez));
    }
}
// Clip an inclusive row to u + du * column >= 0. No row is more
// than 1,025 nodes wide. The sentinels therefore produce an empty span.
fn destruction_span_first(u,du,first){
    if u+du*first>=0 {return first;}
    if du<=0 {return 1025;}
    return (du-1-u)/du;
}
fn destruction_span_last(u,du,last){
    if u+du*last>=0 {return last;}
    if du>=0 || u<0 {return -1;}
    return u/(-du);
}
fn ds_rim_nodes(g,a,b,c,best,ceiling){
    let x=game_x(a);let y=game_y(a);let z=game_z(a);
    let low=game_min(y,game_min(game_y(b),game_y(c)));
    if low>ceiling {return 0;}
    let bx=game_x(b)-x;let bz=game_z(b)-z;let by=game_y(b)-y;
    let cx=game_x(c)-x;let cz=game_z(c)-z;let cy=game_y(c)-y;
    let area=bx*cz-bz*cx;
    if !area {return 0;}
    if area<0 {area= -area;bx= -bx;bz= -bz;cx= -cx;cz= -cz;}
    let x0=game_max(0,(game_min(x,game_min(game_x(b),game_x(c)))-load64(g+8)+199)/200);
    let x1=game_min(load64(g),(game_max(x,game_max(game_x(b),game_x(c)))-load64(g+8))/200);
    let j=game_max(0,(game_min(z,game_min(game_z(b),game_z(c)))-load64(g+16)+199)/200);
    let z1=game_min(load64(g),(game_max(z,game_max(game_z(b),game_z(c)))-load64(g+16))/200);
    // Clip each scan line to the vertical range that could reach the
    // surface before touching the fine grid. All quantities are linear
    // across a triangle, even on a steeply tilted panel.
    let du=200*cz;let dv= -200*bz;let dh=by*du+cy*dv;
    let limit=(ceiling+1-y)*area;
    let dx=x0*200+load64(g+8)-x;
    let dw= -du-dv;
    while j<=z1 {
        let dz=j*200+load64(g+16)-z;
        let u=dx*cz-dz*cx;let v=dz*bx-dx*bz;let h=by*u+cy*v;
        // Intersect the horizontal span with all three projected edges,
        // plus the support ceiling. Keep the same inclusive edge rule.
        let first=0;let last=x1-x0;
        if h>limit {
            if dh>=0 {last= -1;}else{first=(h-limit)/(-dh);}
        }else if dh>0 && h+last*dh>limit {last=(limit-h)/dh;}
        let w=area-u-v;
        if first<=last {
            first=destruction_span_first(u,du,first);
            last=destruction_span_last(u,du,last);
        }
        if first<=last {
            first=destruction_span_first(v,dv,first);
            last=destruction_span_last(v,dv,last);
        }
        if first<=last {
            first=destruction_span_first(w,dw,first);
            last=destruction_span_last(w,dw,last);
        }
        if first<=last {
            let i=x0+first;let end=x0+last;
            h=h+dh*first;
            let surface=ds_node(g,i,j);
            while i<=end {
                let floor=sa_s16(surface);
                let height=y+h/area;
                if floor+destruction_peak(g)-height>load64(best) {
                    let px=i*200+load64(g+8);
                    if destruction_peak(g) {floor=floor+destruction_offset(g,px,z+dz);}
                    if floor-height>load64(best) {
                        ds_rim_sample(best,floor-height,px,height,z+dz);
                    }
                }
                surface=surface+4;h=h+dh;i=i+1;
            }
        }
        j=j+1;
    }
}
fn ds_rim_contact(arena,i,face,best,ceiling){
    let g=destruction_surface(arena);
    let m=load64(face+32);let list=destruction_index(ds_shape(arena,i),load64(face+24));
    let a=ds_point(arena,i,load64(list));let b=a;let k=1;
    let cornerDepth= -2;
    let j=0;
    while j<m {
        let gap=load64(arena+64)+8*load64(list+8*j);
        cornerDepth=game_max(cornerDepth,load64(gap));
        j=j+1;
    }
    store64(best,cornerDepth);store64(best+32,cornerDepth);
    while k<=m {
        let c=ds_point(arena,i,load64(list+(k%m)*8));
        ds_crossings(g,b,c,best,ceiling);
        if k>=2 && k<m {ds_rim_nodes(g,a,b,c,best,ceiling);}
        k=k+1;b=c;
    }
    // Corners already supplied their own impulses. The strongest point
    // can drift towards the other as the scan progresses, so check again.
    if load64(best+32)>cornerDepth {
        ds_ground_impulse(arena,i,load64(best+40),load64(best+48),load64(best+56),load64(best+32));
    }
    if load64(best)>cornerDepth {
        let dx=load64(best+40)-load64(best+8);let dz=load64(best+56)-load64(best+24);
        if dx*dx+dz*dz>=750*750 {
            ds_ground_impulse(arena,i,load64(best+8),load64(best+16),load64(best+24),load64(best));
        }
    }
}
fn destruction_ground_contacts(arena,i){
    if !destruction_shape(arena,i) {return 0;}
    let g=destruction_surface(arena);
    let s=ds_state(arena,i);
    let before=load64(destruction_physics(arena)+24);
    if load64(s+88)>681+destruction_peak(g) {return 0;}
    let ceiling=ds_ceiling(g,s);
    if load64(s+88)>ceiling {return 0;}
    let p=ds_shape(arena,i);
    let v=ds_point(arena,i,0);let end=ds_point(arena,i,load64(p));let gap=load64(arena+64);
    while v<end {
        let x=game_x(v);let y=game_y(v);let z=game_z(v);
        let d= -2;
        if y<=ceiling {
            d=destruction_height(g,x,z)-y;
            if d>= -1 {ds_ground_impulse(arena,i,x,y,z,d);}
        }
        store64(gap,d);gap=gap+8;v=v+24;
    }
    if ds_over_soil(g,s) {
        let j=0;
        while j<load64(p+8) {
            if game_y(ds_plane(arena,i,j))<0 {ds_rim_contact(arena,i,destruction_face(p,j),ph_scratch(destruction_physics(arena))+64,ceiling);}
            j=j+1;
        }
    }
    return load64(destruction_physics(arena)+24)-before;
}
