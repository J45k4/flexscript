import "expand.flex";

// A verification file contains named, isolated problems. Each problem
// checks the premises first and then adds the negation of its claim.
// Definitions outside a problem are shared, assertions never are.
fn ms_source(path) {
    let fd=syscall(2,path,0,0,0,0,0);
    if fd<0 {return mv_fail("cannot open model file");}
    let bytes=mv_take(1048577);let n=0;
    while n<1048577 {
        let k=syscall(0,fd,bytes+n,1048577-n,0,0,0);
        if k<0 && k!= -4 {return mv_fail("cannot read model file");}
        if k==0 {
            syscall(3,fd,0,0,0,0,0);
            store8(bytes+n,0);
            let j=0;
            while j<n {
                let c=load8(bytes+j);
                if (c<32 && c!=9 && c!=10 && c!=13) || c>126 {return mv_fail("expected ASCII model text");}
                j=j+1;
            }
            return bytes;
        }
        if k>0 {n=n+k;}
    }
    return mv_fail("model file exceeds 1 MiB");
}
fn ms_timeout(args) {
    ms_arity(args,2);
    if !mv_same(ms_atom(args),":timeout") {return mv_fail("unsupported model option");}
    let t=mi_parse(ms_atom(ms_next(args)));
    if mi_count(t)>1 {return mv_fail("oversized timeout");}
    if !t {return 0;}return load64(t+8);
}
fn ms_frame(args) {
    if !args {return 1;}
    ms_arity(args,1);
    if !mv_same(ms_atom(args),"1") {return mv_fail("only one model frame is supported");}
    return 1;
}
fn ms_verify(path,budget) {
    mv_init(budget);mt_init();ms_cursor=ms_source(path);ms_line=1;
    let state=0;let env=0;let outer=0;let checks=0;let premise=mt_true;let negation=0;
    let timeout=0;let logic=0;let names=0;let count=0;let proved=0;
    while ms_skip() {
        let form=ms_read(0);let head=ms_first(form);let op=ms_atom(head);let args=ms_next(head);
        mv_line=load64(form+24);
        if !state && !count && mv_same(op,"set-option") {
            timeout=ms_timeout(args);
        } else if !state && !logic && !count && !env && mv_same(op,"set-logic") {
            ms_arity(args,1);logic=ms_atom(args);
            mt_linear=mv_same(logic,"QF_LIA") || mv_same(logic,"QF_AUFLIA");
            mt_arrays=mv_same(logic,"QF_AUFLIA") || mv_same(logic,"QF_AUFNIA");
            if !mt_linear && !mt_arrays && !mv_same(logic,"QF_NIA") {
                return mv_fail("unsupported model logic");
            }
        } else if !state && mv_same(op,"echo") {
            ms_arity(args,1);
            if !load64(args+32) {return mv_fail("expected a quoted model name");}
            mv_label=ms_identifier(load64(args));
            let name=names;
            while name {
                mv_spend(1);
                if mv_same(load64(name),mv_label) {return mv_fail("duplicate model name");}
                name=load64(name+8);
            }
            names=mv_pair(mv_label,names);state=1;
            mv_fuel=budget;mv_next_clock=budget;mv_deadline=0;
            if timeout {mv_deadline=mv_now()+timeout;}
        } else if state==1 && mv_same(op,"push") {
            ms_frame(args);state=2;outer=env;checks=0;premise=mt_true;negation=0;
            mt_reads=0;mt_nvars=0;
        } else if state==2 && !checks && mv_same(op,"declare-const") {
            ms_arity(args,2);let name=ms_name(args);
            env=mx_bind(env,0,name,mt_declare(name,ms_sort(ms_next(args))),0,0);
        } else if (!state || (state==2 && !checks)) && mv_same(op,"define-fun") {
            env=mx_define(env,args);
        } else if state==2 && checks<2 && mv_same(op,"assert") {
            ms_arity(args,1);
            if !checks {premise=mt_boolean(mt_and,premise,mx_expand(env,args,0));}
            else {
                if negation || !mv_same(ms_atom(ms_first(args)),"not") {return mv_fail("expected one negated claim");}
                negation=mt_require(mx_expand(env,args,0),mt_bool);
            }
        } else if state==2 && checks<2 && mv_same(op,"check-sat") {
            ms_arity(args,0);
            if checks && !negation {return mv_fail("missing negated claim");}
            checks=checks+1;
        } else if state==2 && checks==2 && mv_same(op,"pop") {
            ms_frame(args);count=count+1;
            let mark=mv_cursor;
            if mv_check_pair(premise,negation) {proved=proved+1;}
            mv_cursor=mark;env=outer;state=0;mv_label=0;mv_deadline=0;
        } else {return mv_fail("unexpected model command or check order");}
    }
    if state || !count {return mv_fail("incomplete or empty model file");}
    mv_print("Verified models: ");mv_decimal(proved);mv_print("/");mv_decimal(count);
    mv_print("; trusted external assumptions: none\n");
    mv_finish();return proved==count;
}
