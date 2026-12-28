// Common lemmas for interior handles on both native Linux targets.
requires id>0 && id<4194304 && handle==id<<40;
requires offset>=0 && offset<0xffffffff;
ensures result==handle+offset;
ensures result>>40==id && (result&0xffffffffff)==offset;
fn sf_alias(handle,id,offset) {return handle+offset;}

requires (pointer&0xffffffffff)<(tag&0xffffffff);
ensures (tag&0xffffffff)-(pointer&0xffffffffff)>=1;
lemma fn sf_interior(pointer,tag) {}
