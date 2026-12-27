import "terms.flex";

// Small S-expression reader for the model language. Atoms and lists use
// text, first child, next sibling, source line and a quoted-string flag.
global ms_cursor=0;
global ms_line=1;
fn ms_skip() {
    let c=load8(ms_cursor);
    while c==32 || c==9 || c==10 || c==13 || c==59 {
        if c==59 {
            while load8(ms_cursor) && load8(ms_cursor)!=10 && load8(ms_cursor)!=13 {ms_cursor=ms_cursor+1;}
        } else {
            if c==10 {ms_line=ms_line+1;}
            ms_cursor=ms_cursor+1;
        }
        c=load8(ms_cursor);
    }
    mv_line=ms_line;return c;
}
fn ms_read(depth) {
    if depth>128 {return mv_fail("model syntax nesting limit");}
    let c=ms_skip();
    if !c || c==41 {return mv_fail("expected an expression");}
    let node=mv_clear(40);store64(node+24,ms_line);
    if c==40 {
        ms_cursor=ms_cursor+1;let tail=node+8;
        while ms_skip()!=41 {
            let item=ms_read(depth+1);store64(tail,item);tail=item+16;
        }
        ms_cursor=ms_cursor+1;return node;
    }
    let start=ms_cursor;
    if c==34 {
        store64(node+32,1);ms_cursor=ms_cursor+1;start=ms_cursor;
        while load8(ms_cursor)!=34 {
            if load8(ms_cursor)<32 || load8(ms_cursor)>126 {return mv_fail("invalid echo label");}
            ms_cursor=ms_cursor+1;
        }
    } else {
        while c>32 && c<127 && c!=40 && c!=41 && c!=59 && c!=34 {
            ms_cursor=ms_cursor+1;c=load8(ms_cursor);
        }
    }
    let n=ms_cursor-start;
    if !n || n>4096 {return mv_fail("invalid or oversized model token");}
    store64(node,mv_copy(start,n));
    if load64(node+32) {ms_cursor=ms_cursor+1;}
    return node;
}
fn ms_first(node) {
    if !node || load64(node) {return mv_fail("expected a list");}
    return load64(node+8);
}
fn ms_next(node) {if !node {return 0;}return load64(node+16);}
fn ms_atom(node) {
    if !node || !load64(node) || load64(node+32) {return mv_fail("expected a symbol");}
    return load64(node);
}
fn ms_size(list) {
    let n=0;
    while list {list=ms_next(list);n=n+1;}
    return n;
}
fn ms_arity(list,n) {
    if ms_size(list)!=n {return mv_fail("wrong number of model arguments");}
    return 1;
}
fn ms_identifier(name) {
    let i=0;
    while load8(name+i) {
        let c=load8(name+i);
        if !(c>=65 && c<=90) && !(c>=97 && c<=122) && c!=95 && !(i && (c==45 || (c>=48 && c<=57))) {
            return mv_fail("unsupported model identifier");
        }
        i=i+1;
    }
    if i==0 || i>128 {return mv_fail("invalid identifier length");}
    return name;
}
fn ms_name(node) {
    let name=ms_identifier(ms_atom(node));
    if mv_same(name,"_") || mv_same(name,"as") || mv_same(name,"par") || mv_same(name,"match") ||
        mv_same(name,"let") || mv_same(name,"true") || mv_same(name,"false") || mv_same(name,"ite") ||
        mv_same(name,"and") || mv_same(name,"or") || mv_same(name,"xor") || mv_same(name,"not") ||
        mv_same(name,"div") || mv_same(name,"mod") || mv_same(name,"distinct") ||
        mv_same(name,"select") || mv_same(name,"store") || mv_same(name,"forall") || mv_same(name,"exists") {
        return mv_fail("reserved model symbol");
    }
    return name;
}
fn ms_sort(node) {
    if node && !load64(node) {
        if !mt_arrays {return mv_fail("array outside array model logic");}
        let sort=ms_first(node);ms_arity(sort,3);
        if mv_same(ms_atom(sort),"Array") && mv_same(ms_atom(ms_next(sort)),"Int") &&
            mv_same(ms_atom(ms_next(ms_next(sort))),"Int") {return mt_array;}
    } else {
        let name=ms_atom(node);
        if mv_same(name,"Int") {return mt_int;}
        if mv_same(name,"Bool") {return mt_bool;}
    }
    return mv_fail("unsupported sort");
}
