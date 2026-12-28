import "arm64-checked-memory.flex";
import "arm64-checked-control.flex";
import "arm64-checked-start.flex";
import "arm64-checked-io.flex";
import "arm64-checked-filter.flex";
import "native-objects.flex";

// Compose the checked operations for two successive allocations. Even
// when mmap returns exactly the same base and size, every original byte
// alias selects the cleared record and its new counterpart is usable.
requires id>0 && id<4194303;
requires n>0 && n<=0xffffffff && base>0 && base<=0x7fffffffffffffff-n;
requires offset>=0 && offset<n;
requires writable_bytes(69632,108);
modifies output_size,am_failure,bytes(69632,108);
ensures result==1;
fn ac_recycle(id,base,n,offset) {
    let tag=ac_alloc(n,id,base,66048);
    let old_handle=ac_publish(id);
    assert old_handle==id<<40 && tag>0;
    let whole=ac_span(0,1,old_handle,n,id+1,base,tag);
    assert whole;
    let old_base=ac_retire(base,0,n,n,tag>>32,0);
    assert old_base==0;
    let tag2=ac_alloc(n,id+1,base,66048);
    let new_handle=ac_publish(id+1);
    assert new_handle==(id+1)<<40 && tag2>0;
    let a=sf_alias(old_handle,id,offset);
    let b=sf_alias(new_handle,id+1,offset);
    assert a>>40==id && b>>40==id+1;
    assert (a&0xffffffffff)==offset && (b&0xffffffffff)==offset;
    let stale=ac_span(0,1,a,1,id+2,old_base,tag);
    assert !stale;
    assert (tag2&0xffffffff)==n;
    assert ((b>>40)&0xffffff)<id+2;
    proof {sf_interior(b,tag2);}
    let fresh=ac_span(0,1,b,1,id+2,base,tag2);
    assert fresh;
    return !stale && fresh;
}
