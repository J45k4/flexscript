import "../hip.flex";
import "../../../lib/hip-graphs.flex";

fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==2,"expected a physics kernel code object");
    let context=hip_context_device(0);
    h_assert(context,hip_error());
    let module=hip_module(h_read(load64(argv+8)));
    h_assert(module,hip_error());
    let initial=ph_world(8,8,64,1);
    ph_box_body(initial,0,0,0,0xbf000000,0,0x40000000,0x40000000,0x3f000000);
    ph_box_body(initial,1,0,0,0x3f000000,0x3f800000,0x3e000000,0x3e000000,0x3e000000);
    let stride=load64(initial+112);
    let normal=ph_device_create(module,initial,1,stride);
    let replay=ph_device_create(module,initial,1,stride);
    let expected=alloc(stride); let actual=alloc(stride);
    let stage_words=alloc(128); let stages=alloc(96);
    h_zero(stage_words,128);
    let i=0;
    while i<2 {
        let args=stage_words+i*64;
        store64(args,stride);
        store64(args+8,i+1);
        store64(args+16,load64(replay+56));
        let stage=stages+i*48;
        store64(stage,module);
        store64(stage+8,load64(replay));
        store64(stage+16,0);
        store64(stage+24,64);
        store64(stage+32,load64(replay+48));
        store64(stage+40,args);
        i=i+1;
    }
    let stream=hip_stream();
    h_assert(stream,hip_error());
    h_assert(!hip_graph_capture_repeat(stream,stages,0,3),"empty stage table accepted");
    let graph=hip_graph_capture_repeat(stream,stages,2,3);
    h_assert(graph,hip_error());
    h_assert(!load64(load64(replay+48)+64),"capture did not restore requested stream");
    i=0;
    while i<2 {
        ph_hip_check(hip_graph_launch(graph,stream));
        i=i+1;
    }
    ph_hip_check(hip_stream_wait(stream));
    ph_hip_check(ph_device_advance(normal,18));
    ph_hip_check(ph_device_read(normal,expected));
    ph_hip_check(ph_device_read(replay,actual));
    h_assert(!load64(actual+192) && !load64(expected+192),"GPU rollout fault");
    let offset=8;
    while offset<=104 {
        h_assert(load64(ph_body(expected,1)+offset)==load64(ph_body(actual,1)+offset),"graph physics diverged");
        offset=offset+8;
    }
    ph_hip_check(hip_graph_instance_close(graph));
    ph_hip_check(hip_stream_close(stream));
    ph_device_close(replay); ph_device_close(normal); ph_world_close(initial);
    ph_hip_check(hip_unload(module)); ph_hip_check(hip_close(context));
    return 0;
}
