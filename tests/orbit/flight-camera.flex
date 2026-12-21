import "../../examples/orbit/take.flex";

// Independently clip the eye-to-ship segment to a conservative envelope of
// each physical ring. Squared radius is convex on that interval, so checking
// both endpoints also bounds every point between them.
fn trial_clearance(cam,s,x,y,z) {
    let ex=load64(cam);let ey=load64(cam+8);let ez=load64(cam+16);
    let near=gas_min(z,ez);let far=gas_max(z,ez);let m=mm(10000);let i=0;
    while i<PILOT_GATES {
        let g=pilot_gate(s,i);let gz=mm(load64(g+16));
        let half=mm(165);let radius=mm(load64(g+24)-80);
        if i==1 {half=mm(435);radius=mm(2900);}
        let a=gas_max(near,gz-half);let b=gas_min(far,gz+half);
        if a<=b {
            let j=0;
            while j<2 {
                let at=a;if j {at=b;}
                let t=j*65536;if ez!=z {t=(at-z)*65536/(ez-z);}
                let dx=x-mm(load64(g))+((ex-x)*t>>16);
                let dy=y-mm(load64(g+8))+((ey-y)*t>>16);
                m=gas_min(m,radius-sc_length(dx,dy,0));j=j+1;
            }
        }
        i=i+1;
    }
    return m;
}
fn trial_test(take,rig) {
    let s=pilot_create();let cam=cine_camera();let prev=cine_camera();
    let clearance=mm(5000);let nearest=mm(5000);let swing=0;let ms=0;
    while ms*120<=load64(take+8)*1000 {
        let t=pilot_take_sample(s,take,ms*1000);
        h_assert(pilot_local_view(cam,s,rig,t),"camera pose");
        let x=mm(load64(s)/120);let y=mm(load64(s+8)/120);let z=mm(load64(s+16)/120);
        clearance=gas_min(clearance,trial_clearance(cam,s,x,y,z));
        nearest=gas_min(nearest,sc_length(load64(cam)-x,load64(cam+8)-y,load64(cam+16)-z));
        let distance=load64(cam+104);
        let tx=load64(cam)+(load64(cam+72)*distance>>16);
        let ty=load64(cam+8)+(load64(cam+80)*distance>>16);
        let tz=load64(cam+16)+(load64(cam+88)*distance>>16);
        clearance=gas_min(clearance,trial_clearance(cam,s,tx,ty,tz));
        if ms%42==0 {
            if ms {
                swing=gas_max(swing,sc_length(load64(cam+72)-load64(prev+72),
                      load64(cam+80)-load64(prev+80),load64(cam+88)-load64(prev+88)));
            }
            sc_words(prev,cam,120);
        }
        ms=ms+1;
    }
    h_print(1,h_cat3("Rig ",h_int(rig),h_cat3(" clearance mm ",h_int(clearance*1000/65536),
        h_cat3(", nearest ship mm ",h_int(nearest*1000/65536),h_cat3(", turn chord Q16 ",h_int(swing),"\n")))));
    h_assert(clearance>mm(100) && nearest>mm(800) && swing<7000,"obstruction or abrupt camera pan");
    cine_camera_free(prev);cine_camera_free(cam);pilot_close(s);return 1;
}
fn main() {
    let s=pilot_create();let r=pilot_recorder();
    while !pilot_state(s) {pilot_auto(s);h_assert(pilot_record_step(r,s),"record");}
    h_assert(pilot_checkpoints(s)==8,"complete trial");
    let take=pilot_take_decode(game_replay_bytes(r),game_replay_size(r));h_assert(take,"verify");
    let i=0;while i<3 {trial_test(take,i);i=i+1;}
    pilot_take_close(take);pilot_record_close(r);pilot_close(s);return 0;
}
