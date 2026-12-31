import "../replay.flex";
import "../scene.flex";
import "../spatial-audio.flex";

// A square deformable patch, +Y up, millimetres. A fine cell is 200 mm.
// Each vertex packs signed height, exposed soil and compaction into RGBA8.
// A 32-cell tile mask and dirty row span allow incremental GPU updates.
// The wave grid has one node per eight cells. Displacement and velocity
// are transient. A cleared field retains all of its allocated storage.
fn destruction_ground(cells,x0,z0){
    if cells<32 || cells>1024 || cells%32 || game_abs(x0)>100000000 || game_abs(z0)>100000000 {return 0;}
    let g=gr_zero(alloc(144),144);
    let stride=cells/8+1;let count=stride*stride;
    game_vector(g,cells,x0,z0);
    store64(g+24,alloc((cells+1)*(cells+1)*4));
    store64(g+32,alloc(count*8));store64(g+40,alloc(cells*cells/1024));
    store64(g+72,alloc(count*8));store64(g+80,alloc(count*8));
    store64(g+88,alloc(count*4));store64(g+96,alloc(count));
    let j=0;
    while j<stride {
        let i=0;
        while i<stride {
            // Absorb returning waves in a lossy strip along the edge.
            let margin=game_min(game_min(i,stride-1-i),game_min(j,stride-1-j));
            let damping=game_max(0,9-margin);
            store8(load64(g+96)+i+stride*j,241-2*damping*damping);
            i=i+1;
        }
        j=j+1;
    }
    return destruction_ground_reset(g);
}
fn destruction_cells(g){return load64(g);}
fn destruction_origin_x(g){return load64(g+8);}
fn destruction_origin_z(g){return load64(g+16);}
fn destruction_heights(g){return load64(g+24);}
fn destruction_peaks(g){return load64(g+32);}
fn destruction_tiles(g){return load64(g+40);}
fn destruction_first_row(g){return load64(g+48);}
fn destruction_rows(g){return game_max(0,load64(g+56)-load64(g+48)+1);}
fn destruction_uploaded(g){store64(g+48,load64(g)+1);store64(g+56,-1);}
fn destruction_tile_version(g){return load64(g+64);}
fn destruction_waves(g){return load64(g+88);}
fn destruction_active(g){return load64(g+104);}
fn destruction_peak(g){return load64(g+112);}
fn destruction_wave_version(g){return load64(g+120);}
fn destruction_ground_version(g){return load64(g+128);}
fn ds_wave_clear(g,count){
    gr_zero(load64(g+88),count*4);gr_zero(load64(g+72),count*8);gr_zero(load64(g+80),count*8);
    store64(g+104,0);store64(g+112,0);
}
fn destruction_ground_reset(g){
    if !g {return 0;}
    let n=load64(g);let count=(n/8+1)*(n/8+1);
    gr_zero(load64(g+24),(n+1)*(n+1)*4);
    gr_zero(load64(g+32),count*8);gr_zero(load64(g+40),n*n/1024);
    store64(g+48,0);store64(g+56,n);store64(g+64,load64(g+64)+1);
    ds_wave_clear(g,count);store64(g+120,load64(g+120)+1);
    store64(g+128,load64(g+128)+1);store64(g+136,load64(g+136)+1);
    return g;
}
fn ds_row_change(g,first,last){
    store64(g+48,game_min(load64(g+48),first));store64(g+56,game_max(load64(g+56),last));
    store64(g+128,load64(g+128)+1);
}
fn ds_ground_change(g,x0,z0,x1,z1){
    let tiles=load64(g+40);let stride=load64(g)/32;
    let tz=(z0-1)/32;let changed=0;
    while tz<=(z1+1)/32 {
        let tx=(x0-1)/32;
        while tx<=(x1+1)/32 {
            let mark=tiles+tz*stride+tx;
            if !load8(mark) {store8(mark,1);changed=1;}
            tx=tx+1;
        }
        tz=tz+1;
    }
    if changed {store64(g+64,load64(g+64)+1);}
    ds_row_change(g,z0,z1);
}
fn ds_node(g,i,j){return load64(g+24)+4*(i+(load64(g)+1)*j);}
fn destruction_node(g,i,j){
    if !g || i<0 || j<0 || i>load64(g) || j>load64(g) {return 0;}
    return ds_node(g,i,j);
}
// Exact floor(mm/200) across the entire patch, for nonnegative distances.
fn destruction_index_mm(mm){return (mm*21474837)>>32;}
// Match the diagonal shared by render triangles and convex contacts.
fn ds_interpolate(c,row,u,v,spacing){
    if u+v<=spacing {
        return (sa_s16(c)*(spacing-u-v)+sa_s16(c+4)*u+sa_s16(c+row)*v)/spacing;
    }
    return (sa_s16(c+row+4)*(u+v-spacing)+sa_s16(c+row)*(spacing-u)+sa_s16(c+4)*(spacing-v))/spacing;
}
fn destruction_soil(g,x,z){
    let a=x-load64(g+8);let b=z-load64(g+16);let span=load64(g)*200;
    if a<0 || b<0 || a>=span || b>=span {return 0;}
    let i=destruction_index_mm(a);let j=destruction_index_mm(b);
    return ds_interpolate(ds_node(g,i,j),(load64(g)+1)*4,a-i*200,b-j*200,200);
}
fn ds_sample_wave(g,x,z,channel){
    if !destruction_peak(g) {return 0;}
    let a=x-load64(g+8);let b=z-load64(g+16);let span=load64(g)*200;
    if a<0 || b<0 || a>=span || b>=span {return 0;}
    let i=destruction_index_mm(a)>>3;let j=destruction_index_mm(b)>>3;let stride=load64(g)/8+1;
    return ds_interpolate(load64(g+88)+4*(i+j*stride)+channel,stride*4,a-i*1600,b-j*1600,1600);
}
fn destruction_offset(g,x,z){return ds_sample_wave(g,x,z,0)/10;}
fn destruction_velocity(g,x,z){return ds_sample_wave(g,x,z,2);}
fn destruction_height(g,x,z){
    let h=destruction_soil(g,x,z);
    if destruction_peak(g) {h=h+destruction_offset(g,x,z);}
    return h;
}

// Inject a downward change of momentum into a smooth patch. Editing
// previous displacement changes velocity without moving distant nodes.
fn destruction_kick(g,x,z,spread,speed){
    if !g || speed<=0 || speed>1000000 {return 0;}
    let stride=load64(g)/8+1;let waveNow=load64(g+72);let wavePrev=load64(g+80);let hit=0;
    let a=x-load64(g+8);let b=z-load64(g+16);
    let r=game_clamp(spread,2350,8000);let r2=r*r;
    let x0=game_max(1,(a-r)/1600);let x1=game_min(stride-2,(a+r)/1600);
    let z0=game_max(1,(b-r)/1600);let z1=game_min(stride-2,(b+r)/1600);
    let j=z0;
    while j<=z1 {
        let i=x0;let v=j*1600-b;
        while i<=x1 {
            let u=i*1600-a;let gap=r2-u*u-v*v;
            if gap>0 {
                let k=(i+j*stride)*8;
                let weight=gap*1000/r2;
                let impulse=speed*weight*weight/60000;
                let value=load64(wavePrev+k)+impulse;
                store64(wavePrev+k,game_min(value,load64(waveNow+k)+125000));
                hit=1;
            }
            i=i+1;
        }
        j=j+1;
    }
    if hit {store64(g+104,1);}
    return hit;
}
// 60 Hz damped wave equation with a nine-point Laplacian and a gentle
// restoring force from the substrate. Courant number squared = 3/8.
// A stationary field costs nothing and the last sub-mm tail clears exactly.
fn destruction_step_ground(g){
    if !g || !destruction_active(g) {return 0;}
    let stride=load64(g)/8+1;let row=stride*8;
    let waveNow=load64(g+72);let wavePrev=load64(g+80);
    let wavePixels=load64(g+88);let waveLoss=load64(g+96);
    let peak=0;let moving=0;let j=1;
    while j<stride-1 {
        let index=j*stride+1;let end=index+stride-2;
        while index<end {
            let p=waveNow+index*8;let q=wavePrev+index*8;
            let h=load64(p);let before=load64(q);
            let near=load64(p-8)+load64(p+8)+load64(p-row)+load64(p+row);
            let diag=load64(p-row-8)+load64(p-row+8)+load64(p+row-8)+load64(p+row+8);
            let accel=(near*4+diag-20*h)/16-h/24;
            let next=game_clamp(h+accel+(h-before)*load8(waveLoss+index)/256,-135000,135000);
            store64(q,next);
            // After a node crosses zero, clear its last nonzero speed too.
            if next || h || before {
                peak=game_max(peak,game_abs(next));
                moving=game_max(moving,game_abs(next-h));
                game_short(wavePixels+index*4,next/100);
                game_short(wavePixels+index*4+2,(next-h)*60/1000);
            }
            index=index+1;
        }
        j=j+1;
    }
    store64(g+72,wavePrev);store64(g+80,waveNow);
    store64(g+120,load64(g+120)+1);store64(g+112,(peak+999)/1000);
    if peak<420 && moving<200 {ds_wave_clear(g,stride*stride);}
    return destruction_peak(g);
}
