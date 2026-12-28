import "native-safety-access.flex";
import "native-safety-allocator.flex";
import "native-safety-control.flex";
import "native-safety-io.flex";
import "native-safety-init.flex";
import "native-objects.flex";

// Compose the checked operations for two successive allocations. Even
// when mmap returns exactly the same base and size, every original byte
// alias selects the cleared record and its new counterpart is usable.
requires id>0 && id<4194303;
requires n>0 && n<=0xffffffff && base>0 && base<=0x7fffffffffffffff-n;
requires offset>=0 && offset<n;
requires writable_bytes(8192,112);
modifies output_size,nx_failure,nm_directory,nm_next,nm_depth,bytes(8192,112);
ensures result==1;
fn sf_recycle(id,base,n,offset) {
    let tag=sf_allocate(16384,n,id,base);
    let old_handle=sf_publish(16384,id);
    assert old_handle==id<<40 && tag>0;
    let whole=sf_span(16384,old_handle,n,id+1,base,tag);
    assert whole;
    let old_base=sf_retire(base,0,n,n,tag>>32,0);
    assert old_base==0;
    let tag2=sf_allocate(16384,n,id+1,base);
    let new_handle=sf_publish(16384,id+1);
    assert new_handle==(id+1)<<40 && tag2>0;
    let a=sf_alias(old_handle,id,offset);
    let b=sf_alias(new_handle,id+1,offset);
    assert a>>40==id && b>>40==id+1;
    assert (a&0xffffffffff)==offset && (b&0xffffffffff)==offset;
    let stale=sf_span(16384,a,1,id+2,old_base,tag);
    assert !stale;
    assert (tag2&0xffffffff)==n;
    assert ((b>>40)&0xffffff)<id+2;
    proof {sf_interior(b,tag2);}
    let fresh=sf_span(16384,b,1,id+2,base,tag2);
    assert fresh;
    return !stale && fresh;
}
