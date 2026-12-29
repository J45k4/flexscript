// The SDK host's j_parse asserts on malformed input and accepts integers
// only. Use its node, Unicode and number primitives with a fallible cursor
// for untrusted events. All strings and raw numbers are copied into h_take.
fn cx_space(cursor) {
    let p=load64(cursor);
    while load8(p)==32 || load8(p)==9 || load8(p)==10 || load8(p)==13 {p=p+1;}
    store64(cursor,p);return p;
}
fn cx_hex4(p) {
    let n=0;let i=0;
    while i<4 {
        let c=hc_lower(load8(p+i));let d=c-48;
        if c>=97 && c<=102 {d=c-87;}else if d<0 || d>9 {return -1;}
        n=n*16+d;i=i+1;
    }
    return n;
}
fn cx_string(cursor) {
    let p=load64(cursor);if load8(p)!=34 {return 0;}p=p+1;
    let out=h_buffer();
    while 1 {
        let start=p;
        while load8(p)>=32 && load8(p)!=34 && load8(p)!=92 {p=p+1;}
        h_append(out,start,p-start);
        if load8(p)==34 {store64(cursor,p+1);return h_data(out);}
        if load8(p)!=92 {return 0;}
        let c=load8(p+1);p=p+2;
        if c==117 {
            c=cx_hex4(p);if c<=0 {return 0;}p=p+4;
            if c>=55296 && c<=56319 {
                if load8(p)!=92 || load8(p+1)!=117 {return 0;}
                let low=cx_hex4(p+2);if low<56320 || low>57343 {return 0;}
                c=65536+(c-55296)*1024+low-56320;p=p+6;
            }else if c>=56320 && c<=57343 {return 0;}
        }else if c==110 {c=10;}else if c==116 {c=9;}else if c==114 {c=13;}
        else if c==98 {c=8;}else if c==102 {c=12;}
        else if c!=34 && c!=92 && c!=47 {return 0;}
        j_utf8(out,c);
    }
    return 0;
}
fn cx_value(cursor,depth) {
    if depth>32 {return 0;}
    let p=cx_space(cursor);let c=load8(p);
    if c==34 {let s=cx_string(cursor);if !s {return 0;}return j_string(s);}
    if c==91 || c==123 {
        let end=93;let value=j_array();if c==123 {end=125;value=j_object();}
        store64(cursor,p+1);p=cx_space(cursor);
        if load8(p)==end {store64(cursor,p+1);return value;}
        while 1 {
            let key=0;
            if c==123 {
                key=cx_string(cursor);
                if !key || j_count(value)>=4096 || j_get(value,key) {return 0;}
                p=cx_space(cursor);if load8(p)!=58 {return 0;}store64(cursor,p+1);
            }else if j_count(value)>=65536 {return 0;}
            let item=cx_value(cursor,depth+1);if !item {return 0;}
            if key {j_set(value,key,item);}else {j_push(value,item);}
            p=cx_space(cursor);store64(cursor,p+1);
            if load8(p)==end {return value;}
            if load8(p)!=44 {return 0;}cx_space(cursor);
        }
    }
    if h_starts(p,"true") {store64(cursor,p+4);return j_bool(1);}
    if h_starts(p,"false") {store64(cursor,p+5);return j_bool(0);}
    if h_starts(p,"null") {store64(cursor,p+4);return agj_null();}
    let start=p;
    while j_raw_digit(c) || c==45 || c==43 || c==46 || c==69 || c==101 {p=p+1;c=load8(p);}
    let raw=h_slice(start,p-start);if !j_raw_number(raw) {return 0;}
    store64(cursor,p);let negative=load8(raw)==45;let n=hc_decimal(raw+negative);
    if n<0 {return j_node(6,raw);}if negative {n=-n;}return j_int(n);
}
fn cx_parse(text) {
    let cursor=h_take(8);store64(cursor,text);
    let node=cx_value(cursor,0);if !node || load8(cx_space(cursor)) {return 0;}
    return node;
}
