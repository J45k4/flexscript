// For hosts that already supply the SDK vector JSON API.
import "loop.flex";

fn agj_eq(a,b) {return h_equal(a,b);}
fn agj_len(s) {return h_len(s);}
fn agj_buf() {return h_buffer();}
fn agj_write(b,s) {return h_text(b,s);}
fn agj_data(b) {return h_data(b);}
fn agj_encode(v) {if !v {return "null";}return j_dump(v);}
fn agj_str(s) {return j_string(h_slice(s,h_len(s)));}
fn agj_num(n) {return j_int(n);}
fn agj_bool(b) {return j_bool(b);}
fn agj_null() {return j_node(0,0);}
fn agj_push(a,v) {j_push(a,v);return v;}
fn agj_set(o,key,v) {j_set(o,key,v);return v;}
fn agj_copy(v) {return j_copy(v);}
fn agj_items(a) {return j_value(a);}
fn agj_count(a) {if agj_kind(a)!=3 {return -1;}return j_count(a);}
fn agj_contains(a,id) {
    let n=j_count(a);let i=0;
    while i<n {if h_equal(j_value(j_at(a,i)),id) {return 1;}i=i+1;}
    return 0;
}
fn agj_collection_equal(a,b) {
    let n=j_count(a);if n!=j_count(b) {return 0;}
    let i=0;
    while i<n {
        if j_kind(a)==3 {
            if !agj_equal(j_at(a,i),j_at(b,i)) {return 0;}
        }else {
            let pair=h_at(j_value(a),i);
            if !agj_equal(load64(pair+8),j_get(b,load64(pair))) {return 0;}
        }
        i=i+1;
    }
    return 1;
}
