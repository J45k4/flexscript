import "../../libs/assets/import.flex";
import "../../libs/assets/export.flex";
import "../../libs/assets/geometry.flex";
import "check.flex";

fn check_glb(a,path) {
    check(asset_write_glb(a,path),"GLB export");let b=asset_read(path);
    check(b && asset_count(a)==asset_count(b) && asset_material_count(a)==asset_material_count(b),"GLB counts");
    let n=asset_count(a);check(h_bytes(asset_triangles(a),asset_triangles(b),80*n),"GLB world geometry and material IDs");
    check(h_bytes(asset_uvs(a),asset_uvs(b),48*n),"GLB UVs");
    let i=0;while i<n*9 {
        h_assert(near(load64(asset_normals(a)+i*8),load64(asset_normals(b)+i*8),1),"rounded GLB normals");i=i+1;
    }
    i=1;while i<=asset_material_count(a) {
        check(h_equal(asset_material_name(a,i),asset_material_name(b,i)) &&
            h_bytes(asset_material(a,i),asset_material(b,i),104),"GLB material factors and names");
        let s=0;while s<5 {
            let t=asset_material_texture(a,i,s);let u=asset_material_texture(b,i,s);
            if t || u {
                check(t && u && h_bytes(t+8,u+8,88) && asset_texture_size(t)==asset_texture_size(u) &&
                    h_bytes(asset_texture_bytes(t),asset_texture_bytes(u),asset_texture_size(t)),"GLB sampler, transform and bytes");
            }
            s=s+1;
        }
        i=i+1;
    }
    asset_free(b);return 1;
}
fn external_maps() {
    let panel=asset_read(fixture("panel.gltf"));let image=asset_material_texture(panel,1,0);
    h_save_bytes(output("maps/image one.png"),asset_texture_bytes(image),asset_texture_size(image),420);
    asset_free(panel);
    // One opaque orange pixel in lossless WebP.
    let bytes=h_unhex("524946461c000000574542505650384c100000002f000000000750b2fe47ff0311d1ff00");
    h_save_bytes(output("maps/light.webp"),bytes,36,420);
    let doc=h_read(fixture("panel.gltf"));let uri=doc+h_find(doc,"data:image/png");
    let old=h_slice(uri,h_find(uri,"\""));
    let file=output("external-image.gltf");
    h_save(file,h_replace(doc,old,"maps/image%20one.png"));
    let a=asset_read(file);let t=asset_material_texture(a,1,0);
    check(t && asset_texture_size(t)==70 && h_equal(asset_texture_uri(t),"maps/image%20one.png"),
        "external glTF image in subdirectory");asset_free(a);
    h_save(file,h_replace(doc,old,"maps/image%20one.png\",\"mimeType\":\"image/jpeg"));
    check(!asset_read(file),"mismatched declared image type");
    let lib=output("maps/layer.mtl");let obj=output("mapped.obj");
    h_save(lib,"newmtl paint\nKd .5 .5 .5\nmap_Kd image one.png\nmap_Ke light.webp\nKe 1 1 1\nnorm image one.png\n");
    h_save(obj,"mtllib maps/layer.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nvt .25 .75\nvt 1 .75\nvt .25 0\nusemtl paint\nf 1/1 2/2 3/3\n");
    a=asset_read(obj);t=asset_material_texture(a,1,0);let e=asset_material_texture(a,1,4);
    check(t && e && asset_material_texture(a,1,2) && h_equal(asset_texture_uri(t),"maps/image one.png") &&
        h_equal(asset_texture_mime(e),"image/webp") && h_bytes(asset_texture_bytes(e),bytes,36),
        "MTL-relative PNG, normal map and WebP");
    let uv=h_take(16);
    check(asset_texture_corner_uv(a,0,0,0,uv) && load64(uv)==16384 && load64(uv+8)==16384 &&
        load64(asset_uv(a,0,0)+8)==49152,"OBJ sampler flips V without changing raw UVs");
    check_glb(a,output("mapped.glb"));asset_free(a);
    h_save(lib,"newmtl paint\nmap_Kd ../maps/image one.png\n");
    check(!asset_read(obj),"traversal rejected in nested MTL map");
    return 1;
}
fn interchange() {
    let a=asset_read(fixture("panel.gltf"));let b=asset_read(fixture("concave.obj"));
    h_assert(a && b,"interchange fixture input");
    check_glb(a,output("panel.glb"));check_glb(b,output("concave.glb"));
    let c=asset_join(a,b);check_glb(c,output("joined.glb"));asset_free(c);
    check(asset_write_obj(b,output("round.obj")),"OBJ and MTL export");
    c=asset_read(output("round.obj"));
    check(c && asset_count(c)==5 && h_bytes(asset_triangles(c),asset_triangles(b),400) &&
        h_bytes(asset_uvs(c),asset_uvs(b),240),"OBJ round trip");
    check(h_bytes(asset_material(c,1),asset_material(b,1),80) &&
        h_bytes(asset_material(c,2),asset_material(b,2),80),"MTL factors");asset_free(c);
    check(asset_write_usda(b,output("concave.usda")) && asset_write_materialx(b,output("concave.mtlx")),"USD and MaterialX export");
    let usd=h_read(output("concave.usda"));let mx=h_read(output("concave.mtlx"));
    check(h_starts(usd,"#usda 1.0") && h_has(usd,"int[] indices = [0,1,2]") &&
        h_has(usd,"int[] indices = [3,4]") && h_has(usd,"primvars:st") && h_has(usd,"UsdPreviewSurface"),"USD face material subsets");
    check(h_has(mx,"<standard_surface name=\"Surface_2\"") && h_has(mx,"name=\"metalness\" type=\"float\" value=\"0.5\"") &&
        h_has(mx,"nodename=\"Surface_1\""),"MaterialX surface factors and connections");
    let target=output("keep.glb");h_save(target,"previous");
    ax_xyz(asset_normal(a,0,0),0,0,0);
    check(!asset_write_glb(a,target) && h_equal(h_read(target),"previous"),"failed GLB write preserves existing destination");
    check(!asset_write_glb(b,output("missing/directory.glb")) && !asset_write_obj(b,output("not safe.obj")),"bad output paths");
    asset_free(a);asset_free(b);return 1;
}
fn alembic() {
    let a=asset_read(fixture("concave.obj"));
    check(asset_write_alembic(a,output("concave.abc")),"static Alembic");
    let frames=ax_xyz(h_take(24),a,asset_translate(a,65536,0,0),asset_translate(a,131072,0,0));
    check(asset_write_alembic_frames(frames,3,24,output("moving.abc")),"three-sample Alembic");
    let bytes=h_read(output("moving.abc"));let size=h_file_size;
    check(h_starts(bytes,"Ogawa") && load8(bytes+5)==255 && load64(bytes+8)==size-56 &&
        load64(bytes+size-56)==6,"frozen Ogawa root and archive references");
    let root=bytes+size-56;let times=bytes+(load64(root+40)&0x7fffffffffffffff);
    check(load64(times)==48 && ax_word32(times+32)==3 &&
        load64(times+36)==f64_div(f64_from_i64(1),f64_from_i64(24)),"Alembic uniform time sampling");
    let indices=h_unhex("020000000100000000000000");let out=h_take(16);ab_key(indices,12,out);
    check(h_equal(h_hex(out,16),"395b06ea4831a46b1658804e565ebd04"),"Alembic numeric sample key");
    let fixed=asset_abc_reader(output("moving.abc"));
    check(fixed && asset_abc_frames(fixed)==3 && asset_abc_fps(fixed)==24,"read fixed cache");
    let still=asset_read(output("concave.abc"));let third=asset_abc_snapshot(fixed,2);
    asset_abc_drop(fixed);
    check(still && third && h_bytes(asset_triangles(still),asset_triangles(a),400) &&
        h_bytes(asset_triangles(third),asset_triangles(load64(frames+16)),400),"decoded frames outlive file");
    asset_free(still);asset_free(third);
    store64(asset_triangles(load64(frames+8))+72,2);
    check(!asset_write_alembic_frames(frames,3,24,output("bad.abc")) &&
        !asset_write_alembic_frames(frames,1,0,output("bad.abc")),"changing face sets and frame rate rejected");
    asset_free(a);asset_free(load64(frames+8));asset_free(load64(frames+16));return 1;
}
fn abc_matches(a,b,uv) {
    let n=asset_count(a);return n && b && asset_count(b)==n &&
        h_bytes(asset_triangles(a),asset_triangles(b),n*80) &&
        h_bytes(asset_normals(a),asset_normals(b),n*72) &&
        (!uv || h_bytes(asset_uvs(a),asset_uvs(b),n*48));
}
fn abc_mutations(path) {
    let file=output("corrupt.abc");let data=h_read(path);let size=h_file_size;
    let r=asset_abc_reader(path);let base=load64(r);
    let links=load64(load64(r+96)+8);
    let faces=abr_sample(r,links,0,4,128)-base;
    let counts=abr_sample(r,load64(r+56),0,4,128)-base;
    let positions=abr_sample(r,load64(r+40),0,36,1024)-base;
    let bounds=abr_buffer(r,load64(r+32),1,48,48,1)-base;
    asset_abc_drop(r);
    h_save_bytes(file,data,size-1,420);
    check(!asset_abc_reader(file),"truncated Ogawa group");
    let offset=load64(data+8);store64(data+8,0x7fffffffffffffff);
    h_save_bytes(file,data,size,420);check(!asset_abc_reader(file),"invalid Ogawa offset");store64(data+8,offset);
    let at=data+positions;store8(at,load8(at)^1);h_save_bytes(file,data,size,420);
    check(!asset_read(file),"corrupt point data");store8(at,load8(at)^1);
    // Recompute the numeric keys for malformed arrays. The structural
    // checks must reject them independently of sample corruption.
    at=data+faces;gpu_store_u32(at,99);ab_key(at,load64(at-24)-16,at-16);
    h_save_bytes(file,data,size,420);check(!asset_read(file),"face outside mesh");
    gpu_store_u32(at,1);ab_key(at,load64(at-24)-16,at-16);
    h_save_bytes(file,data,size,420);check(!asset_read(file),"duplicate face in material");
    data=h_read(path);at=data+counts;gpu_store_u32(at,4);ab_key(at,load64(at-24)-16,at-16);
    h_save_bytes(file,data,size,420);check(!asset_read(file),"nontriangle face");
    data=h_read(path);at=data+positions;gpu_store_u32(at,0x7fc00000);ab_key(at,load64(at-24)-16,at-16);
    h_save_bytes(file,data,size,420);check(!asset_read(file),"nonfinite cached point");
    data=h_read(path);at=data+bounds;store64(at,0x4080000000000000);ab_key(at,48,at-16);
    h_save_bytes(file,data,size,420);r=asset_abc_reader(file);
    let first=asset_abc_snapshot(r,0);
    check(first && !asset_abc_snapshot(r,1),"per-frame bounds");
    let dest=output("protected.usda");h_save(dest,"keep me");
    check(!asset_write_motion_usda(r,first,dest) && h_equal(h_read(dest),"keep me"),"bad motion cannot replace a USD layer");
    asset_free(first);asset_abc_drop(r);return 1;
}
// Check the property header separately from the time table used by our
// reader. The count, time index and length must switch widths together.
fn abc_header(r,n) {
    let root=load64(r)+load64(load64(r)+8)+8;
    let scene=abr_group(r,load64(root+16),3,3);
    let mesh=abr_group(r,load64(scene+8),3,65538);
    let props=abr_group(r,load64(mesh),2,2);
    let streams=abr_group(r,load64(props),6,7);
    let p=abr_data(r,load64(streams+(load64(streams-8)-1)*8),32,512);
    let wide=n>255;let stride=wide+1;let mask=255;if wide {mask=65535;}
    return p && (ax_word32(p)&12)==wide*4 && (ax_word32(p+4)&mask)==n &&
        (ax_word32(p+4+stride)&mask)==1 && (ax_word32(p+4+stride*2)&mask)==9 &&
        abr_equal(p+4+stride*3,9,".selfBnds");
}
fn abc_lengths() {
    let path=output("length.abc");let a=asset_grid(1,1,65536,32768);
    let b=asset_translate(a,8192,-24576,4352);let pair=asset_join(a,b);
    let frames=h_take(528*8);let i=0;
    while i<528 {store64(frames+8*i,a);i=i+1;}
    store64(frames+8*527,b);
    check(asset_write_alembic_frames(frames,528,24,path),"528-frame fixed topology");
    let r=asset_abc_reader(path);let sample=asset_abc_snapshot(r,527);
    check(r && abc_header(r,528) && abc_matches(b,sample,1),"long fixed mesh, final frame");
    asset_free(sample);asset_abc_drop(r);
    check(!asset_write_alembic_frames(frames,65536,24,path),"fixed count exceeds property width");
    let length=255;
    while length<=65535 {
        let c=asset_abc_open(path,1,2,1);i=0;
        while i<length {
            let m=a;if i%2 {m=b;}if i==length-1 {m=pair;}
            h_assert(asset_abc_frame(c,m),"growing stream");i=i+1;
        }
        check(asset_abc_close(c),"close growing stream");
        r=asset_abc_reader(path);
        check(r && asset_abc_frames(r)==length && abc_header(r,length),"sample count and header widths");
        let first=asset_abc_snapshot(r,0);let last=asset_abc_snapshot(r,length-1);
        let mid=asset_abc_snapshot(r,253);
        check(abc_matches(a,first,1) && abc_matches(b,mid,1) && abc_matches(pair,last,1) &&
            !asset_abc_snapshot(r,length),"UV, late material and old samples through column growth");
        check(asset_abc_index(r,0x7fffffffffffffff)==length-1 &&
            asset_abc_index(r,(length-2)*65536+32767)==length-2 &&
            asset_abc_index(r,(length-2)*65536+32768)==length-1,"long clock and end clamp");
        asset_free(first);asset_free(mid);asset_free(last);asset_abc_drop(r);
        if length==255 {length=256;}else if length==256 {length=65535;}else {length=65536;}
    }
    let saved=output("protected.abc");h_save(saved,"keep me");
    let c=asset_abc_open(saved,24,1,0);i=0;
    while i<65535 {h_assert(asset_abc_frame(c,a),"maximum stream");i=i+1;}
    check(!asset_abc_frame(c,a) && !asset_abc_close(c) && h_equal(h_read(saved),"keep me"),
        "65536th sample invalidates temporary archive only");
    asset_free(a);asset_free(b);asset_free(pair);return 1;
}
fn abc_streaming() {
    let path=output("changing.abc");let saved=output("protected.abc");
    let a=asset_box(65536,32768,8192);let b=asset_grid(4,2,65536,32768);
    let both=asset_join(a,b);let only=asset_clone(both);let i=0;
    while i<asset_count(only) {store64(asset_triangle(only,i)+72,2);i=i+1;}
    let c=asset_abc_open(path,30,3,1);
    check(c && asset_abc_frame(c,a) && asset_abc_frame(c,both) && asset_abc_frame(c,only) &&
        asset_abc_frame(c,b) && asset_abc_close(c),"stream varying topology and empty face sets");
    let r=asset_abc_reader(path);
    check(r && asset_abc_frames(r)==4 && asset_abc_fps(r)==30 && !asset_abc_snapshot(r,-1) &&
        !asset_abc_snapshot(r,4),"cache clock and out-of-range frames");
    let usd=output("changing.usda");
    check(!asset_write_motion_usda(r,a,usd) && asset_write_motion_usda(r,both,usd),"changing USD mesh needs the full palette");
    let clip=h_read(usd);
    check(h_has(clip,"endTimeCode = 3") && h_has(clip,"timeCodesPerSecond = 30") &&
        h_has(clip,"indices.timeSamples") && h_has(clip,"primvars:st.timeSamples") && h_has(clip,"2: []"),"animated UVs and late subsets");
    let sequence=h_take(32);ax_xyz(sequence,a,both,only);store64(sequence+24,b);i=3;
    while i>=0 {
        let q=asset_abc_snapshot(r,i);
        check(abc_matches(load64(sequence+8*i),q,1) && asset_material_count(q)==2 &&
            h_equal(asset_material_name(q,2),"Material_2"),"random read with material and all corner data");
        asset_free(q);i=i-1;
    }
    asset_abc_drop(r);let err=h_take(8);
    check(!asset_read_pose_ex(path,1,0,0,err) && load64(err) && !asset_read_pose(path,-1,1,0),"cache has one scene and clip");
    let early=asset_read_pose(path,-1,0,-1);let late=asset_read_pose(path,-1,0,99999999);
    let sample=asset_read_pose(path,0,0,1180);
    check(abc_matches(a,early,1) && abc_matches(b,late,1) && abc_matches(both,sample,1),"nearest time and clamping");
    asset_free(early);asset_free(late);asset_free(sample);
    abc_mutations(path);h_save(saved,"keep me");
    check(!asset_abc_open(saved,0,1,1) && !asset_abc_open(saved,1001,1,0) &&
        !asset_abc_open(saved,1,4097,0) && !asset_abc_open(saved,1,0,0) &&
        !asset_abc_open(saved,1,1,2) && !asset_abc_open("",1,1,1),"invalid stream parameters");
    c=asset_abc_open(saved,24,1,0);check(c && !asset_abc_close(c),"empty cache");
    c=asset_abc_open(saved,24,1,0);check(c && asset_abc_frame(c,a) && !asset_abc_abort(c),"cancel cache");
    c=asset_abc_open(saved,24,1,0);
    check(c && asset_abc_frame(c,a) && !asset_abc_frame(c,both) && !asset_abc_frame(c,b) &&
        !asset_abc_close(c),"failed append blocks close");
    c=asset_abc_open(saved,24,1,1);store64(load64(b+56)+8,2);
    check(c && !asset_abc_frame(c,b) && !asset_abc_close(c),"reject missing UV");
    check(h_equal(h_read(saved),"keep me"),"failed streams preserve destination");
    c=asset_abc_open(path,1000,1,0);i=0;
    while i<255 {h_assert(asset_abc_frame(c,a),"compact stream");i=i+1;}
    check(asset_abc_close(c),"close compact stream");
    r=asset_abc_reader(path);sample=asset_abc_snapshot(r,254);
    check(asset_abc_frames(r)==255 && asset_abc_fps(r)==1000 && abc_matches(a,sample,0) &&
        asset_attributes(sample,1)==2,"last sample without UV");
    let hold=output("still.usda");
    check(asset_write_motion_usda(r,a,hold) && !h_has(h_read(hold),"primvars:st") &&
        !h_has(h_read(hold),"1: ["),"collapse identical poses without UVs");
    asset_abc_drop(r);asset_free(sample);
    asset_free(a);asset_free(b);asset_free(both);asset_free(only);return 1;
}
fn hdr() {
    let h=asset_hdr_create(16,8);let i=0;
    while i<128 {ax_xyz(asset_hdr_pixels(h)+i*24,(i%16)*65536,65536,32768);i=i+1;}
    check(asset_hdr_write(h,output("linear.hdr")),"RGBE export");
    let b=asset_hdr_read(output("linear.hdr"));check(b && asset_hdr_width(b)==16 && asset_hdr_height(b)==8,"RGBE dimensions");
    check(h_bytes(asset_hdr_pixels(h),asset_hdr_pixels(b),128*24),"RGBE RLE packets and range above one");
    let out=h_take(24);
    check(asset_hdr_direction(b,65536,0,0,out) && xyz_is(out,491520,65536,32768),"HDR direction sampling");
    check(asset_hdr_sample(b,0,65536,out) && load64(out)==491520 && asset_hdr_sample(b,65536,0,out) &&
        load64(out)==491520,"longitude wrap and pole clamp");
    check(!asset_hdr_direction(b,0,0,0,out) && !asset_hdr_pixel(h,16,0),"HDR bounds");
    asset_hdr_free(h);asset_hdr_free(b);
    let s=h_buffer();h_text(s,"#?RADIANCE\r\nFORMAT=32-bit_rle_rgbe\r\n\r\n+Y 2 -X 2\r\n");
    h_append(s,h_unhex("80000081008000810000808101010101"),16);
    h_save_bytes(output("legacy.hdr"),h_data(s),h_size(s),420);b=asset_hdr_read(output("legacy.hdr"));
    check(b && xyz_is(asset_hdr_pixel(b,1,1),65536,0,0) && xyz_is(asset_hdr_pixel(b,0,0),0,0,65536),"legacy RLE and axis reversal");asset_hdr_free(b);
    let data=h_read(output("linear.hdr"));let n=h_file_size;
    h_save_bytes(output("bad.hdr"),data,n-1,420);check(!asset_hdr_read(output("bad.hdr")),"truncated RGBE scanline");
    let offset=h_find(data,"+X 16\n")+6;store8(data+offset+4,0);
    h_save_bytes(output("bad.hdr"),data,n,420);check(!asset_hdr_read(output("bad.hdr")),"zero-length RGBE packet");return 1;
}
fn voxel(s,i,x,y,z,d) {let p=s+i*32;ax_xyz(p,x,y,z);store64(p+24,d);return p;}
fn volume() {
    let s=h_take(320);
    voxel(s,0,0,0,0,32768);voxel(s,1,1,1,1,16384);voxel(s,2,9,9,10,81920);
    voxel(s,3,-1,-1,-1,65536);voxel(s,4,126,126,126,49152);
    voxel(s,5,129,130,131,65536);voxel(s,6,1048576,-1048576,4097,4096);
    voxel(s,7,9,9,9,131072);voxel(s,8,1024,1024,1024,2048);
    check(asset_vdb_write(output("density.vdb"),s,9,32768),"OpenVDB sparse mixed signs and levels");
    let data=h_read(output("density.vdb"));let size=h_file_size;
    check(load64(data)==0x56444220 && ax_word32(data+8)==225 && load64(data+100)==124 &&
        load64(data+116)==size && load64(data+108)<size,"VDB header and offsets");
    check(asset_vdb_write(output("void.vdb"),0,0,16384),"empty VDB");
    let d=h_zero(h_take(8*210),8*210);store64(d+8*209,81920);store64(d+8*125,32768);
    check(asset_vdb_write_dense(output("dense.vdb"),d,10,7,3,-4,-3,-1,16384),"dense VDB lattice");
    let heat=h_zero(h_take(8*210),8*210);let fuel=h_zero(h_take(8*210),8*210);
    store64(heat,207872);store64(heat+8*51,4096);let fields=h_take(48);
    ax_xyz(fields,"density",d,"heat");ax_xyz(fields+24,heat,"fuel",fuel);
    let path=output("fields.vdb");
    check(asset_vdb_write_fields(path,fields,3,10,7,3,-4,-3,-1,16384),"three independent VDB fields");
    let saved=h_read(path);let length=h_file_size;
    check(ax_word32(saved+61)==3 && load64(saved+116)<length,"first grid has a successor");
    let grids=h_take(144);let fine=h_zero(h_take(8*7),8*7);
    store64(fine+8*3,32768);store64(fine+8*6,131072);
    asset_vdb_grid(grids,"gas",d,10,7,3,-4,-3,-1,16384);
    asset_vdb_grid(grids+72,"detail",fine,7,1,1,-2,0,0,8192);
    check(asset_vdb_write_grids(output("resolution.vdb"),grids,2),"different spatial resolutions in one VDB");
    store64(grids+72+40,2147483646);
    check(!asset_vdb_write_grids(path,grids,2) && !asset_vdb_write_grids(path,grids,0) &&
        !asset_vdb_write_grids(path,0,2),"reject lattice overflow and missing grids");
    store64(fields+32,"heat");
    check(!asset_vdb_write_fields(path,fields,3,10,7,3,-4,-3,-1,16384),"reject duplicate field");
    store64(fields+32,"fuel");store64(fuel+8,-1);
    check(!asset_vdb_write_fields(path,fields,3,10,7,3,-4,-3,-1,16384) &&
        h_bytes(h_read(path),saved,length) && h_file_size==length,"failed last grid preserves the prior file");
    voxel(s,9,0,0,0,32768);
    check(!asset_vdb_write(output("invalid.vdb"),s,10,32768) &&
        !asset_vdb_write_dense(output("invalid.vdb"),d,10,7,3,0,0,0,-1),"duplicate and invalid grid samples");
    return 1;
}
fn main() {interchange();external_maps();alembic();abc_streaming();abc_lengths();hdr();volume();return checked("Interchange");}
