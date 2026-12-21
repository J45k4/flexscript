import "io.flex";

// Job layout in bytes. 0 trusted local root. 8..96 numeric plan values
// in the order below. 104 local renderer, 112 worker ID, 120 effective
// attempt budget, 128 remaining local work limit (-1 for unlimited).
// 136..176 version 2 Orbit settings. Version 3 adds the output type at
// 184 and preserves submillisecond frame times. 192 is the Orbit version.
fn farm_fields() {
    let v=h_args("frames","width","height","samples","fps","start-ms");
    h_add(v,"runs");h_add(v,"shards");h_add(v,"steps");h_add(v,"seed");
    h_add(v,"attempts");h_add(v,"timeout-ms");
    h_add(v,"bakes");h_add(v,"grid");h_add(v,"quality");h_add(v,"shutter");
    h_add(v,"depth");h_add(v,"denoise");h_add(v,"passes");return v;
}
fn farm_field(j,i) {return j+8+i*8+32*(i>=12);}
fn farm_bakes(j) {return load64(j+136);}
fn farm_passes(j) {return load64(j+184);}
fn farm_orbit(j) {return load64(j+192);}
fn farm_defaults(root) {
    h_assert(root && load8(root),"a job directory is required");
    let j=h_zero(h_take(200),200);
    let path=h_absolute(root);let n=h_len(path);
    while n>1 && load8(path+n-1)==47 {n=n-1;}
    store64(j,h_slice(path,n));store64(j+16,1920);store64(j+24,1080);
    store64(j+32,1);store64(j+40,24);store64(j+72,96);store64(j+80,1);
    store64(j+88,3);store64(j+96,300000);store64(j+128,-1);
    store64(j+144,64);store64(j+152,1);store64(j+168,2);store64(j+176,1);
    return j;
}
fn farm_check_plan(j) {
    let frames=load64(j+8);let w=load64(j+16);let h=load64(j+24);
    let runs=load64(j+56);let shards=load64(j+64);
    h_assert(frames || runs,"plan needs --frames or --runs");
    h_assert(frames>=0 && frames<=1000000 && runs>=0 && runs<=1000000,"frames and runs must be 0..1000000");
    h_assert(w>=1 && w<=16384 && h>=1 && h<=16384 && w*h<=64000000,"invalid frame dimensions");
    h_assert(load64(j+32)>=1 && load64(j+32)<=65536,"samples must be 1..65536");
    h_assert(load64(j+40)>=1 && load64(j+40)<=1000 && load64(j+48)>=0 && load64(j+48)<=1000000000,"invalid fps or start-ms");
    h_assert(shards>=0 && shards<=runs && (!runs || shards),"expected 1..runs shards for simulation");
    h_assert(load64(j+72)>=1 && load64(j+72)<=10000 && load64(j+80)>=0 && load64(j+80)<=2147483647,"invalid steps or seed");
    h_assert(load64(j+88)>=1 && load64(j+88)<=32,"attempts must be 1..32");
    h_assert(load64(j+96)>=10 && load64(j+96)<=86400000,"timeout-ms must be 10..86400000");
    if farm_orbit(j) {
        h_assert(frames && w<=8192 && h<=8192 && w*h<=16777216 && load64(j+32)<=4096,"invalid Orbit dimensions or samples");
        h_assert(load64(j+48)+(frames-1)*1000/load64(j+40)<=1000000000,"Orbit duration out of range");
        h_assert(farm_bakes(j)>=0 && farm_bakes(j)<=frames,"bakes must be 0..frames");
        h_assert(load64(j+144)>=16 && load64(j+144)<=192 && load64(j+152)<=2,"invalid Orbit grid or quality");
        h_assert(load64(j+160)<=360 && load64(j+168)<=32 && load64(j+176)<=5,"invalid Orbit shutter, depth or denoise");
        h_assert(farm_passes(j)>=0 && farm_passes(j)<=2,"passes must be 0 (PNG), 1 (Rec.709 EXR) or 2 (ACEScg EXR)");
    }
    return 0;
}
fn farm_plan_text(j) {
    let fields=farm_fields();let b=h_buffer();let i=0;let count=12;
    if farm_orbit(j)==3 {h_text(b,"flex-farm-v3\n");count=h_count(fields);}
    else if farm_orbit(j)==2 {h_text(b,"flex-farm-v2\n");count=18;}
    else {h_text(b,"flex-farm-v1\n");}
    while i<count {
        h_text(b,h_at(fields,i));h_text(b," ");h_text(b,h_int(load64(farm_field(j,i))));h_text(b,"\n");i=i+1;
    }
    return h_data(b);
}
fn farm_mkdir(path) {
    h_assert(syscall(83,path,448,0,0,0,0)==0,h_cat("cannot create new directory ",path));return 0;
}
fn farm_create(j) {
    farm_check_plan(j);
    let root=load64(j);farm_mkdir(root);farm_sync_dir(h_dir(root));
    farm_mkdir(h_join(root,"state"));farm_mkdir(h_join(root,"work"));
    if load64(j+56) {farm_mkdir(h_join(root,"shards"));}
    if farm_bakes(j) {farm_mkdir(h_join(root,"cache"));}
    if load64(j+8) {farm_mkdir(h_join(root,"frames"));}
    farm_sync_dir(root);
    h_assert(farm_publish(h_join(root,"plan"),farm_plan_text(j)),"plan already published");
    store64(j+120,load64(j+88));
    return 0;
}
fn farm_extension(j,n) {return h_join(load64(j),h_cat("state/attempts-",h_int(n)));}
fn farm_open(root) {
    let j=farm_defaults(root);let fields=farm_fields();
    let text=farm_record(h_join(load64(j),"plan"));
    h_assert(text,"missing farm plan");
    let cursor=h_zero(h_take(8),8);let i=0;
    let version=farm_line(text,cursor,10);let count=12;
    if h_equal(version,"flex-farm-v3") {count=h_count(fields);store64(j+192,3);}
    else if h_equal(version,"flex-farm-v2") {count=18;store64(j+192,2);}
    else {h_assert(h_equal(version,"flex-farm-v1"),"unsupported farm plan");}
    while i<count {
        h_assert(h_equal(farm_line(text,cursor,32),h_at(fields,i)),"unexpected farm plan field");
        store64(farm_field(j,i),h_number(farm_line(text,cursor,10)));i=i+1;
    }
    h_assert(!load8(text+load64(cursor)),"unexpected trailing plan data");
    farm_check_plan(j);
    let budget=load64(j+88);
    let more=1;
    while budget<32 && more {
        let grant=farm_record(farm_extension(j,budget+1));
        if grant {h_assert(h_equal(grant,"retry\n"),"invalid retry grant");budget=budget+1;}
        else {more=0;}
    }
    store64(j+120,budget);
    return j;
}
fn farm_extend(j) {
    let next=load64(j+120)+1;
    h_assert(next<=32,"attempt budget already at 32");
    h_assert(farm_publish(farm_extension(j,next),"retry\n"),"another operator already granted this retry");
    store64(j+120,next);
    h_print(1,h_cat3("attempts=",h_int(next),"\n"));return 0;
}

// Independent parameter runs, ordered reduction, optional physical
// checkpoints, frames and index. Empty stages are skipped.
fn farm_count(j,stage) {
    if stage==0 {return load64(j+64);}
    if stage==1 {return load64(j+56)>0;}
    if stage==2 {return farm_bakes(j);}
    if stage==3 {return load64(j+8);}
    return load64(j+8)>0;
}
fn farm_kind(stage) {
    if stage==0 {return "shard";}
    if stage==1 {return "merge";}
    if stage==2 {return "bake";}
    if stage==3 {return "frame";}
    return "index";
}
fn farm_time(j,i) {return load64(j+48)+i*1000/load64(j+40);}
// Match cine_frame_us rounding in the index without requiring the camera
// library on a coordinator. The renderer evaluates the actual frame clock.
fn farm_time_us(j,i) {let fps=load64(j+40);return load64(j+48)*1000+(i*1000000+fps/2)/fps;}
// Partition at floor(k*frames/bakes). The inverse needs the *last*
// boundary at or before i, including when lengths differ by one frame.
fn farm_bake_start(j,k) {return k*load64(j+8)/farm_bakes(j);}
fn farm_bake_for(j,i) {return ((i+1)*farm_bakes(j)-1)/load64(j+8);}
fn farm_pad(i) {
    let digits=h_int(i);
    return h_cat("000000"+h_len(digits),digits);
}
fn farm_output(j,stage,i) {
    if stage==0 {return h_cat3("shards/",farm_pad(i),".csv");}
    if stage==1 {return "simulation.csv";}
    if stage==2 {return h_cat3("cache/",farm_pad(i),".sim");}
    if stage==3 {
        let suffix=".png";if farm_passes(j) {suffix=".exr";}
        return h_cat3("frames/",farm_pad(i),suffix);
    }
    return "frames.csv";
}
// Task: stage, index, state stem, output path, current attempt, base
// name (including attempt), successful output size and CRC, claim count.
fn farm_task(j,stage,i) {
    let t=h_zero(h_take(72),72);
    store64(t,stage);store64(t+8,i);
    store64(t+16,h_join(load64(j),h_cat3("state/",farm_kind(stage),farm_pad(i))));
    store64(t+24,h_join(load64(j),farm_output(j,stage,i)));
    return t;
}
fn farm_slot(t,n) {
    store64(t+32,n);
    store64(t+40,h_cat3(load64(t+16),".",h_int(n)));
    return 0;
}
fn farm_artifact(j,t) {
    let ext=".csv";if load64(t)==2 {ext=".sim";}else if load64(t)==3 {
        ext=".png";if farm_passes(j) {ext=".exr";}
    }
    let name=h_cat3(farm_kind(load64(t)),farm_pad(load64(t+8)),".");
    return h_join(load64(j),h_cat3("work/",name,h_cat(h_int(load64(t+32)),ext)));
}
fn farm_desc(t) {
    return h_cat3(farm_kind(load64(t)),h_cat3("=",h_int(load64(t+8))," attempt="),h_int(load64(t+32)));
}
