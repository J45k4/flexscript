// Headless Periapsis flight trial. Only controls cross into the simulation.
// The pilot, world, rasterizer, video encoder and frame clock all stay here.
import "../../libs/game/remote.flex";
import "../../libs/render/rdna.flex";
import "../../libs/video/remote.flex";
import "capture.flex";
import "take.flex";
import "flight-audio.flex";

global ORB_REMOTE_HEADER=48;

fn orb_remote_audio(x,track,d,s,started,fps,frame) {
    let a=video_samples_at(frame,fps,1,48000);
    let count=video_samples_at(frame+1,fps,1,48000)-a;
    return a>=0 && pilot_live_pcm(track,d,s,started,count,track) && video_export_pcm(x,track,count);
}

// Twelve little-endian words precede every independent WebSocket message.
// The initial ftyp/moov has frame 0, fps, width, height, Hz, channels and
// optional A/V window size. Each moof/mdat describes its own camera and aim.
fn orb_remote_info(b,p,s,w,width,height,started,rig,q) {
    let status=started;
    if pilot_state(s)<0 {status=2;}else if pilot_state(s)>0 {status=3;}
    bytes_store32(b,game_remote_frames(p)+1);bytes_store32(b+4,game_remote_sequence(p));
    bytes_store32(b+8,load64(s+48));bytes_store32(b+12,load64(s)/120);
    bytes_store32(b+16,load64(s+8)/120);bytes_store32(b+20,load64(s+16)/120);
    bytes_store32(b+24,load64(s+40));bytes_store32(b+28,pilot_checkpoints(s));
    bytes_store32(b+32,status);bytes_store32(b+36,rig);
    let x= -1;let y= -1;
    if status==1 {
        let g=pilot_gate(s,pilot_checkpoints(s));let root=s+128;
        sc_apply(q,root+64,mm(load64(g)),mm(load64(g+8)),mm(load64(g+16)));
        if cine_project(q,w,load64(q)+load64(root+40),load64(q+8)+load64(root+48),load64(q+16)+load64(root+56)) {
            x=gas_min(width-12,gas_max(12,width/2+(load64(q)*height>>16)));
            y=gas_min(height-12,gas_max(12,height/2-(load64(q+8)*height>>16)));
        }
    }
    bytes_store32(b+40,x);bytes_store32(b+44,y);return 1;
}
fn orb_remote_fly(server,p,x,r,converter,device,w,show,s,width,height,fps,quality,rig,track) {
    let b=video_remote_data(r);let q=h_take(24);pilot_reset(s);
    bytes_store32(b+4,fps);bytes_store32(b+8,width);bytes_store32(b+12,height);
    let sound=0;
    if track {
        bytes_store32(b+16,48000);bytes_store32(b+20,2);bytes_store32(b+24,game_remote_capacity(server));
        sound=pilot_live_voice();
    }
    if !game_remote_send(p,b,video_remote_take(r),0) {return 0;}
    let started=0;let previous=net_now();let next=previous*fps;let accumulator=0;
    let surface=0;let tick= -1;let view= -1;
    while game_remote_ready(server,(next+fps-1)/fps,1,3) {
        let now=net_now();let pressed=game_remote_pressed(p);
        if pressed&2 {rig=(rig+1)%3;}
        if pressed&1 {
            pilot_reset(s);started=1;accumulator=0;previous=now;
        }
        let dx=game_remote_x(p)*3270/100;let dy=game_remote_y(p)*3270/100;
        let boost=game_remote_buttons(p);
        if !started && (dx || dy || boost) {started=1;previous=now;}
        // Match the native game's 120 Hz physics and wall-time clamp. Skip
        // missed presentation slots. Never render a backlog after a stall.
        if started && !pilot_state(s) {
            accumulator=accumulator+gas_min(125,gas_max(0,now-previous))*120;
            while accumulator>=1000 {pilot_tick(s,dx,dy,boost);accumulator=accumulator-1000;}
        }
        previous=now;next=next+1000;
        if next<=now*fps {next=now*fps+1000;}
        if tick!=load64(s+48) || view!=rig {
            tick=load64(s+48);view=rig;let t=tick*1000/120;
            pilot_scene_at(s,show,w,quality,s,t,t,rig);
            surface=rdna_draw_surface(device,w,width,height);
        }
        if !surface {return -1;}
        if track && !orb_remote_audio(x,track,sound,s,started,fps,game_remote_frames(p)) {return -1;}
        let encoded=0;
        if converter {
            encoded=video_export_yuv(x,video_rdna_capture_yuv(converter,surface,width*height*4));
        }else {encoded=video_export_surface(x,surface,width*height*4);}
        if !encoded {return -1;}
        orb_remote_info(b,p,s,w,width,height,started,rig,q);
        let n=video_remote_take(r);if !n {return -1;}
        if !game_remote_send(p,b,n,1) {return 0;}
    }
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if orb_flag(argc,argv,"--help") {
        h_print(1,"Orbit remote play on 127.0.0.1:9049 by default\n");
        h_print(1,"  --kernels DIR  --port N  --once  --lan PRIVATE_IPV4\n");
        h_print(1,"  --encoder rdna|vcn|cpu  --device VCN_NODE  --threads CPU_LIMIT\n");
        h_print(1,"  --width W  --height H  --fps N  --bitrate BPS  --qp Q\n");
        h_print(1,"  --quality 0|1|2  --rig chase|wing|orbit  --sound\n");
        h_print(1,"Open the printed pairing link. Use only on a trusted network. Traffic is unencrypted.\n");
        return 0;
    }
    let address=b_option(argc,argv,"--lan",0);let port=orb_arg(argc,argv,"--port","9049");
    if address {h_assert(game_remote_lan(address),"--lan needs a specific private IPv4 address");}
    else {address="127.0.0.1";}
    h_assert(!port || (port>=1024 && port<=65535),"--port requires 1024..65535 or 0 for automatic assignment");
    let dir=b_option(argc,argv,"--kernels","build/orbit/");
    let width=orb_arg(argc,argv,"--width","1280");let height=orb_arg(argc,argv,"--height","720");
    let fps=orb_arg(argc,argv,"--fps","60");let quality=orb_arg(argc,argv,"--quality","1");
    let name=b_option(argc,argv,"--encoder","rdna");let node=b_option(argc,argv,"--device",0);
    let backend=orb_encoder(name);let once=orb_flag(argc,argv,"--once");
    let threads=orb_arg(argc,argv,"--threads","0");
    let qp=orb_arg(argc,argv,"--qp","25");let bps=orb_arg(argc,argv,"--bitrate","8000000");
    let rig=pilot_rig(b_option(argc,argv,"--rig","chase"));
    h_assert(!node || h_equal(name,"vcn"),"--device requires --encoder vcn");
    h_assert(!threads || (threads<=12 && h_equal(name,"cpu")),"--threads requires --encoder cpu and 0..12");
    h_assert(width>=320 && height>=180 && width<=1920 && height<=1080 && !((width|height)&1) &&
             fps>=15 && fps<=60 && quality<=2 && backend && qp<=51 && (!bps || (bps>=1000 && bps<=1000000000)),
             "invalid remote play size, frame rate, quality or encoder settings");
    let html=h_read(h_join(dir,"remote.html"));let css=h_read(h_join(dir,"remote.css"));let js=h_read(h_join(dir,"remote.js"));
    if !hsa_open() {h_die(hsa_error());}
    let arg=dir;let vcn=0;
    if h_equal(name,"vcn") {vcn=video_vcn_open(node,dir);h_assert(vcn,"VCN device");arg=vcn;}
    let device=rdna_create(dir,RDNA_PREVIEW);let w=orbit_world();
    h_assert(device && w,"game renderer and world");
    let show=orbit_new(dir,quality,32);let s=pilot_create();
    let track=0;
    if orb_flag(argc,argv,"--sound") {
        track=score_track(PILOT_EFFECT_TAIL+3200);h_assert(track,"flight effects buffer");
    }
    let server=game_remote_open(address,port,html,css,js,VIDEO_REMOTE_CAPACITY);
    h_assert(server,"remote listener, WebSocket upgrade library or pairing key");
    if track {h_assert(game_remote_window(server,(fps+2)/3+2),"remote audio window");}
    let url=game_remote_url(server);let first=1;let result=0;
    while first || !once {
        let mark=h_mark();
        let x=video_export_open(backend,arg,VIDEO_AVC,width,height,fps,1,fps,0,qp,0);
        h_assert(x && (!threads || video_export_threads(x,threads)) && (!bps || video_export_bitrate(x,bps)),
                 "remote H.264 encoder or bitrate");
        let converter=0;
        if video_export_surface_type(x)!=VIDEO_SURFACE_HSA_RGBA8 {
            converter=video_rdna_capture_open(dir,width,height);
            h_assert(converter && (video_export_caps(x)&VIDEO_CAP_YUV),"remote capture conversion");
        }
        if track {h_assert(video_export_audio(x,48000,2,160000,0),"remote AAC encoder");}
        let r=video_remote_open(x,ORB_REMOTE_HEADER);h_assert(r,"remote fMP4 stream");
        if first {
            if orb_flag(argc,argv,"--lan") {h_print(2,"Use only on a trusted LAN. Traffic and pairing are unencrypted.\n");}
            h_print(1,h_cat3("Pair at ",url,"\n"));first=0;
        }
        let p=game_remote_accept(server);let status= -1;
        if p {
            status=orb_remote_fly(server,p,x,r,converter,device,w,show,s,width,height,fps,quality,rig,track);
            h_print(2,h_cat3("Remote session closed after ",h_int(game_remote_frames(p))," pictures\n"));
        }
        game_remote_leave(server);video_export_abort(x);video_remote_close(r);video_rdna_capture_close(converter);
        h_reset(mark);
        if status<0 {h_print(2,"Remote listener, renderer or media stream failed\n");result=1;once=1;}
    }
    game_remote_close(server);score_drop(track);pilot_close(s);orbit_close(show);scene_drop(w);rdna_destroy(device);
    video_vcn_close(vcn);hsa_close();return result;
}
