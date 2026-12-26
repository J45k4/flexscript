// JSON backend for import "agent". A tree node belongs to a single list.
import "../json/tree.flex";

fn agj_eq(a,b) {return m_eq(a,b);}
fn agj_len(s) {return m_len(s);}
fn agj_buf() {return m_buffer();}
fn agj_write(b,s) {return m_text(b,s);}
fn agj_data(b) {return m_data(b);}
fn agj_encode(v) {return j_encode(v);}
fn agj_str(s) {return j_text(m_slice(s,m_len(s)));}
fn agj_num(n) {return j_number(n);}
fn agj_bool(b) {return j_new(5,b!=0);}
fn agj_null() {return j_new(0,0);}
fn agj_push(a,v) {return j_add(a,0,v);}
fn agj_count(a) {
    if agj_kind(a)!=3 {return -1;}
    let n=0;let p=load64(a+16);
    while p {n=n+1;p=load64(p+24);}
    return n;
}
fn agj_contains(a,id) {
    let p=load64(a+16);
    while p {if m_eq(j_value(p),id) {return 1;}p=load64(p+24);}
    return 0;
}
fn agj_collection_equal(a,b) {
    let object=j_kind(a)==4;let x=load64(a+16);let y=load64(b+16);
    while x && y {
        let other=y;if object {other=j_get(b,load64(x+32));}
        if !agj_equal(x,other) {return 0;}
        x=load64(x+24);y=load64(y+24);
    }
    return !x && !y;
}

// Leave the parent's key and sibling links intact. Reattach children through
// j_add so both the original and the tail-caching JSON trees stay consistent.
fn agj_set(o,key,v) {
    let old=j_get(o,key);
    if !old {return j_add(o,key,v);}
    let child=load64(v+16);
    store64(old,j_kind(v));store64(old+8,j_value(v));
    store64(old+16,0);
    while child {
        let next=load64(child+24);store64(child+24,0);
        j_add(old,load64(child+32),child);child=next;
    }
    return old;
}
fn agj_copy(v) {
    let k=j_kind(v);let value=j_value(v);
    if k==2 || k==6 {value=m_slice(value,m_len(value));}
    let out=j_new(k,value);let p=load64(v+16);
    while p {
        let key=load64(p+32);
        if key {key=m_slice(key,m_len(key));}
        j_add(out,key,agj_copy(p));p=load64(p+24);
    }
    return out;
}
// Read-only [count, child ...] view for a single pass or reverse traversal.
fn agj_items(a) {
    let n=agj_count(a);let v=m_take((n+1)*8);store64(v,n);
    let p=load64(a+16);let i=0;
    while p {i=i+1;store64(v+i*8,p);p=load64(p+24);}
    return v;
}
