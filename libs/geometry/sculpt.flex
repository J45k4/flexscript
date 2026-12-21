// Nondestructive spherical brushes. Smoothing reads all six neighbours from
// the previous grid, so traversal order cannot bias a stroke.
import "voxel.flex";

fn gx_brush_mean(v,i,j,k,p) {
    let sum=0;let nearest=geo_grid_band(v);let m=0;let t=0;
    while t<6 {
        let dx=(t==0)-(t==1);let dy=(t==2)-(t==3);let dz=(t==4)-(t==5);
        let d=gx_voxel(v,i+dx,j+dy,k+dz,p);
        if d<nearest {nearest=d;m=load64(p);}sum=sum+d;t=t+1;
    }
    store64(p,m);return gx_round(sum,6);
}
fn gx_brush_sample(ctx,i,j,k,p) {
    let v=load64(ctx);let step=load64(v+8);let band=load64(v+16);
    let kind=load64(ctx+8);let radius=load64(ctx+40);let strength=load64(ctx+48);let material=load64(ctx+56);
    if !gx_grid_index(v,i,j,k) {return gx_pair(p,band,0,band);}
    let dist=gx_len(i*step-load64(ctx+16),j*step-load64(ctx+24),k*step-load64(ctx+32));
    let d=gx_voxel(v,i,j,k,p+8);let m=load64(p+8);
    if kind==10 || kind==12 {
        let brush=dist-radius;if kind==12 {brush= -brush;}
        if (kind==10 && brush<d) || (kind==12 && brush>d) {m=material;}
        d=gx_combine(kind,d,brush,strength);
        // A smooth union can enter the active band before the brush wins.
        if !m && d<band {m=material;}
    }else if dist<=radius {
        if kind==1 && m {m=material;}
        if kind==2 {
            let mean=gx_brush_mean(v,i,j,k,p+8);
            if !m {m=load64(p+8);}
            let weight=gx_round((radius-dist)*strength,radius);
            d=d+gx_round((mean-d)*weight,65536);
        }
        if kind==3 && m {d=d-gx_round((radius-dist)*strength,radius);}
    }
    return gx_pair(p,d,m,band);
}
fn gx_brush_region(ctx,out,lx,ly,lz,hx,hy,hz) {
    let v=load64(ctx);let b=load64(v+40);
    while b {
        let x=load64(b);let y=load64(b+8);let z=load64(b+16);
        if x<lx || x>hx || y<ly || y>hy || z<lz || z>hz {
            if !gx_copy_brick(out,b) {return 0;}
        }
        b=load64(b+32);
    }
    let z=lz;
    while z<=hz {
        let y=ly;while y<=hy {
            let x=lx;while x<=hx {
                let t=0;while t<64 {
                    gx_brush_sample(ctx,x*4+(t&3),y*4+((t>>2)&3),z*4+(t>>4),ctx+64+16*t);
                    t=t+1;
                }
                if !gx_pack_brick(out,x,y,z,ctx+64) {return 0;}
                x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    return 1;
}
fn gx_brush(v,kind,x,y,z,r,strength,material) {
    if !v || !gx_xyz_ok(x,y,z) || !gx_size(r) || !gx_coord(strength) || material<1 {return 0;}
    let step=geo_grid_step(v);let band=geo_grid_band(v);let reach=r;
    if kind==10 || kind==12 {
        if strength<0 || strength>band {return 0;}reach=reach+band+strength;
    }
    if kind==2 && (strength<0 || strength>65536) {return 0;}
    if kind==3 && gx_abs(strength)>band {return 0;}
    let lx=gx_floor(gx_max(-268435456,x-reach),step)>>2;let hx=gx_floor(gx_min(268435456,x+reach),step)>>2;
    let ly=gx_floor(gx_max(-268435456,y-reach),step)>>2;let hy=gx_floor(gx_min(268435456,y+reach),step)>>2;
    let lz=gx_floor(gx_max(-268435456,z-reach),step)>>2;let hz=gx_floor(gx_min(268435456,z+reach),step)>>2;
    if hx-lx>64 || hy-ly>64 || hz-lz>64 || (hx-lx+1)*(hy-ly+1)*(hz-lz+1)>262144 {return 0;}
    let out=geo_grid_new(step,band);if !out {return 0;}
    let ctx=gx_take(load64(out),1088);if !ctx {return geo_grid_free(out);}
    store64(ctx,v);store64(ctx+8,kind);gx_xyz(ctx+16,x,y,z);gx_xyz(ctx+40,r,strength,material);
    if !gx_brush_region(ctx,out,lx,ly,lz,hx,hy,hz) {return geo_grid_free(out);}
    return out;
}
fn geo_brush_add(v,x,y,z,r,blend,material) {return gx_brush(v,10,x,y,z,r,blend,material);}
fn geo_brush_cut(v,x,y,z,r,blend,material) {return gx_brush(v,12,x,y,z,r,blend,material);}
fn geo_brush_paint(v,x,y,z,r,material) {return gx_brush(v,1,x,y,z,r,0,material);}
fn geo_brush_smooth(v,x,y,z,r,strength) {return gx_brush(v,2,x,y,z,r,strength,1);}
fn geo_brush_inflate(v,x,y,z,r,amount) {return gx_brush(v,3,x,y,z,r,amount,1);}
