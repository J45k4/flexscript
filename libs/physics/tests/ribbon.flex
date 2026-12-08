import "../native/ribbon.flex";

fn ribbon_word(n,d) { return gpu_f32_pack(f64_div(f64_from_i64(n),f64_from_i64(d))); }

fn ribbon_world(ids,folded) {
    let world=ph_world(8,0,16,0);
    ph_settings(world,ribbon_word(1,1000),12,0,0);
    let i=0;
    while i<4 {
        let body=ph_body_add(world,1,ribbon_word(3*i,100),0,ribbon_word(15,100),
            ribbon_word(3,1000),ribbon_word(1,1000000),ribbon_word(1,1000000),ribbon_word(1,1000000));
        store64(ids+8*i,body);
        i=i+1;
    }
    let chain=rc_chain(world,ids,4,ribbon_word(120,1),ribbon_word(30,1),ribbon_word(1,10),
                       ribbon_word(12,1000),ribbon_word(2,1000));
    rc_folded_shear(chain,folded);
    let b=ph_body(world,2);
    store64(b+16,ribbon_word(4,1000));
    store64(b+144,ribbon_word(1,1000));
    store64(b+168,ribbon_word(1,10000));
    if folded { ph_body_quaternion(world,2,0,0,ribbon_word(996,1000),ribbon_word(9,100)); }
    return chain;
}

fn check_ribbon(path,folded) {
    let backend=rc_native_open(path);
    h_assert(backend,"native ribbon backend unavailable");
    let ids=alloc(32);
    let portable=ribbon_world(ids,folded);
    let native=ribbon_world(ids,folded);
    let a=load64(portable); let b=load64(native);
    let count=0;
    while count<50 {
        h_assert(rc_step(portable),"portable ribbon step failed");
        h_assert(rc_native_step_group(backend,native+72,1),"native ribbon step failed");
        let i=0;
        while i<4 {
            let x=ph_body(a,i); let y=ph_body(b,i);
            let offset=8;
            while offset<=104 {
                h_assert(load64(x+offset)==load64(y+offset),"native and portable ribbon trajectory mismatch");
                offset=offset+8;
            }
            i=i+1;
        }
        count=count+1;
    }
    let body=ph_body(a,2);
    h_assert(load64(body+16)!=ribbon_word(4,1000),"ribbon did not react to load");
    h_assert(load64(body+144)==ribbon_word(1,1000) && load64(body+168)==ribbon_word(1,10000),
             "ribbon did not restore caller forces");
    rc_folded_shear(native,1-folded);
    h_assert(!rc_native_step_group(backend,native+72,1),"native backend accepted another shear mode");
    rc_close(native); rc_close(portable);
    ph_world_close(b); ph_world_close(a);
    rc_native_close(backend);
    syscall(11,ids,32,0,0,0,0);
}

fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==3,"expected standard and folded native ribbon paths");
    check_ribbon(load64(argv+8),0);
    check_ribbon(load64(argv+16),1);
    return 0;
}
