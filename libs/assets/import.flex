// Native, synchronous and reentrant. No process-wide allocator or last-error
// state. An optional error output receives a pointer to a static diagnostic.
import "gltf.flex";
import "obj.flex";
import "abc-read.flex";

fn asset_read_pose_ex(path,scene,animation,seconds,error) {
    if error {store64(error,0);}
    if path && ax_ext(path,".abc") {
        let reader=asset_abc_reader(path);let mesh=0;
        if reader && (scene== -1 || scene==0) && (animation== -1 || animation==0) {
            let frame=0;
            if animation==0 {frame=asset_abc_index(reader,seconds);}
            mesh=asset_abc_snapshot(reader,frame);
        }
        asset_abc_drop(reader);
        if !mesh && error {store64(error,"Expected a Flexscript world-space Alembic cache");}
        return mesh;
    }
    if !path || !load8(path) || ax_len(path)>4095 {
        if error {store64(error,"Invalid asset path");}return 0;
    }
    return asset_model_fd(syscall(2,path,0x80900,0,0,0,0),path,scene,animation,seconds,error);
}
// Own fd and open external buffers and images relative to path. This
// allows project readers to keep the dependency directory pinned.
fn asset_model_fd(fd,path,scene,animation,seconds,error) {
    if error {store64(error,0);}
    if !path || !load8(path) || ax_len(path)>4095 {return ax_close(fd);}
    let pool=ax_pool();if !pool {if error {store64(error,"Cannot allocate asset reader");}return ax_close(fd);}
    let file=ax_read_fd(pool,fd);let a=0;
    if file {
        if ax_ext(path,".gltf") || ax_ext(path,".glb") || (load64(file+8)>=4 && ax_word32(load64(file))==0x46546c67) {
            a=ag_import(pool,path,file,scene,animation,seconds);
        }else if ax_ext(path,".obj") && scene== -1 && animation== -1 {
            a=ao_import(pool,path,file);
        }else {ax_error(pool,"Unknown asset format");}
    }
    if !a && error {ax_error(pool,"Asset import failed");store64(error,load64(pool+32));}
    ax_release(pool);return a;
}
fn asset_read_pose(path,scene,animation,seconds) {return asset_read_pose_ex(path,scene,animation,seconds,0);}
fn asset_read_ex(path,scene,error) {return asset_read_pose_ex(path,scene,-1,0,error);}
fn asset_read_scene(path,scene) {return asset_read_ex(path,scene,0);}
fn asset_read(path) {return asset_read_ex(path,-1,0);}
