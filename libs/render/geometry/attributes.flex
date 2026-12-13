// Portable flat/smooth geometry records, sixteen i64 words per triangle.
// Flat ABI stays unchanged. A smooth record sets material bit12; each position
// word packs signed42-bit mm and a21-bit normal component biased by1,000,000.
// Colours0/1 share word9; colour2 occupies material bits16..39. No pointers or
// floating-point values enter compressed pages or persistent identities.
global ma_scratch=0;
fn ma_buffer(which) {if !ma_scratch {ma_scratch=alloc(304);}if which {return ma_scratch+176;}return ma_scratch;}
fn ma_smooth(p) {return (load64(p+80)&4096)!=0;}
fn ma_material(p) {if ma_smooth(p) {return load64(p+80)&4095;}return load64(p+80);}
fn ma_coordinate(word) {let v=word&4398046511103;if v>=2199023255552 {v=v-4398046511104;}return v;}
fn ma_position(p,k) {let v=load64(p+k*8);if ma_smooth(p) {return ma_coordinate(v);}return v;}
fn ma_normal(p,k) {return (load64(p+k*8)>>42)-1000000;}
fn ma_colour(p,v) {if !ma_smooth(p) {return load64(p+72);}if v==2 {return (load64(p+80)>>16)&16777215;}return (load64(p+72)>>(v*24))&16777215;}
fn ma_component(position,normal) {return (position&4398046511103)|((normal+1000000)<<42);}
fn ma_valid(p) {
 if !ma_smooth(p) {return load64(p+72)>=0 && load64(p+72)<=16777215;}
 if load64(p+72)<0 || load64(p+72)>281474976710655 || load64(p+80)<0 || load64(p+80)>1099511627775 || (load64(p+80)&57344)!=0 {return 0;}
 let v=0;while v<3 {let norm=0;let k=0;while k<3 {let n=ma_normal(p,v*3+k);if n< -1000000 || n>1000000 {return 0;}norm=norm+n*n;k=k+1;}if norm<980100000000 || norm>1020100000000 {return 0;}v=v+1;}return 1;
}
fn ma_decode(src,dst) {
 if !ma_valid(src) {return 0;}let k=0;while k<9 {store64(dst+k*8,ma_position(src,k));k=k+1;}
 if !ma_smooth(src) {store64(dst+72,load64(src+72));store64(dst+80,ma_material(src));return 11;}
 k=0;while k<9 {store64(dst+(9+k)*8,ma_normal(src,k));k=k+1;}k=0;while k<3 {store64(dst+(18+k)*8,ma_colour(src,k));k=k+1;}store64(dst+168,ma_material(src));return 22;
}
// Smooth attribute values are per vertex; face classes match only material and
// coverage. Flat classes retain face colour, as before.
fn ma_class_same(a,b) {
 if ma_smooth(a)!=ma_smooth(b) || ma_material(a)!=ma_material(b) {return 0;}
 if !ma_smooth(a) && load64(a+72)!=load64(b+72) {return 0;}
 let k=11;while k<16 {if load64(a+k*8)!=load64(b+k*8) {return 0;}k=k+1;}return 1;
}
fn ma_encode_smooth(src,dst) {
 let m=load64(src+168);if m<0 || m>4095 {return 0;}
 let v=0;while v<3 {let norm=0;let k=0;while k<3 {let n=load64(src+(9+v*3+k)*8);let x=load64(src+(v*3+k)*8);if n< -1000000 || n>1000000 || x< -2000000000000 || x>2000000000000 {return 0;}norm=norm+n*n;k=k+1;}let c=load64(src+(18+v)*8);if norm<980100000000 || norm>1020100000000 || c<0 || c>16777215 {return 0;}v=v+1;}
 let k=0;while k<9 {store64(dst+k*8,ma_component(load64(src+k*8),load64(src+(9+k)*8)));k=k+1;}
 store64(dst+72,load64(src+144)|(load64(src+152)<<24));store64(dst+80,m|4096|(load64(src+160)<<16));return 1;
}
