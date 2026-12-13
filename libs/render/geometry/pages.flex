// Partition a portable attribute stream into spatially coherent worker pages.
// Small inputs keep source order for a single direct clustering job.
import "attributes.flex";
global mp_ids=0;global mp_owner=0;global mp_starts=0;global mp_sizes=0;
global mp_pages=0;
fn mp_index(data,n) {
 if !data || n<1 || n>131072 {return 0;}
 if !mp_ids {mp_ids=alloc(131072*8);mp_owner=alloc(131072*8);mp_starts=alloc(256*8);mp_sizes=alloc(256*8);}
 mp_pages=0;
 let i=0;while i<n {store64(mp_ids+i*8,i);i=i+1;}
 if n>4096 {mp_partition(data,0,n);}
 return 1;
}
fn mp_center(data,t,a) {let p=data+t*128;return (ma_position(p,a)+ma_position(p,a+3)+ma_position(p,a+6))/3;}
fn mp_less(data,a,b,axis) {let x=mp_center(data,a,axis);let y=mp_center(data,b,axis);return x<y || (x==y && a<b);}
fn mp_partition(data,first,n) {
 if n<=512 {store64(mp_starts+mp_pages*8,first);store64(mp_sizes+mp_pages*8,n);let i=0;while i<n {store64(mp_owner+load64(mp_ids+(first+i)*8)*8,mp_pages+1);i=i+1;}mp_pages=mp_pages+1;return 0;}
 let axis=0;let width=-1;let a=0;while a<3 {let lo=1000000000000000;let hi=-lo;let i=0;while i<n {let v=mp_center(data,load64(mp_ids+(first+i)*8),a);if v<lo {lo=v;}if v>hi {hi=v;}i=i+1;}if hi-lo>width {axis=a;width=hi-lo;}a=a+1;}
 let left=first;let right=first+n-1;let middle=first+n/2;
 while left<right {let pivot=load64(mp_ids+((left+right)/2)*8);let i=left;let j=right;
  while i<=j {while mp_less(data,load64(mp_ids+i*8),pivot,axis) {i=i+1;}while mp_less(data,pivot,load64(mp_ids+j*8),axis) {j=j-1;}if i<=j {let t=load64(mp_ids+i*8);store64(mp_ids+i*8,load64(mp_ids+j*8));store64(mp_ids+j*8,t);i=i+1;j=j-1;}}
  if middle<=j {right=j;}else if middle>=i {left=i;}else {left=right;}
 }
 mp_partition(data,first,n/2);mp_partition(data,first+n/2,n-n/2);return 0;
}
