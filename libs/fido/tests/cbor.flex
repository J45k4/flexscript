import "../cbor.flex";

fn fct_round(w,p,x) {
    if !fc_int(fc_writer(w,p,9),x) {return 0;}
    let n=fc_size(w);
    if !fc_canonical(p,n) || fc_num(p,p+n,x^1)!=x {return 0;}
    let i=0;
    while i<n {
        if fc_valid(p,i) || fc_int(fc_writer(w,p,i),x) || fc_size(w)!= -1 || fc_int(w,0) {return 0;}
        i=i+1;
    }
    return 1;
}
fn fct_bad(p,hex) {
    let n=crypto_unhex(hex,fc_strlen(hex,128),p,64);
    return n>=0 && !fc_valid(p,n);
}
fn main() {
    let w=cr_alloc(512);if !w {return 1;}
    let p=w+32;let x=0;
    while x<67 {
        let v=1<<(x&63);
        if !fct_round(w,p,v) || !fct_round(w,p,v^ -1) {return 2;}
        x=x+1;
    }
    if !fct_round(w,p,0) || !fct_round(w,p,-1) || !fct_round(w,p,23)
        || !fct_round(w,p,-25) || !fct_round(w,p,0x7fffffffffffffff) {return 3;}
    if !fct_bad(p,"1817") || !fct_bad(p,"1900ff") || !fct_bad(p,"1a0000ffff")
        || !fct_bad(p,"1b00000000ffffffff") || !fct_bad(p,"1b8000000000000000")
        || !fct_bad(p,"5b7fffffffffffffff") || !fct_bad(p,"3f") || !fct_bad(p,"a201000101")
        || !fct_bad(p,"a26161820102616102") || !fct_bad(p,"8181818181818181818181818100")
        || !fct_bad(p,"a1f500") || !fct_bad(p,"63eda080") || !fct_bad(p,"62c080")
        || !fct_bad(p,"a100") || !fct_bad(p,"ffff") || !fct_bad(p,"f400") {return 4;}
    fc_writer(w,p,480);
    fc_map(w,3);fc_int(w,1);fc_array(w,2);fc_bool(w,0);fc_int(w,128);
    fc_int(w,-2);fc_bytes(w,"x",1);fc_text(w,"ok");fc_map(w,1);fc_text(w,"T");fc_bool(w,1);
    let n=fc_size(w);let end=p+n;
    if !fc_canonical(p,n) || !fc_valid(p,n) || fc_valid(p,n+1)
        || !fc_true(fc_named(fc_named(p,end,"ok"),end,"T"),end)
        || fc_get(p,end,0) || fc_named(p,end,"missing")
        || load8(fc_blob(fc_get(p,end,-2),end,1))!=120 {return 5;}
    let i=0;
    while i<n {if fc_valid(p,i) {return 6;}i=i+1;}
    if crypto_unhex("a202000100",10,p,64)!=5 || !fc_valid(p,5) || fc_canonical(p,5) {return 7;}
    if fc_strlen("long",3)!= -1 || fc_strlen("long",4)!=4 || fc_text(fc_writer(w,p,32),0) || fc_size(w)!= -1 {return 8;}
    return cr_free(w,512);
}
