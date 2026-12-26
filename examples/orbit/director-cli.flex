import "director-render.flex";

fn director_help() {
    h_print(1,"Orbit replay director\n");
    h_print(1,"  director --flight FILE.fxrp [--highlights] [--save-edit FILE.cine] [--list]\n");
    h_print(1,"  director --flight FILE.fxrp [--edit FILE.cine] --capture FILE.mp4 [--preset hd]\n");
    h_print(1,"  [--cut N] [--rig chase|wing|orbit|crane|lead] [--speed 20..400]\n");
    h_print(1,"  Cut numbers start at 1. Omit --cut to change every shot. Speed is a percentage.\n");
    h_print(1,"  --preset draft|hd|film|4k  --width W --height H --samples N --depth N\n");
    h_print(1,"  --quality 0..2 --fps 24 --shutter 180 --start FRAME --frames COUNT\n");
    h_print(1,"  --denoise 0..5 --variance --exposure 4096 --spectral --no-lighting\n");
    h_print(1,"  --kernels DIR/ --impact DIR --impact-grid N --preload-impact\n");
    h_print(1,"  --encoder cpu|rdna|vcn --device NODE --codec h264|high|hevc|hevc10|av1 --qp 19 --keyint 48 --async 3\n");
    h_print(1,"  --bitrate BPS --bframes N --fragment N --silent | --audio WAV --audio-bitrate BPS\n");
    return 0;
}
fn director_option(name) {
    if !h_starts(name,"--") || h_has(name," ") {return 0;}
    let k=h_cat3(" ",name," ");
    if h_has(" --highlights --list --variance --spectral --no-lighting --silent --preload-impact --rdna-encode ",k) {return 1;}
    if h_has(" --flight --capture --edit --save-edit --cut --rig --speed --preset --kernels --width --height ",k) ||
       h_has(" --samples --depth --denoise --exposure --quality --shutter --fps --start --frames --impact --impact-grid ",k) ||
       h_has(" --encoder --device --codec --qp --keyint --bitrate --async --bframes --fragment --audio --audio-bitrate ",k) {return 2;}
    return 0;
}
fn director_options(argc,argv) {
    let i=1;
    while i<argc {
        let name=load64(argv+i*8);let args=director_option(name);
        h_assert(args,h_cat("unknown director option ",name));
        if args==2 {
            h_assert(i+1<argc && load8(load64(argv+(i+1)*8)) && !h_starts(load64(argv+(i+1)*8),"--"),
                h_cat(name," needs a value"));
        }
        h_assert(!orb_flag(i,argv,name),h_cat("duplicate director option ",name));i=i+args;
    }
    return 1;
}
fn director_same_inode(a,b) {
    let st=h_take(288);
    return !syscall(262,-100,a,st,0,0,0) && !syscall(262,-100,b,st+144,0,0,0) &&
        load64(st)==load64(st+144) && load64(st+8)==load64(st+152);
}
fn director_same(a,b) {
    if !a || !b {return 0;}
    if h_equal(a,b) || director_same_inode(a,b) {return 1;}
    // Both destinations may be new. Compare the parent directories too,
    // so "flight.fxrp" and "./flight.fxrp" cannot clobber one another.
    let i=h_len(a);let j=h_len(b);
    while i && load8(a+i-1)!=47 {i=i-1;}
    while j && load8(b+j-1)!=47 {j=j-1;}
    return h_equal(a+i,b+j) && director_same_inode(h_dir(a),h_dir(b));
}
fn director_edit(argc,argv,src,edit) {
    let q=0;
    if edit {q=cine_load(edit);}
    else {q=director_plan(src,orb_flag(argc,argv,"--highlights"),orb_flag(argc,argv,"--impact"));}
    h_assert(director_valid(src,q),"invalid flight edit, gap or cut crossing a restart");
    let name=b_option(argc,argv,"--rig",0);let rig= -1;
    if name {rig=director_rig(name);h_assert(rig>=0,"choose chase, wing, orbit, crane or lead");}
    let speed=orb_arg(argc,argv,"--speed","0");let cut=orb_arg(argc,argv,"--cut","0");
    h_assert(speed || !orb_flag(argc,argv,"--speed"),"speed is 20..400 percent");
    h_assert(!orb_flag(argc,argv,"--cut") || (cut && (name || speed)),"choose a numbered cut and --rig or --speed");
    if name || speed {
        let changed=director_recut(q,cut,rig,speed);cine_sequence_free(q);q=changed;
        h_assert(director_valid(src,q),"director cut number, speed or duration");
    }
    return q;
}
fn director_cli(argc,argv) {
    if orb_flag(argc,argv,"--help") {return director_help();}
    director_options(argc,argv);
    let flight=b_option(argc,argv,"--flight",0);let path=b_option(argc,argv,"--capture",0);
    let edit=b_option(argc,argv,"--edit",0);let save=b_option(argc,argv,"--save-edit",0);
    let audio=b_option(argc,argv,"--audio",0);let list=orb_flag(argc,argv,"--list");
    h_assert(flight && (list || save || path),"use --flight FILE.fxrp with --capture FILE.mp4, --save-edit or --list");
    h_assert((!path || vid_mp4_suffix(path)) && !director_same(path,flight) && !director_same(path,edit) &&
        !director_same(path,save) && !director_same(path,audio) && !director_same(save,flight) &&
        !director_same(save,audio),"use separate replay, edit, audio and MP4 paths");
    h_assert(!edit || !orb_flag(argc,argv,"--highlights"),"choose a saved edit or automatic highlights");
    h_assert(!orb_flag(argc,argv,"--silent") || (!audio && !orb_flag(argc,argv,"--audio-bitrate")),
        "choose --silent or audio options");
    let src=director_source_open(flight);
    h_assert(src,"invalid flight recording, retry history or simulation checksum mismatch");
    let q=director_edit(argc,argv,src,edit);let p=director_settings(argc,argv,q);
    h_assert(p,"invalid director preset, quality, timing, frame range or MP4 dimensions");
    if save {h_assert(cine_save(q,save),"cannot save director edit");}
    let fd=2;if list {fd=1;}director_list(src,q,fd);
    if path {h_assert(director_render(argc,argv,src,q,p,path),"director MP4 export failed");}
    cine_sequence_free(q);director_source_close(src);return 0;
}
