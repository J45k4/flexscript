// Conservative camera-to-bounds distance and three-level error selection.
// Error tables store one i64 per level, finest first, in milli-pixels.
fn bg_bounds_distance(lo,hi,x,y,z,minimum) {let d=minimum;let a=0;while a<3 {let eye=x;if a==1 {eye=y;}if a==2 {eye=z;}let v=load64(lo+a*8)-eye;if v<0 {v=eye-load64(hi+a*8);}if v>d {d=v;}a=a+1;}return d;}
fn hg_level(errors,threshold) {
 let level=2;
 while level>0 && load64(errors+level*8)>threshold {level=level-1;}
 return level;
}
// Validate a complete binary tree in postorder. The caller has already
// checked the byte ranges: 216 bytes per patch, 128 bytes per tree node.
// Parent geometry may be empty (a routing node), never a partial child cut.
fn hg_validate_tree(meta,tree,patches,nodes,count,original,limit) {
 if !meta || !tree || patches<1 || patches>1048576 || nodes!=2*patches-1 || count<1 || original<1 || limit<1 {return 0;}
 let id=0;while id<nodes {let n=tree+id*128;let first=load64(n);let size=load64(n+8);let error=load64(n+16);let parent=load64(n+88);
  if first<0 || first>count || size<0 || size>limit || size>count-first || error<0 || error>40000000000000 || (id==nodes-1 && parent!= -1) || (id<nodes-1 && (parent<=id || parent>=nodes)) {return 0;}
  let a=0;while a<3 {if load64(n+24+a*8)>load64(n+48+a*8) {return 0;}a=a+1;}
  if id<patches {let m=meta+id*216;let k=0;while k<9 {if load64(n+k*8)!=load64(m+144+k*8) {return 0;}k=k+1;}if first!=load64(m+144) || size!=load64(m+152) || error!=load64(m+160) || load64(n+72)!= -1 || load64(n+80)!= -1 || load64(n+96)!=id || load64(n+104)!=0 || load64(n+112)!=load64(m+8) || load64(n+120)!=size {return 0;}}
  else {let left=load64(n+72);let right=load64(n+80);if left<0 || right<0 || left>=id || right>=id || left==right || load64(n+96)!= -1 {return 0;}let l=tree+left*128;let r=tree+right*128;
   if load64(l+88)!=id || load64(r+88)!=id || error<load64(l+16) || error<load64(r+16) || load64(n+112)!=load64(l+112)+load64(r+112) {return 0;}
   let a=0;while a<3 {if load64(n+24+a*8)>load64(l+24+a*8) || load64(n+24+a*8)>load64(r+24+a*8) || load64(n+48+a*8)<load64(l+48+a*8) || load64(n+48+a*8)<load64(r+48+a*8) {return 0;}a=a+1;}let depth=load64(l+104);if load64(r+104)>depth {depth=load64(r+104);}if load64(n+104)!=depth+1 {return 0;}let floor=load64(l+120)+load64(r+120);if size {if size>=floor {return 0;}floor=size;}if load64(n+120)!=floor {return 0;}
  }id=id+1;
 }return load64(tree+(nodes-1)*128+112)==original;
}
