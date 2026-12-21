import "../../libs/farm/state.flex";
import "../../libs/farm/simulation.flex";

global suite_root=0;
global suite_cli=0;
global suite_renderer=0;
global suite_checks=0;

fn check(ok,msg) {
    h_assert(ok,msg);suite_checks=suite_checks+1;return 0;
}
fn option(v,key,value) {
    h_add(v,key);h_add(v,h_int(value));return 0;
}
fn plan(name,frames,runs,shards,attempts,timeout) {
    let dir=h_join(suite_root,name);
    let args=h_args(suite_cli,"plan",dir,0,0,0);
    option(args,"--frames",frames);option(args,"--fps",24);option(args,"--start-ms",567);
    option(args,"--width",2);option(args,"--height",1);option(args,"--samples",7);
    option(args,"--runs",runs);option(args,"--shards",shards);option(args,"--steps",96);
    option(args,"--seed",35);option(args,"--attempts",attempts);option(args,"--timeout-ms",timeout);
    h_ok(args);return dir;
}
fn worker(dir,limit) {
    let v=h_args(suite_cli,"worker",dir,"--renderer",suite_renderer,0);
    if limit {option(v,"--limit",limit);}
    return v;
}
fn status(dir,expected) {
    return h_out(h_check(h_run(h_args(suite_cli,"status",dir,"--verbose",0,0)),expected,0));
}
fn verify(dir) {
    return check(h_has(h_out(h_ok(h_args(suite_cli,"verify",dir,0,0,0))),"verified\n"),"verify job");
}
fn wait_file(path) {
    let until=net_now()+5000;
    while !h_exists(path) && net_now()<until {h_sleep(5);}
    check(h_exists(path),h_cat("waiting for ",path));return 0;
}
fn basic_input() {
    check(farm_crc("123456789",9)==0xcbf43926,"standard CRC32");
    let dir=h_join(suite_root,"invalid");
    h_check(h_run(h_args(suite_cli,"plan",dir,"--frames","1;echo",0)),1,0);
    h_check(h_run(h_args(suite_cli,"plan",dir,"--frames","9223372036854775808",0)),1,0);
    h_check(h_run(h_args(suite_cli,"plan",dir,"--renderer",suite_renderer,0)),1,0);
    let bad=h_args(suite_cli,"plan",dir,"--frames","1","--frames");h_add(bad,"2");h_check(h_run(bad),1,0);
    bad=h_args(suite_cli,"plan",dir,"--runs","1","--shards");h_add(bad,"2");h_check(h_run(bad),1,0);
    check(!h_exists(dir),"bad plan rejected before mkdir");
    let job=plan("malformed",1,0,0,2,2000);
    h_check(h_run(h_args(suite_cli,"plan",job,"--frames","1",0)),1,0);
    h_check(h_run(h_args(suite_cli,"worker",job,0,0,0)),1,0);
    h_check(h_run(h_args(suite_cli,"worker",job,"--renderer",dir,0)),1,0);
    let path=h_join(job,"plan");let original=h_read(path);
    h_save(path,h_cat(original,"renderer /some/other/path\n"));
    h_check(h_run(worker(job,0)),1,0);
    h_save(path,h_replace(original,"width 2","width 2 --extra"));
    h_check(h_run(worker(job,0)),1,0);
    check(h_count(h_entries(h_join(job,"state")))==0,"invalid input never claims");
    return 0;
}
fn check_sequence(dir,count) {
    let expected=h_buffer();h_text(expected,"frame,time_ms,file,bytes,crc32\n");
    let i=0;
    while i<count {
        let rel=h_cat3("frames/00000",h_int(i),".png");
        let p=h_read(h_join(dir,rel));let n=h_file_size;
        let time=567+i*1000/24;
        check(n==75 && load8(p+49)+256*load8(p+50)==time && load8(p+51)==7,"correct capture time and samples");
        check(farm_png(p,n,2,1),"PNG checked");
        h_text(expected,h_cat3(h_int(i),",",h_int(time)));h_text(expected,",");
        h_text(expected,h_cat3(rel,",75,",h_int(farm_crc(p,n))));h_text(expected,"\n");
        i=i+1;
    }
    check(h_equal(h_read(h_join(dir,"frames.csv")),h_data(expected)),"ordered movie index");
    return 0;
}
fn cpu_only() {
    let dir=h_join(suite_root,"cpu");
    let args=h_args(suite_cli,"plan",h_cat(dir,"/"),"--runs","3",0);
    option(args,"--frames",1);option(args,"--width",2);option(args,"--height",1);
    option(args,"--samples",7);option(args,"--start-ms",567);h_ok(args);
    h_ok(h_args(suite_cli,"worker",dir,"--simulation-only",0,0));
    let progress=status(dir,3);
    check(h_has(progress,"shard total=3 done=3") && h_has(progress,"merge total=1 done=1"),"default simulation partition");
    check(h_has(progress,"frame total=1 done=0 active=0 ready=1") && !h_exists(h_join(dir,"frames.csv")),"CPU host stops after merge");
    h_ok(worker(dir,0));check_sequence(dir,1);verify(dir);return 0;
}
fn mixed() {
    let dir=plan("mixed job ; literal",8,35,8,2,15000);
    // Other machines may mount the same job at a different absolute path.
    let alias=h_join(suite_root,"other-mount");
    check(!syscall(88,dir,alias,0,0,0,0),"second path to shared directory");
    let initial=status(dir,3);
    check(h_has(initial,"shard total=8 done=0 active=0 ready=8") && h_has(initial,"blocked=8"),"initial dependencies");
    h_ok(worker(dir,1));
    check(h_has(status(dir,3),"shard total=8 done=1") && !h_exists(h_join(dir,"simulation.csv")),"limited worker checkpoint");
    let gate=h_join(suite_root,"release");h_setenv("FARM_FIXTURE_GATE",gate);
    let a=h_spawn(worker(dir,0),"",0);let b=h_spawn(worker(alias,0),"",0);
    h_setenv("FARM_FIXTURE_GATE",0);
    h_until(a," frame=",10000);h_until(b," frame=",10000);
    let live=status(dir,3);
    check(h_has(live,"shard total=8 done=8") && h_has(live,"merge total=1 done=1"),"simulation precedes frames");
    check(h_has(live,"frame total=8 done=0 active=2") && !h_exists(h_join(dir,"frames.csv")),"two simultaneously claimed frames and blocked index");
    check(!h_exists(h_join(dir,"frames/000000.png")),"in-progress frame stays private");
    h_save(gate,"go");
    h_check(h_wait(a),0,0);h_check(h_wait(b),0,0);
    check(h_has(h_out(a)," frame=") && h_has(h_out(b)," frame="),"both workers rendered frames");
    check(h_has(h_out(a)," shard=") && h_has(h_out(b)," shard="),"both workers simulated");
    let final=status(dir,0);
    check(h_has(final,"frame total=8 done=8") && !h_has(final,"attempt=2"),"one attempt per task");
    check(h_count(h_entries(h_join(dir,"state")))==36,"exactly one claim and one outcome per task");
    check_sequence(dir,8);verify(dir);
    let serial=plan("serial",0,35,1,1,15000);
    h_ok(h_args(suite_cli,"worker",serial,0,0,0));verify(serial);
    let csv=h_read(h_join(dir,"simulation.csv"));
    check(h_equal(csv,h_read(h_join(serial,"simulation.csv"))),"byte-identical serial and distributed reductions");
    check(h_starts(csv,farm_impact_header()) && h_has(csv,"\n2,2128,-755,500,67,190,2,1,6,9864,105,2128\n"),"real contact, fracture and conserved momentum");
    let row=h_take(96);
    check(farm_impact(farm_impact_world(),35,2,96,row) && load64(row+56)==1 && load64(row+8)==load64(row+88),"independent impact replay");
    check(h_equal(h_out(h_ok(worker(dir,0))),""),"resume finished job without work");
    let published=h_join(dir,"frames/000000.png");
    check(!syscall(87,published,0,0,0,0,0),"simulate interrupted publication");
    check(h_has(status(dir,3),"unpublished=1") && !h_exists(published),"read-only status");
    check(h_equal(h_out(h_ok(worker(dir,0))),"") && h_exists(published),"recover durable success without rendering again");
    verify(dir);
    let bytes=h_read(published);store8(bytes+53,30);h_save_bytes(published,bytes,h_file_size,384);
    h_check(h_run(h_args(suite_cli,"verify",dir,0,0,0)),1,0);
    h_print(1,"Two concurrent workers, dependency barriers, deterministic replay, sequence and resume passed\n");
    return 0;
}
fn conflicts() {
    let dir=plan("conflict",1,0,0,2,5000);
    let path=h_join(dir,"frames/000000.png");
    h_save(path,"unrelated output");
    let p=h_check(h_run(worker(dir,0)),1,0);
    check(h_has(h_err(p),"conflicting output") && h_equal(h_read(path),"unrelated output"),"never replace a conflicting file");
    check(!syscall(87,path,0,0,0,0,0),"remove test conflict");
    let resumed=h_out(h_ok(worker(dir,0)));
    check(!h_has(resumed," frame=") && h_has(resumed," index="),"repair committed frame and run dependent index");
    verify(dir);
    h_save(h_join(dir,"state/frame000000.1.result"),"0 0 0\n");
    p=h_check(h_run(worker(dir,0)),1,0);
    check(h_has(h_err(p),"inconsistent outcome"),"malformed durable result fails closed");
    return 0;
}
fn fault(mode,reason) {
    let dir=plan(mode,1,0,0,2,500);
    h_setenv("FARM_FIXTURE_MODE",mode);let log=h_out(h_ok(worker(dir,0)));h_setenv("FARM_FIXTURE_MODE",0);
    check(h_has(log,reason) && h_has(log,"frame=0 attempt=2 ok"),"second attempt after child failure");
    check(!h_exists(h_join(dir,"work/frame000000.1.png")),"failed artifact discarded");
    check_sequence(dir,1);verify(dir);return 0;
}
fn invalid_output(mode) {
    let dir=plan(mode,1,0,0,1,5000);
    h_setenv("FARM_FIXTURE_MODE",mode);
    h_check(h_run(worker(dir,0)),2,0);h_setenv("FARM_FIXTURE_MODE",0);
    let log=status(dir,2);
    check(h_has(log,"invalid-output") && h_has(log,"failed=1"),"invalid output exhausts attempt");
    check(!h_exists(h_join(dir,"frames/000000.png")) && !h_exists(h_join(dir,"frames.csv")),"invalid output never published");
    h_check(h_run(worker(dir,0)),2,"");h_ok(h_args(suite_cli,"retry",dir,0,0,0));
    check(h_has(h_out(h_ok(worker(dir,0))),"frame=0 attempt=2 ok"),"extra attempt after operator retry");
    verify(dir);return 0;
}
fn recovery() {
    let dir=plan("late",1,0,0,2,750);
    let crash=plan("crash",1,0,0,2,750);
    let gate=h_join(suite_root,"resume");h_setenv("FARM_FIXTURE_GATE",gate);h_setenv("FARM_FIXTURE_MODE","late");
    let a=h_spawn(worker(dir,1),"",0);let b=h_spawn(worker(crash,1),"",0);
    h_setenv("FARM_FIXTURE_GATE",0);h_setenv("FARM_FIXTURE_MODE",0);
    wait_file(h_join(dir,"work/frame000000.1.png.started"));wait_file(h_join(crash,"work/frame000000.1.png.started"));
    check(!syscall(62,load64(a),19,0,0,0,0),"pause first owner");
    let st=h_zero(h_take(8),8);
    check(syscall(61,load64(a),st,2,0,0,0)==load64(a) && (load64(st)&255)==127,"owner stopped");
    h_stop(b);h_save(gate,"go");
    wait_file(h_join(dir,"work/frame000000.1.png"));
    let c=h_spawn(worker(dir,0),"",0);let d=h_spawn(worker(crash,0),"",0);
    h_check(h_wait(c),0,0);h_check(h_wait(d),0,0);
    check(h_has(h_out(c),"expired") && h_has(h_out(d),"expired"),"expired attempts reclaimed after pause and crash");
    check(!syscall(62,load64(a),18,0,0,0,0),"resume stale owner");
    h_check(h_wait(a),0,0);
    check(h_has(h_out(a),"superseded"),"stale owner lost its commit");
    let winner=h_read(h_join(dir,"frames/000000.png"));
    check(load8(winner+52)==9 && load8(h_read(h_join(dir,"work/frame000000.1.png"))+52)==60,"late renderer cannot overwrite winning pixels");
    verify(dir);verify(crash);
    h_print(1,"Killed and paused owners recovered, late publication fenced\n");return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"provide a private test directory");
    suite_root=h_absolute(load64(argv+8));suite_cli=h_join(suite_root,"farm");suite_renderer=h_join(suite_root,"fixture renderer");
    h_setenv("FARM_FIXTURE_GATE",0);h_setenv("FARM_FIXTURE_MODE",0);
    basic_input();cpu_only();mixed();conflicts();
    fault("exit-first","exit-31");fault("timeout-first","timeout");fault("signal-first","signal-9");
    invalid_output("bad-crc");invalid_output("wrong-size");invalid_output("bad-depth");invalid_output("truncated");invalid_output("empty");
    h_print(1,"Child failure, timeout, malformed captures and operator retries passed\n");
    recovery();h_print(1,h_cat3("Farm checks passed: ",h_int(suite_checks),"\n"));return 0;
}
