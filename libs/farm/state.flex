import "job.flex";

// One immutable claim and one immutable outcome per attempt. Expiry and
// successful completion compete for the SAME outcome slot. Retrying never
// unlinks a claim or reuses its output path, even after a worker crash.
fn farm_result(t) {return h_cat(load64(t+40),".result");}
fn farm_claim(j,t) {
    let claim=h_cat3(h_int(load64(j+112))," ",h_int(farm_ms(0)));
    return farm_publish(h_cat(load64(t+40),".claim"),h_cat(claim,"\n"));
}
fn farm_commit(t,code,info) {
    let size=0;let crc=0;
    if !code {size=load64(info);crc=load64(info+8);}
    let text=h_cat3(h_int(code)," ",h_int(size));
    return farm_publish(farm_result(t),h_cat3(text," ",h_cat(h_int(crc),"\n")));
}
fn farm_measure(j,t,path,persist) {
    let w=0;let h=0;let passes=0;
    if load64(t)==2 {w= -1;}
    if load64(t)==3 {w=load64(j+16);h=load64(j+24);passes=farm_passes(j);}
    return farm_inspect_file(path,w,h,passes,persist,-1);
}
fn farm_matches(t,info) {
    return info && load64(t+48)==load64(info) && load64(t+56)==load64(info+8);
}
// A process may die between committing the outcome and publishing the
// public filename. Any worker can finish that step. Never replace a file.
fn farm_materialize(j,t,mode) {
    let src=farm_artifact(j,t);let dst=load64(t+24);
    let st=farm_stat(src);
    h_assert(st && load64(st+48)==load64(t+48),h_cat("missing or damaged committed artifact ",src));
    let out=farm_stat(dst);
    if !out {
        if mode!=1 {return 5;}
        h_assert(farm_link(src,dst),h_cat("conflicting output ",dst));
        farm_sync_dir(h_dir(dst));
    }else {
        h_assert(farm_same(st,out),h_cat("conflicting output ",dst));
    }
    if mode==2 {
        h_assert(farm_matches(t,farm_measure(j,t,dst,0)),h_cat("output failed verification ",dst));
    }
    return 2;
}
fn farm_reason(code) {
    if !code {return "ok";}
    if code==400 {return "expired";}
    if code==401 {return "invalid-output";}
    if code==402 {return "timeout";}
    if code==403 {return "spawn-error";}
    if code>=256 {return h_cat("signal-",h_int(code-256));}
    return h_cat("exit-",h_int(code));
}
fn farm_log(worker,t,event) {
    let line=h_cat3("worker=",h_int(worker)," ");
    h_print(1,h_cat3(line,farm_desc(t),h_cat3(" ",event,"\n")));
    return 0;
}
// Modes: 0 read-only, 1 worker (reap/repair), 2 read-only verification.
// States: 0 ready, 1 active, 2 done, 3 failed, 4 expired, 5 unpublished.
fn farm_probe(j,t,mode,verbose) {
    let n=1;store64(t+64,0);
    while n<=load64(j+120) {
        farm_slot(t,n);
        let claim=farm_record(h_cat(load64(t+40),".claim"));
        if !claim {return 0;}
        let owner=farm_numbers(claim,2);store64(t+64,n);
        let start=load64(owner+8);
        h_assert(start>0,"invalid claim timestamp");
        let text=farm_record(farm_result(t));
        if !text {
            let timeout=load64(j+96);
            let expired=farm_ms(0)-start>=timeout+1000+timeout/10;
            if expired && mode==1 {
                if farm_commit(t,400,0) {farm_log(load64(owner),t,"expired");}
                text=farm_record(farm_result(t));
            }
            if !text {
                if expired {
                    if verbose {farm_log(load64(owner),t,"expired");}
                    return 4;
                }
                if verbose {farm_log(load64(owner),t,h_cat("active age-ms=",h_int(farm_ms(0)-start)));}
                return 1;
            }
        }
        let outcome=farm_numbers(text,3);let code=load64(outcome);
        let size=load64(outcome+8);let crc=load64(outcome+16);
        let limit=farm_output_limit(load64(t)==3 && farm_passes(j));
        h_assert((code<=383 || (code>=400 && code<=403)) && size<=limit && crc<=0xffffffff,"invalid outcome");
        h_assert((!code && size>0) || (code && !size && !crc),"inconsistent outcome");
        if verbose {farm_log(load64(owner),t,farm_reason(code));}
        if !code {
            store64(t+48,load64(outcome+8));store64(t+56,load64(outcome+16));
            return farm_materialize(j,t,mode);
        }
        n=n+1;
    }
    return 3;
}

fn farm_metric(b,label,n) {h_text(b," ");h_text(b,label);h_text(b,"=");h_text(b,h_int(n));return 0;}
fn farm_status(j,verify,verbose) {
    let stage=0;let blocked=0;let failed=0;
    let mode=0;if verify {mode=2;}
    h_print(1,h_cat3("attempt-budget=",h_int(load64(j+120)),"\n"));
    while stage<5 {
        let count=farm_count(j,stage);
        if count {
            let states=h_zero(h_take(48),48);let attempts=0;let i=0;
            let mark=h_mark();
            while i<count && !blocked {
                let t=farm_task(j,stage,i);let state=farm_probe(j,t,mode,verbose);
                let slot=states+state*8;store64(slot,load64(slot)+1);
                attempts=attempts+load64(t+64);
                i=i+1;if !(i%64) {h_reset(mark);}
            }
            h_reset(mark);
            let line=h_buffer();h_text(line,farm_kind(stage));
            farm_metric(line,"total",count);farm_metric(line,"done",load64(states+16));
            farm_metric(line,"active",load64(states+8));farm_metric(line,"ready",load64(states));
            farm_metric(line,"failed",load64(states+24));farm_metric(line,"expired",load64(states+32));
            farm_metric(line,"unpublished",load64(states+40));farm_metric(line,"blocked",blocked*count);
            farm_metric(line,"attempts",attempts);h_text(line,"\n");h_print(1,h_data(line));
            if load64(states+24) {failed=1;}
            if load64(states+16)!=count {blocked=1;}
        }
        stage=stage+1;
    }
    if failed {h_print(1,"failed\n");return 2;}
    if blocked {h_print(1,"incomplete\n");return 3;}
    if verify {h_print(1,"verified\n");}else {h_print(1,"complete\n");}
    return 0;
}
