// End-to-end flight recording. Run two actual 120 Hz control ticks per
// picture. Restart the course on completion, change cameras each lap and
// keep world animation, video, audio and replay clocks running continuously.
import "lib/video_bench.flex";
import "../examples/orbit/capture.flex";
import "../examples/orbit/take.flex";
import "../libs/render/rdna.flex";

// Linux reports CPU time, runnable time waiting for a CPU and slice count.
// Read the producer's counters only at the two ends of the timed interval.
// Some systems omit /proc or disable scheduler accounting.
fn vbg_sched(buf) {
    let fd=syscall(2,"/proc/thread-self/schedstat",0,0,0,0,0);if fd<0 {return 0;}
    let n=syscall(0,fd,buf,128,0,0,0);syscall(3,fd,0,0,0,0,0);
    let i=0;let j=0;
    while j<2 {
        while i<n && load8(buf+i)==32 {i=i+1;}
        let start=i;
        while i<n && load8(buf+i)>=48 && load8(buf+i)<=57 {i=i+1;}
        if i==start || i>=n || load8(buf+i)!=32 {return 0;}
        store8(buf+i,0);store64(buf+128+j*8,h_number(buf+start));
        j=j+1;i=i+1;
    }
    return 1;
}
fn vbg_report(name,times,n) {
    let total=0;let peak=0;let i=0;
    while i<n {
        let t=load64(times+i*8);total=total+t;
        if t>peak {peak=t;}i=i+1;
    }
    h_print(1,h_cat3("\n  ",name,h_cat(" mean us=",h_int(total/n))));
    h_print(1,h_cat3("  p99 us=",h_int(veb_p99(times,n,peak*1000)),h_cat("  peak us=",h_int(peak))));
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let path=b_option(argc,argv,"--capture",0);let dir=b_option(argc,argv,"--kernels","build/orbit/");
    let frames=orb_arg(argc,argv,"--frames","3600");let quality=orb_arg(argc,argv,"--quality","1");
    let w=orb_arg(argc,argv,"--width","1920");let h=orb_arg(argc,argv,"--height","1080");
    let paced=!orb_flag(argc,argv,"--unpaced");let direct=!orb_flag(argc,argv,"--copy");
    h_assert(vid_mp4_suffix(path) && orb_device_requested(argc,argv) && orb_arg(argc,argv,"--async","3"),
             "bench-video-game --capture FILE.mp4 --encoder rdna|vcn [--async N] [--copy] [--unpaced]");
    h_assert(w>=520 && h>=260 && w<=4096 && h<=4096 && !((w|h)&1) && frames>=1 && frames<=1000000 &&
             quality<=2,"invalid flight recording settings");
    if !hsa_open() {h_die(hsa_error());}
    let d=rdna_create(dir,RDNA_PREVIEW);let world=orbit_world();
    h_assert(d && world,"renderer and world");
    let show=orbit_new(dir,quality,32);let s=pilot_create();
    let movie=orb_record_open(argc,argv,dir,path,w,h,60,1,0,1,1);
    h_assert(movie && load64(movie+24),"device surface recording options, files or kernels");
    let a=load64(movie+8);let i=0;let laps=0;let busy=0;let late=0;let behind=0;
    let times=h_take(32*frames);let draw=times+frames*8;let submit=draw+frames*8;let total=submit+frames*8;
    let clock=h_take(16);let borrowed=0;let sched=h_take(288);let measured=vbg_sched(sched);
    let start=veb_now(clock);
    while i<frames {
        if i && paced {veb_wait(clock,start+i*1000000000/60);}
        let before=veb_now(clock);
        if pilot_state(s) {pilot_reset(s);}
        pilot_auto(s);pilot_auto(s);
        let t=(i+1)*1000/60;
        pilot_scene_at(s,show,world,quality,s,t,t,laps%3);
        let scene=veb_now(clock);
        let dst=0;if direct {dst=orb_record_target(movie);}
        let pixels=0;if dst {borrowed=borrowed+1;}
        if orb_record_hdr(movie) {
            if dst {pixels=rdna_draw_linear_into(d,world,w,h,0,dst,w*h*8);}
            else {pixels=rdna_draw_linear_surface(d,world,w,h,0);}
        }else if dst {
            pixels=rdna_draw_into(d,world,w,h,dst,w*h*4);
        }else {pixels=rdna_draw_surface(d,world,w,h);}
        let rendered=veb_now(clock);
        if !pixels || !orb_record_picture(movie,pixels,1) || pilot_state(s)<0 {
            orb_record_abort(movie);h_die("render, capture or flight failure");
        }
        let now=veb_now(clock);let pending=video_async_pending(a);
        if pending>busy {busy=pending;}
        store64(times+i*8,(scene-before)/1000);store64(draw+i*8,(rendered-scene)/1000);
        store64(submit+i*8,(now-rendered)/1000);store64(total+i*8,(now-before)/1000);i=i+1;
        if pilot_state(s) {laps=laps+1;}
        let deadline=start+i*1000000000/60;
        if paced && now>deadline {
            late=late+1;if before>deadline {behind=behind+1;}
        }
    }
    let submitted=veb_now(clock);let count=video_async_accepted(a);
    h_assert(orb_record_close(movie) && count==frames,"drain, replay or publication");
    let end=veb_now(clock);let ns=end-start;
    measured=measured && vbg_sched(sched+144);
    h_print(1,h_cat3(hsa_device_name(),"  ",h_cat3(h_int(w),"x",h_int(h))));
    h_print(1,h_cat3("  frames=",h_int(frames),h_cat("  complete laps=",h_int(laps))));
    h_print(1,h_cat3("\n  frames/s=",veb_fps(frames,ns),h_cat("  total us=",h_int(ns/1000))));
    h_print(1,h_cat("  drain+close us=",h_int((end-submitted)/1000)));
    h_print(1,h_cat3("\n  direct frames=",h_int(borrowed),h_cat("  copied frames=",h_int(frames-borrowed))));
    h_print(1,h_cat("  peak pending=",h_int(busy)));
    vbg_report("tick+scene",times,frames);vbg_report("target+draw",draw,frames);
    vbg_report("submit",submit,frames);vbg_report("tick+draw+submit",total,frames);
    if measured {
        h_print(1,h_cat("\n  producer CPU us=",h_int((load64(sched+272)-load64(sched+128))/1000)));
        h_print(1,h_cat("  runnable wait us=",h_int((load64(sched+280)-load64(sched+136))/1000)));
    }
    if paced {h_print(1,h_cat3("\n  missed 60 Hz producer deadlines=",h_int(late),h_cat("  already late=",h_int(behind))));}
    veb_check(path,frames,orb_arg(argc,argv,"--bitrate","0"),b_option(argc,argv,"--audio",0));h_print(1,"\n");
    pilot_close(s);orbit_close(show);scene_drop(world);rdna_destroy(d);return hsa_close();
}
