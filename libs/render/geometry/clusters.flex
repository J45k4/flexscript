// Automatic, bounded mesh preprocessing. Input: mm triangle soup, RGB per face.
// Spatial patches have <=128 triangles. Shared patch vertices, open/nonmanifold
// edges and material seams are locked. Endpoint collapses satisfy the link
// condition and preserve face orientation. No source triangle is simply dropped.
// Three nested representations per patch; original vertices/colours at level0.
// Conservative error is the sum of endpoint travel (L1) along collapse chains.
// Prototype coarse error ceiling:250mm in model space; small features cannot
// travel metres merely to reach a requested triangle count.
// Scope: opaque, unskinned position/face-colour meshes, <=4096 triangles.
import "attributes.flex";
global mcb_attribute_records=0;global mcb_attribute_source=0;global mcb_attribute_corner=0;
global mcb_vertex_attributes=0;global mcb_output_vertices=0;
// Flat shading derives its normal from the emitted face: endpoint travel
// alone does not bound a change in its lighting.
global mcb_flat_normal_guard=1;global mcb_face_normals=0;
global mcb_attribute_lineage=0;global mcb_vertex_lineage=0;global mcb_output_lineage=0;
global mcb_points=0;
global mcb_indices=0;
global mcb_colors=0;
global mcb_groups=0;
global mcb_locks=0;
global mcb_vertices=0;
global mcb_triangles=0;
global mcb_patches=0;
global mcb_work=0;
global mcb_work_count=0;
global mcb_errors=0;
global mcb_neighbors=0;
global mcb_output=0;
global mcb_output_count=0;
global mcb_meta=0;
global mcb_resource_count=0;
global mcb_normals=0;
global mcb_heads=0;global mcb_links=0;global mcb_alive=0;
global mcb_vertex_lookup=0;global mcb_vertex_colors=0;
global mcb_ids=0;
global mcb_seams=0;
global mcb_seam_mask=0;
// Leaf defaults also keep the independent regression builder reproducible.
// Parent groups deliberately remove internal partition locks and allow larger
// conservative errors; their exterior boundaries remain locked.
global mcb_partition_limit=128;global mcb_error_limit=250;
fn mcb_check(ok,message) {if !ok {return 1/0;}return 0;}
fn mcb_seam(x,y,z) {
 let slot=((x*73856093)^(y*19349663)^(z*83492791))&mcb_seam_mask;
 while load64(mcb_seams+slot*32+24)!=0 && (load64(mcb_seams+slot*32)!=x || load64(mcb_seams+slot*32+8)!=y || load64(mcb_seams+slot*32+16)!=z) {slot=(slot+1)&mcb_seam_mask;}return mcb_seams+slot*32;
}
fn mcb_abs(n) {if n<0 {return -n;}return n;}
fn mcb_lineage_join(dst,src) {if load64(src)<load64(dst) {store64(dst,load64(src));}if load64(src+8)>load64(dst+8) {store64(dst+8,load64(src+8));}return 0;}
fn mcb_pos(v,a) {return load64(mcb_points+(v*3+a)*8);}
fn mcb_vertex(p) {
 let slot=((load64(p)*73856093)^(load64(p+8)*19349663)^(load64(p+16)*83492791))&32767;
 let smooth=0;if mcb_attribute_records {smooth=ma_smooth(mcb_attribute_source);}
 if smooth {let a=0;while a<3 {slot=((slot*31)^ma_normal(mcb_attribute_source,mcb_attribute_corner*3+a))&32767;a=a+1;}slot=((slot*31)^ma_colour(mcb_attribute_source,mcb_attribute_corner))&32767;}
 while load64(mcb_vertex_lookup+slot*8) {let v=load64(mcb_vertex_lookup+slot*8)-1;let same=mcb_pos(v,0)==load64(p) && mcb_pos(v,1)==load64(p+8) && mcb_pos(v,2)==load64(p+16);
  if mcb_attribute_records {let attr=mcb_vertex_attributes+v*40;if load64(attr)!=1+smooth {same=0;}if smooth {let a=0;while a<3 {if load64(attr+8+a*8)!=ma_normal(mcb_attribute_source,mcb_attribute_corner*3+a) {same=0;}a=a+1;}if load64(attr+32)!=ma_colour(mcb_attribute_source,mcb_attribute_corner) {same=0;}}}
  if same {return v;}slot=(slot+1)&32767;}
 let v=mcb_vertices;store64(mcb_vertex_lookup+slot*8,v+1);
 mcb_check(v<12288,"cluster vertex bound");let a=0;while a<3 {let x=load64(p+a*8);mcb_check(mcb_abs(x)<=2000000000000,"cluster coordinate bound");store64(mcb_points+(v*3+a)*8,x);a=a+1;}
 if mcb_attribute_records {let attr=mcb_vertex_attributes+v*40;store64(attr,1+smooth);if smooth {a=0;while a<3 {store64(attr+8+a*8,ma_normal(mcb_attribute_source,mcb_attribute_corner*3+a));a=a+1;}store64(attr+32,ma_colour(mcb_attribute_source,mcb_attribute_corner));}}
 if mcb_attribute_lineage {store64(mcb_vertex_lineage+v*16,1024);store64(mcb_vertex_lineage+v*16+8,-1);}mcb_vertices=v+1;return v;
}
fn mcb_attribute_equal(a,b) {if !mcb_attribute_records {return 1;}let x=mcb_vertex_attributes+a*40;let y=mcb_vertex_attributes+b*40;if load64(x)!=load64(y) {return 0;}if load64(x)==1 {return 1;}let k=1;while k<5 {if load64(x+k*8)!=load64(y+k*8) {return 0;}k=k+1;}return 1;}
fn mcb_index(t,k) {return load64(mcb_indices+(t*3+k)*8);}
fn mcb_has(t,v) {return mcb_index(t,0)==v || mcb_index(t,1)==v || mcb_index(t,2)==v;}
// Original incidence uses one link per distinct vertex in each face, including
// degenerate input. Counting faces rather than edge occurrences preserves the
// conservative locks on nonmanifold, duplicate and repeated-vertex triangles.
fn mcb_boundaries() {
 let v=0;while v<mcb_vertices {store64(mcb_heads+v*8,0);store64(mcb_errors+v*8,-1);store64(mcb_vertex_colors+v*8,-1);v=v+1;}
 let i=0;while i<mcb_triangles {let g=load64(mcb_groups+i*8);let c=load64(mcb_colors+i*8);let k=0;
  while k<3 {v=mcb_index(i,k);let group=load64(mcb_errors+v*8);let color=load64(mcb_vertex_colors+v*8);if (group>=0 && group!=g) || (color>=0 && color!=c) {store64(mcb_locks+v*8,1);}store64(mcb_errors+v*8,g);store64(mcb_vertex_colors+v*8,c);
   if (k==0 || mcb_index(i,0)!=v) && (k<2 || mcb_index(i,1)!=v) {let link=i*3+k;store64(mcb_links+link*8,load64(mcb_heads+v*8));store64(mcb_heads+v*8,link+1);}k=k+1;
  }i=i+1;
 }
 i=0;while i<mcb_triangles {let k=0;while k<3 {let a=mcb_index(i,k);let b=mcb_index(i,(k+1)%3);let uses=0;let link=load64(mcb_heads+a*8);
   while link && uses<3 {if mcb_has((link-1)/3,b) {uses=uses+1;}link=load64(mcb_links+(link-1)*8);}if uses!=2 {store64(mcb_locks+a*8,1);store64(mcb_locks+b*8,1);}k=k+1;
  }i=i+1;
 }return 0;
}
fn mcb_center(t,a) {return (mcb_pos(mcb_index(t,0),a)+mcb_pos(mcb_index(t,1),a)+mcb_pos(mcb_index(t,2),a))/3;}
// Recursive spatial bisection yields bounded patches without depending on
// triangle source order. All cuts are at triangle boundaries.
fn mcb_partition(ids,n) {
 if n<=mcb_partition_limit {let i=0;while i<n {store64(mcb_groups+load64(ids+i*8)*8,mcb_patches);i=i+1;}mcb_patches=mcb_patches+1;return 0;}
 let axis=0;let widest=-1;let a=0;while a<3 {let lo=1000000000000000;let hi=-1000000000000000;let i=0;while i<n {let v=mcb_center(load64(ids+i*8),a);if v<lo {lo=v;}if v>hi {hi=v;}i=i+1;}if hi-lo>widest {widest=hi-lo;axis=a;}a=a+1;}
 let i=1;while i<n {let t=load64(ids+i*8);let c=mcb_center(t,axis);let j=i;while j>0 && mcb_center(load64(ids+(j-1)*8),axis)>c {store64(ids+j*8,load64(ids+(j-1)*8));j=j-1;}store64(ids+j*8,t);i=i+1;}
 let half=n/2;mcb_partition(ids,half);mcb_partition(ids+half*8,n-half);return 0;
}
fn mcb_w(t,k) {return load64(mcb_work+(t*4+k)*8);}
fn mcb_whas(t,v) {return mcb_w(t,0)==v || mcb_w(t,1)==v || mcb_w(t,2)==v;}
fn mcb_normal(t,replace,with,out) {
 let a=mcb_w(t,0);let b=mcb_w(t,1);let c=mcb_w(t,2);if a==replace {a=with;}if b==replace {b=with;}if c==replace {c=with;}
 let ux=mcb_pos(b,0)-mcb_pos(a,0);let uy=mcb_pos(b,1)-mcb_pos(a,1);let uz=mcb_pos(b,2)-mcb_pos(a,2);
 let vx=mcb_pos(c,0)-mcb_pos(a,0);let vy=mcb_pos(c,1)-mcb_pos(a,1);let vz=mcb_pos(c,2)-mcb_pos(a,2);
 // Long sector/planet edges are scaled before cross products. Ambiguous
 // near-degenerate normals reject a collapse; original geometry stays exact.
 let largest=mcb_abs(ux);if mcb_abs(uy)>largest {largest=mcb_abs(uy);}if mcb_abs(uz)>largest {largest=mcb_abs(uz);}if mcb_abs(vx)>largest {largest=mcb_abs(vx);}if mcb_abs(vy)>largest {largest=mcb_abs(vy);}if mcb_abs(vz)>largest {largest=mcb_abs(vz);}
 let scale=(largest+99999)/100000;if scale>1 {ux=ux/scale;uy=uy/scale;uz=uz/scale;vx=vx/scale;vy=vy/scale;vz=vz/scale;}
 // Normalize by the largest component before dot products to avoid overflow.
 let nx=uy*vz-uz*vy;let ny=uz*vx-ux*vz;let nz=ux*vy-uy*vx;let s=mcb_abs(nx);if mcb_abs(ny)>s {s=mcb_abs(ny);}if mcb_abs(nz)>s {s=mcb_abs(nz);}if !s {return 0;}
 store64(out,nx*10000/s);store64(out+8,ny*10000/s);store64(out+16,nz*10000/s);return 1;
}
// Rebuild the small group's vertex/face incidence after each accepted collapse.
// Topology and duplicate-face checks then touch only the endpoint stars, rather
// than rescanning every triangle for every candidate edge.
fn mcb_adjacency() {
 let v=0;while v<mcb_vertices {store64(mcb_heads+v*8,0);v=v+1;}mcb_alive=0;let i=0;
 while i<mcb_work_count {if mcb_w(i,0)>=0 {mcb_alive=mcb_alive+1;let k=0;while k<3 {let v=mcb_w(i,k);let link=i*3+k;store64(mcb_links+link*8,load64(mcb_heads+v*8));store64(mcb_heads+v*8,link+1);k=k+1;}}i=i+1;}return 0;
}
fn mcb_star_flags(v,flags) {let link=load64(mcb_heads+v*8);while link {let i=(link-1)/3;let k=0;while k<3 {let p=mcb_neighbors+mcb_w(i,k);if !flags {store8(p,0);}else {store8(p,load8(p)|flags);}k=k+1;}link=load64(mcb_links+(link-1)*8);}return 0;}
fn mcb_duplicate(i,a,b,v) {
 let link=load64(mcb_heads+v*8);while link {let j=(link-1)/3;if j!=i && !(mcb_whas(j,a) && mcb_whas(j,b)) {let shared=0;let k=0;while k<3 {let x=mcb_w(i,k);if x==a {x=b;}let q=0;while q<3 {let y=mcb_w(j,q);if y==a {y=b;}if x==y {shared=shared+1;}q=q+1;}k=k+1;}if shared==3 {return 1;}}link=load64(mcb_links+(link-1)*8);}return 0;
}
fn mcb_can_collapse(a,b,na,nb) {
 if a==b || load64(mcb_locks+a*8) || mcb_alive<=4 || !mcb_attribute_equal(a,b) {return 0;}
 mcb_star_flags(a,0);mcb_star_flags(b,0);mcb_star_flags(a,1);mcb_star_flags(b,2);let edge=0;let common=0;let link=load64(mcb_heads+a*8);
 while link {let i=(link-1)/3;if mcb_whas(i,b) {edge=edge+1;}let k=0;while k<3 {let v=mcb_w(i,k);if v!=a && v!=b && load8(mcb_neighbors+v)==3 {common=common+1;store8(mcb_neighbors+v,4);}k=k+1;}link=load64(mcb_links+(link-1)*8);}
 if edge!=2 || common!=2 {return 0;}link=load64(mcb_heads+a*8);
 while link {let i=(link-1)/3;if !mcb_whas(i,b) {
  if !mcb_normal(i,-1,-1,na) || !mcb_normal(i,a,b,nb) {return 0;}
  let dot=load64(na)*load64(nb)+load64(na+8)*load64(nb+8)+load64(na+16)*load64(nb+16);if dot<=0 {return 0;}
  if mcb_flat_normal_guard && mcb_attribute_records && load64(mcb_vertex_attributes+a*40)==1 {
   let k=0;while k<3 {if mcb_abs(load64(nb+k*8)-load64(mcb_face_normals+(i*3+k)*8))>2 {return 0;}k=k+1;}
  }
  if mcb_duplicate(i,a,b,a) || mcb_duplicate(i,a,b,b) {return 0;}
 }link=load64(mcb_links+(link-1)*8);}return 1;
}
fn mcb_simplify(target) {
 let na=mcb_normals;let nb=mcb_normals+24;let alive=mcb_work_count;let i=0;while i<mcb_work_count {if mcb_w(i,0)<0 {alive=alive-1;}i=i+1;}mcb_adjacency();
 while alive>target {
  let best=-1;let dest=-1;let cost=1000000000;i=0;
  while i<mcb_work_count {if mcb_w(i,0)>=0 {let k=0;while k<3 {let a=mcb_w(i,k);let j=0;while j<3 {let b=mcb_w(i,j);if a!=b && !load64(mcb_locks+a*8) {
   let d=mcb_abs(mcb_pos(a,0)-mcb_pos(b,0))+mcb_abs(mcb_pos(a,1)-mcb_pos(b,1))+mcb_abs(mcb_pos(a,2)-mcb_pos(b,2));
   if d+load64(mcb_errors+a*8)<=mcb_error_limit && d<cost && mcb_can_collapse(a,b,na,nb) {best=a;dest=b;cost=d;}
  }j=j+1;}k=k+1;}}i=i+1;}
  if best<0 {return alive;}
  let err=load64(mcb_errors+best*8)+cost;if err>load64(mcb_errors+dest*8) {store64(mcb_errors+dest*8,err);}
  if mcb_attribute_lineage {mcb_lineage_join(mcb_vertex_lineage+dest*16,mcb_vertex_lineage+best*16);}
  i=0;while i<mcb_work_count {if mcb_w(i,0)>=0 {let k=0;while k<3 {if mcb_w(i,k)==best {store64(mcb_work+(i*4+k)*8,dest);}k=k+1;}if mcb_w(i,0)==mcb_w(i,1) || mcb_w(i,0)==mcb_w(i,2) || mcb_w(i,1)==mcb_w(i,2) {store64(mcb_work+i*32,-1);alive=alive-1;}}i=i+1;}mcb_adjacency();
 }
 return alive;
}
fn mcb_save(patch,level) {
 let meta=mcb_meta+(patch*3+level)*72;store64(meta,mcb_output_count);let error=0;let count=0;let i=0;
 while i<mcb_work_count {if mcb_w(i,0)>=0 {
  mcb_check(mcb_output_count<12288,"cluster geometry output bound");let dst=mcb_output+mcb_output_count*80;let lineage=mcb_output_lineage+mcb_output_count*16;if mcb_attribute_lineage {store64(lineage,1024);store64(lineage+8,-1);}let k=0;while k<3 {let v=mcb_w(i,k);store64(mcb_output_vertices+(mcb_output_count*3+k)*8,v);let a=0;while a<3 {store64(dst+(k*3+a)*8,mcb_pos(v,a));a=a+1;}if mcb_attribute_lineage {mcb_lineage_join(lineage,mcb_vertex_lineage+v*16);}if load64(mcb_errors+v*8)>error {error=load64(mcb_errors+v*8);}k=k+1;}
  store64(dst+72,mcb_w(i,3));mcb_output_count=mcb_output_count+1;count=count+1;
 }i=i+1;}
 mcb_check(count>0,"cluster must retain a coarse surface");store64(meta+8,count);store64(meta+16,error);
 if level>0 && count==load64(meta-72+8) && error==load64(meta-72+16) {mcb_output_count=load64(meta);store64(meta,load64(meta-72));}
 return 0;
}
fn mcb_build(soup,count) {
 mcb_check(count>0 && count<=4096,"cluster input triangle bound");mcb_vertices=0;mcb_triangles=count;mcb_patches=0;mcb_output_count=0;
 if !mcb_points {mcb_points=alloc(12288*24);mcb_indices=alloc(4096*24);mcb_colors=alloc(4096*8);mcb_groups=alloc(4096*8);mcb_locks=alloc(12288*8);mcb_errors=alloc(12288*8);mcb_neighbors=alloc(12288);mcb_work=alloc(4096*32);mcb_output=alloc(12288*80);mcb_meta=alloc(32*3*72);mcb_ids=alloc(4096*8);mcb_normals=alloc(48);mcb_heads=alloc(12288*8);mcb_links=alloc(4096*3*8);}
 if !mcb_vertex_lookup {mcb_vertex_lookup=alloc(32768*8);mcb_vertex_colors=alloc(12288*8);}
 if !mcb_vertex_attributes {mcb_vertex_attributes=alloc(12288*40);mcb_output_vertices=alloc(12288*24);}
 if !mcb_face_normals {mcb_face_normals=alloc(4096*24);}
 if mcb_attribute_lineage && !mcb_vertex_lineage {mcb_vertex_lineage=alloc(12288*16);mcb_output_lineage=alloc(12288*16);}
 let clear=0;while clear<32768 {store64(mcb_vertex_lookup+clear*8,0);clear=clear+1;}clear=0;while clear<12288 {store64(mcb_locks+clear*8,0);clear=clear+1;}
 let ids=mcb_ids;let i=0;while i<count {store64(ids+i*8,i);if mcb_attribute_records {mcb_attribute_source=mcb_attribute_records+i*128;}let k=0;while k<3 {mcb_attribute_corner=k;let v=mcb_vertex(soup+i*80+k*24);store64(mcb_indices+(i*3+k)*8,v);if mcb_attribute_lineage {mcb_lineage_join(mcb_vertex_lineage+v*16,mcb_attribute_lineage+i*16);}k=k+1;}store64(mcb_colors+i*8,load64(soup+i*80+72));i=i+1;}
 mcb_partition(ids,count);mcb_check(mcb_patches<=32,"cluster patch bound");
 // Outer-page seams are locked too: independent worker pages must never
 // move a vertex shared by another page, even at a non-manifold point contact.
 if mcb_seams {let v=0;while v<mcb_vertices {let seam=mcb_seam(mcb_pos(v,0),mcb_pos(v,1),mcb_pos(v,2));if load64(seam+24)==-1 {store64(mcb_locks+v*8,1);}v=v+1;}}
 // Lock every shared partition/material vertex, and every non-manifold edge.
 mcb_boundaries();
 let patch=0;while patch<mcb_patches {
  mcb_work_count=0;i=0;while i<mcb_vertices {store64(mcb_errors+i*8,0);i=i+1;}
  i=0;while i<count {if load64(mcb_groups+i*8)==patch {let k=0;while k<3 {store64(mcb_work+(mcb_work_count*4+k)*8,mcb_index(i,k));k=k+1;}store64(mcb_work+(mcb_work_count*4+3)*8,load64(mcb_colors+i*8));mcb_work_count=mcb_work_count+1;}i=i+1;}
  if mcb_flat_normal_guard {i=0;while i<mcb_work_count {mcb_normal(i,-1,-1,mcb_face_normals+i*24);i=i+1;}}
  mcb_save(patch,0);mcb_simplify(mcb_work_count/2);mcb_save(patch,1);mcb_simplify(mcb_work_count/4);mcb_save(patch,2);
  // Bounds always include the original patch; endpoint collapses stay inside.
  let base=mcb_meta+patch*3*72;let first=load64(base);let n=load64(base+8);let a=0;while a<3 {let lo=1000000000000000;let hi=-1000000000000000;i=0;while i<n {let k=0;while k<3 {let x=load64(mcb_output+(first+i)*80+(k*3+a)*8);if x<lo {lo=x;}if x>hi {hi=x;}k=k+1;}i=i+1;}let l=0;while l<3 {store64(base+l*72+24+a*8,lo);store64(base+l*72+48+a*8,hi);l=l+1;}a=a+1;}
  patch=patch+1;
 }mcb_attribute_records=0;mcb_attribute_lineage=0;return mcb_patches;
}
fn mcb_emit_record(dst,index,rep) {
 let src=mcb_output+index*80;let k=0;while k<9 {store64(dst+k*8,load64(src+k*8));k=k+1;}k=9;while k<16 {store64(dst+k*8,load64(rep+k*8));k=k+1;}
 if ma_smooth(rep) {let v=0;while v<3 {let id=load64(mcb_output_vertices+(index*3+v)*8);let attr=mcb_vertex_attributes+id*40;mcb_check(load64(attr)==2,"smooth output attributes");k=0;while k<3 {store64(dst+(v*3+k)*8,ma_component(load64(src+(v*3+k)*8),load64(attr+8+k*8)));k=k+1;}let colour=load64(attr+32);if v==0 {store64(dst+72,colour);}if v==1 {store64(dst+72,load64(dst+72)|(colour<<24));}if v==2 {store64(dst+80,ma_material(rep)|4096|(colour<<16));}v=v+1;}}
 return 0;
}
