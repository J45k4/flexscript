// Fixed shutters for a variable-topology surface. Each exposure uses the
// actual solver mesh at its own time. There is no vertex interpolation.
import "../../libs/assets/import.flex";
import "../../libs/cinema/cinema.flex";
import "solver.flex";

// Three independent layers per pose, optionally three poses per shutter.
// Index zero is always the centre. The cache owns all its mappings.
fn tide_read_layers(cache,dir) {
    store64(cache,asset_abc_reader(h_join(dir,"water.abc")));
    store64(cache+8,asset_abc_reader(h_join(dir,"grains.abc")));
    store64(cache+16,asset_abc_reader(h_join(dir,"silk.abc")));return 1;
}
fn tide_cache_close(cache) {
    if !cache {return 0;}
    let i=0;while i<9 {asset_abc_drop(load64(cache+8*i));i=i+1;}
    return ax_drop(cache,72);
}
fn tide_cache_open(dir,blur) {
    if !dir || !load8(dir) {return 0;}
    let c=alloc(72);if c<=0 {return 0;}
    tide_read_layers(c,dir);let n=3;
    if blur {
        tide_read_layers(c+24,h_join(dir,"open"));
        tide_read_layers(c+48,h_join(dir,"close"));n=9;
    }
    let frames=asset_abc_frames(load64(c));let fps=asset_abc_fps(load64(c));let i=0;
    while i<n {
        let r=load64(c+i*8);
        if !r || asset_abc_frames(r)!=frames || asset_abc_fps(r)!=fps {return tide_cache_close(c);}
        i=i+1;
    }
    return c;
}
// The expanded mesh of each round grain begins on the south pole and
// ends with a triangle including the north pole. Restore the exact
// analytic primitive used by the live simulation, keeping IDs and radii.
fn tide_grain_pose(a,i,p) {
    if asset_count(a)!=504*64 || i<0 || i>=504 {return 0;}
    let south=asset_triangle(a,i*64);let north=asset_triangle(a,i*64+63)+24;
    let d=load64(north+8)-load64(south+8);let id=load64(south+72);
    if d<2 || d%2 || d>2048 || load64(south)!=load64(north) || load64(south+16)!=load64(north+16) ||
        id<1 || id>2 || load64(north+48)!=id {return 0;}
    let j=0;while j<24 {
        if ax_abs(load64(south+j))>8*65536 {return 0;}j=j+8;
    }
    ax_xyz(p,load64(south),load64(south+8)+d/2,load64(south+16));
    store64(p+24,d/2);store64(p+32,id);return p;
}
fn tide_cached_grains(w,layers,frame,first) {
    let r=load64(layers+8);let a=asset_abc_snapshot(r,frame);let prior=0;
    if frame {prior=asset_abc_snapshot(r,frame-1);}
    h_assert(a && (!frame || prior),"read grain sample");
    let mark=h_mark();let pose=h_take(40);let old=h_take(40);let i=0;
    while i<504 {
        h_assert(tide_grain_pose(a,i,pose),"grain poles");
        let o=scene_sphere(w,first+load64(pose+32)-1,load64(pose),load64(pose+8),load64(pose+16),load64(pose+24));
        // Particle serial 1 is the collider. Grain serials start at 2.
        h_assert(scene_id(o,81002+i),"cached grain");
        if prior {
            h_assert(tide_grain_pose(prior,i,old) && load64(pose+24)==load64(old+24) &&
                load64(pose+32)==load64(old+32),"grain correspondence");
            sc_words(o+208,old,24);
        }
        i=i+1;
    }
    h_reset(mark);asset_free(prior);asset_free(a);return 1;
}
// The lens rail is keyed in simulation milliseconds. Changing the
// presentation rate leaves its relationship to the spray unchanged.
fn tide_lens_key(q,t,x,y,z,u,v,a,roll,lens,focus,fstop) {
    h_assert(cine_rig_key(q,0,t,tide_q(x),tide_q(y),tide_q(z),tide_q(u),tide_q(v),tide_q(a),
        roll*1000,lens,tide_q(focus),fstop),"Tidekeeper lens");return 1;
}
fn tide_rail() {
    let q=cine_sequence(CINE_RIG_CHANNELS,12,1);h_assert(q && cine_cut(q,0,501,0,0,501,-1),"lens rail");
    tide_lens_key(q,0,-475,2410,2100,-62,321,0,163,39400,2910,291000);
    tide_lens_key(q,82,-496,1390,2670,-44,359,0,98,45700,2820,318000);
    tide_lens_key(q,168,-406,794,2980,-15,396,0,22,53100,2880,347000);
    tide_lens_key(q,232,-88,715,2960,0,399,0,-5,56300,2820,348000);
    tide_lens_key(q,323,556,844,2550,22,410,0,-58,66900,2480,265000);
    tide_lens_key(q,414,968,928,2120,32,425,12,-92,80000,2175,226000);
    tide_lens_key(q,500,1090,967,1940,35,444,16,-105,85400,2090,211000);
    return q;
}
