import "state.flex";
import "simulation.flex";

fn farm_shard(j,i,fd) {
    let count=load64(j+56);let shards=load64(j+64);
    let at=i*count/shards;let end=(i+1)*count/shards;
    let world=farm_impact_world();let row=h_take(96);
    let mark=h_mark();
    while at<end {
        let b=h_buffer();let stop=at+256;
        while at<end && at<stop {
            if !farm_impact(world,load64(j+80),at,load64(j+72),row) {return 0;}
            let col=0;
            while col<12 {
                if col {h_text(b,",");}
                h_text(b,h_int(load64(row+col*8)));col=col+1;
            }
            h_text(b,"\n");at=at+1;
        }
        if h_write(fd,h_data(b),h_size(b))<0 {return 0;}
        h_reset(mark);
    }
    return 1;
}

// Reduction reads immutable results in index order. Shard bytes are
// checksummed as they are copied. The frame index carries the checksums
// already computed on the rendering hosts, so it needn't reread every PNG.
fn farm_reduce(j,source,fd) {
    let header=farm_impact_header();
    if source==3 {header="frame,time_ms,file,bytes,crc32\n";}
    if source==3 && farm_orbit(j)==3 {header="frame,time_us,file,bytes,crc32\n";}
    if h_print(fd,header)<0 {return 0;}
    let i=0;let mark=h_mark();
    while i<farm_count(j,source) {
        let t=farm_task(j,source,i);
        if farm_probe(j,t,0,0)!=2 {return 0;}
        if source==0 {
            if !farm_matches(t,farm_inspect_file(load64(t+24),0,0,0,0,fd)) {return 0;}
        }else {
            let time=farm_time(j,i);if farm_orbit(j)==3 {time=farm_time_us(j,i);}
            let b=h_buffer();h_text(b,h_int(i));h_text(b,",");h_text(b,h_int(time));
            h_text(b,",");h_text(b,farm_output(j,3,i));h_text(b,",");h_text(b,h_int(load64(t+48)));
            h_text(b,",");h_text(b,h_int(load64(t+56)));h_text(b,"\n");
            if h_write(fd,h_data(b),h_size(b))<0 {return 0;}
        }
        i=i+1;if !(i%64) {h_reset(mark);}
    }
    h_reset(mark);return 1;
}
fn farm_child(j,t,path,parent) {
    // PR_SET_PDEATHSIG, with the parent-death-before-prctl race closed.
    if syscall(157,1,9,0,0,0,0)<0 || syscall(110,0,0,0,0,0,0)!=parent {return 126;}
    if syscall(109,0,0,0,0,0,0)<0 {return 126;}
    h_close_inherited();
    let stage=load64(t);let i=load64(t+8);
    if stage==2 || stage==3 {
        // Only the local worker command line supplies an executable. No
        // shell, PATH search, user-defined flags or strings from the plan.
        let exe=load64(j+104);
        let frame=i;if stage==2 {frame=farm_bake_start(j,i);}
        let time=farm_time(j,frame);if farm_orbit(j)==3 {time=load64(j+48);}
        let args=h_args(exe,"--time",h_int(time),"--width",h_int(load64(j+16)),"--height");
        h_add(args,h_int(load64(j+24)));h_add(args,"--samples");h_add(args,h_int(load64(j+32)));
        if farm_orbit(j) {
            if farm_orbit(j)==3 {h_add(args,"--start");h_add(args,h_int(frame));}
            h_add(args,"--fps");h_add(args,h_int(load64(j+40)));
            let fields=farm_fields();let k=13;
            while k<18 {
                h_add(args,h_cat("--",h_at(fields,k)));h_add(args,h_int(load64(farm_field(j,k))));k=k+1;
            }
        }
        if stage==2 {h_add(args,"--bake");}
        else {
            if farm_bakes(j) {
                h_add(args,"--resume");h_add(args,h_join(load64(j),farm_output(j,2,farm_bake_for(j,i))));
            }
            if farm_passes(j) {
                if farm_passes(j)==2 {h_add(args,"--acescg");}
                h_add(args,"--exr-only");h_add(args,"--compress-exr");h_add(args,"--exr");
            }else {h_add(args,"--capture");}
        }
        h_add(args,path);h_add(args,0);
        h_restore_sigpipe();syscall(59,exe,args+8,h_env,0,0,0);
        return 127;
    }
    let fd=farm_new(path);if fd<0 {return 1;}
    let ok=0;
    if !stage {ok=farm_shard(j,i,fd);}else {ok=farm_reduce(j,stage-1,fd);}
    if syscall(3,fd,0,0,0,0,0)<0 || !ok {return 1;}
    return 0;
}
fn farm_supervise(j,t,path) {
    let parent=syscall(39,0,0,0,0,0,0);
    let deadline=farm_ms(1)+load64(j+96);
    let pid=syscall(57,0,0,0,0,0,0);
    if pid<0 {return 403;}
    if !pid {
        let code=farm_child(j,t,path,parent);
        syscall(231,code,0,0,0,0,0);return 403;
    }
    // A pidfd lets poll sleep until the child exits. Older kernels can
    // use wait4(WNOHANG) with short bounded sleeps instead.
    let fd=syscall(434,pid,0,0,0,0,0);
    let poll=h_take(8);store64(poll,(fd&0xffffffff)|(1<<32));
    let status=h_zero(h_take(8),8);let left=deadline-farm_ms(1);
    while left>0 {
        if fd>=0 {syscall(7,poll,1,left,0,0,0);}
        else {
            let delay=left;if delay>20 {delay=20;}
            syscall(7,0,0,delay,0,0,0);
        }
        let got=syscall(61,pid,status,1,0,0,0);
        if got==pid {
            h_close(fd);
            let s=load64(status);
            if s&127 {return 256+(s&127);}
            return (s>>8)&255;
        }
        h_assert(got==0 || got==-4,"farm child wait failed");
        left=deadline-farm_ms(1);
    }
    // The unreaped direct child pins its PID. Kill both its process
    // group and the child itself in case it never reached setpgid().
    syscall(62,-pid,9,0,0,0,0);syscall(62,pid,9,0,0,0,0);
    let got=syscall(61,pid,status,0,0,0,0);
    while got==-4 {got=syscall(61,pid,status,0,0,0,0);}
    h_assert(got==pid,"farm child reap failed");
    h_close(fd);return 402;
}
fn farm_execute(j,t) {
    let worker=load64(j+112);let path=farm_artifact(j,t);
    farm_log(worker,t,"claimed");
    let code=farm_supervise(j,t,path);let info=0;
    if !code {
        info=farm_measure(j,t,path,1);
        if !info {code=401;}
    }
    if farm_commit(t,code,info) {
        farm_log(worker,t,farm_reason(code));
        if !code {
            store64(t+48,load64(info));store64(t+56,load64(info+8));
            farm_materialize(j,t,1);
        }else {syscall(87,path,0,0,0,0,0);}
    }else {
        // A reaper fenced us out. Never materialize or remove a
        // possibly committed artifact after losing the race.
        farm_log(worker,t,"superseded");
    }
    return 0;
}
fn farm_stage(j,stage) {
    let count=farm_count(j,stage);if !count {return 0;}
    let done=h_zero(h_take(count),count);let mark=h_mark();
    let remaining=count;let failed=0;
    while remaining && load64(j+128) {
        let i=0;let claimed=0;
        while i<count && load64(j+128) {
            if !load8(done+i) {
                let t=farm_task(j,stage,i);
                let state=farm_probe(j,t,1,0);
                if !state && farm_claim(j,t) {
                    claimed=1;
                    if load64(j+128)>0 {store64(j+128,load64(j+128)-1);}
                    farm_execute(j,t);
                    state=farm_probe(j,t,1,0);
                }
                // Both states are final for this worker's attempt budget.
                if state==2 || state==3 {store8(done+i,1);remaining=remaining-1;}
                if state==3 {failed=failed+1;}
            }
            i=i+1;if !(i%64) {h_reset(mark);}
        }
        h_reset(mark);
        if remaining && !claimed && load64(j+128) {syscall(7,0,0,100,0,0,0);}
    }
    if failed {return 2;}
    return 0;
}
// renderer is a trusted host-local executable path, never plan data.
// limit=-1 drains the job. A positive limit counts all local attempts,
// including retries and the final reduction tasks.
fn farm_worker(j,renderer,limit,simulation_only) {
    let end=5;
    if simulation_only==2 {
        h_assert(farm_bakes(j),"--bake-only needs a plan with bakes");
        end=3;
    }
    if simulation_only==1 {
        h_assert(load64(j+56) && !renderer,"--simulation-only needs simulation work and no renderer");
        end=2;
    }else if load64(j+8) {
        h_assert(renderer && load8(renderer),"a local --renderer path is required for frames");
        let exe=h_absolute(renderer);let st=h_take(144);
        h_assert(!syscall(4,exe,st,0,0,0,0) && (load64(st+24)&61440)==32768 && !syscall(21,exe,1,0,0,0,0),"renderer must be an executable file");
        store64(j+104,exe);
    }
    h_assert(limit==-1 || limit>0,"invalid work limit");
    store64(j+112,farm_random());store64(j+128,limit);
    let stage=0;
    while stage<end && load64(j+128) {
        let r=farm_stage(j,stage);
        if r {h_print(2,"farm attempt budget exhausted\n");return r;}
        stage=stage+1;
    }
    return 0;
}
