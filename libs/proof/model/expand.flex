import "syntax.flex";

// Lexical environments are persistent lists of name, value, parameters,
// definition body and parent. A macro is expanded in its defining scope.
// No calls to uninterpreted functions or recursive definitions are assumed.
fn mx_lookup(env,name) {
    while env {
        mv_spend(1);
        if mv_same(load64(env),name) {return env;}
        env=load64(env+32);
    }
    return 0;
}
fn mx_bind(env,outer,name,value,params,body) {
    let p=env;
    while p!=outer {
        mv_spend(1);
        if mv_same(load64(p),name) {return mv_fail("duplicate symbol");}
        p=load64(p+32);
    }
    let item=mv_take(40);
    store64(item,name);store64(item+8,value);store64(item+16,params);
    store64(item+24,body);store64(item+32,env);
    return item;
}
fn mx_args(env,params,caller,actual,checking,depth) {
    let outer=env;
    while params {
        let pair=ms_first(params);ms_arity(pair,2);
        let name=ms_name(pair);let sort=ms_sort(ms_next(pair));let value=0;
        if checking {value=mt_make(mt_variable,sort,name,-1,0);}
        else {
            if !actual {return mv_fail("missing model argument");}
            value=mt_require(mx_expand(caller,actual,depth+1),sort);
            actual=ms_next(actual);
        }
        env=mx_bind(env,outer,name,value,0,0);params=ms_next(params);
    }
    if actual {return mv_fail("extra model argument");}
    return env;
}
fn mx_define(env,items) {
    ms_arity(items,4);
    let name=ms_name(items);let params=ms_first(ms_next(items));
    let sort=ms_sort(ms_next(ms_next(items)));let body=ms_next(ms_next(ms_next(items)));
    let scope=mx_args(env,params,0,0,1,0);
    let reads_before=mt_reads;
    let value=mt_require(mx_expand(scope,body,0),sort);
    if params {mt_reads=reads_before;value=0;}
    return mx_bind(env,0,name,value,params,body);
}
fn mx_let(env,args,depth) {
    ms_arity(args,2);let bindings=ms_first(args);let scope=env;
    if !bindings {return mv_fail("empty let binding list");}
    while bindings {
        let pair=ms_first(bindings);ms_arity(pair,2);
        let value=mx_expand(env,ms_next(pair),depth+1);
        scope=mx_bind(scope,env,ms_name(pair),value,0,0);
        bindings=ms_next(bindings);
    }
    return mx_expand(scope,ms_next(args),depth+1);
}
fn mx_compare(op,x,y) {
    if mv_same(op,"=") {return mt_eq(x,y);}
    if mv_same(op,"<") {return mt_flip(mt_order(y,x));}
    if mv_same(op,">") {return mt_flip(mt_order(x,y));}
    if mv_same(op,"<=") {return mt_order(x,y);}
    if mv_same(op,">=") {return mt_order(y,x);}
    return 0;
}
fn mx_expand(env,expr,depth) {
    if !expr || depth>128 {return mv_fail("model expansion nesting limit");}
    mv_spend(1);mv_line=load64(expr+24);
    if load64(expr) {
        let text=ms_atom(expr);
        if mv_same(text,"true") {return mt_true;}
        if mv_same(text,"false") {return mt_false;}
        if load8(text)>=48 && load8(text)<=57 {return mt_num(mi_parse(text));}
        let binding=mx_lookup(env,text);
        if !binding || !load64(binding+8) {return mv_fail("undefined model constant");}
        return load64(binding+8);
    }
    let head=ms_first(expr);let op=ms_atom(head);let args=ms_next(head);
    if mv_same(op,"let") {return mx_let(env,args,depth);}
    if mv_same(op,"forall") || mv_same(op,"exists") {return mv_fail("quantifiers are unsupported in model files");}
    let fn_def=mx_lookup(env,op);
    if fn_def {
        if !load64(fn_def+16) {return mv_fail("expected function with arguments");}
        let scope=mx_args(load64(fn_def+32),load64(fn_def+16),env,args,0,depth);
        return mx_expand(scope,load64(fn_def+24),depth+1);
    }
    if !args {return mv_fail("missing operand");}
    let x=mx_expand(env,args,depth+1);args=ms_next(args);
    if mv_same(op,"not") {ms_arity(args,0);return mt_flip(x);}
    if mv_same(op,"-") && !args {return mt_minus(x);}
    if !args {return mv_fail("missing second operand");}
    let y=mx_expand(env,args,depth+1);args=ms_next(args);
    if mv_same(op,"ite") || mv_same(op,"store") {
        ms_arity(args,1);let z=mx_expand(env,args,depth+1);
        if mv_same(op,"ite") {return mt_choice(x,y,z);}
        mt_require(x,mt_array);mt_require(y,mt_int);mt_require(z,mt_int);
        return mt_make(mt_store,mt_array,x,y,z);
    }
    let relation=mx_compare(op,x,y);
    if relation {
        while args {
            x=y;y=mx_expand(env,args,depth+1);
            relation=mt_boolean(mt_and,relation,mx_compare(op,x,y));args=ms_next(args);
        }
        return relation;
    }
    if mv_same(op,"+") || mv_same(op,"-") || mv_same(op,"*") || mv_same(op,"and") || mv_same(op,"or") {
        let operation=mt_add;
        if mv_same(op,"*") {operation=mt_mul;}
        if mv_same(op,"and") {operation=mt_and;}
        if mv_same(op,"or") {operation=mt_or;}
        while 1 {
            if operation==mt_and || operation==mt_or {x=mt_boolean(operation,x,y);}
            else {
                if mv_same(op,"-") {y=mt_minus(y);}
                x=mt_arithmetic(operation,x,y);
            }
            if !args {return x;}
            y=mx_expand(env,args,depth+1);args=ms_next(args);
        }
    }
    ms_arity(args,0);
    if mv_same(op,"=>") {return mt_boolean(mt_or,mt_flip(x),y);}
    if mv_same(op,"xor") {mt_require(x,mt_bool);mt_require(y,mt_bool);return mt_flip(mt_eq(x,y));}
    if mv_same(op,"distinct") {return mt_flip(mt_eq(x,y));}
    if mv_same(op,"div") {return mt_arithmetic(mt_div,x,y);}
    if mv_same(op,"mod") {return mt_arithmetic(mt_mod,x,y);}
    if mv_same(op,"select") {return mt_select(x,y);}
    return mv_fail("unsupported model operator");
}
