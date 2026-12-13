// Placement metadata stays separate from canonical page coordinates/attributes.
// Column-major3x3 coefficients are millionths; translation is the exact resource
// origin in mm. Reflections retain the authored transformed vertex order;
// normals follow that winding via cofactor/abs(det), including its sign.
global bt_stage=0;global bt_scratch=0;global bt_device_input=0;
fn bt_math_init() {if !bt_stage {bt_stage=alloc(424);bt_scratch=alloc(48);}return 0;}
// Stage every field before publishing. Invalid/near-singular transforms cannot
// partially replace a previously accepted placement.
fn bt_build(m,ox,oy,oz) {
 bt_math_init();if ox< -1099511627776 || ox>1099511627776 || oy< -1099511627776 || oy>1099511627776 || oz< -1099511627776 || oz>1099511627776 {return 0;}
 // The public stage remains208bytes. A private last-successful208byte
 // snapshot and validity word follow it. All origin checks above still run.
 // Input aliases of either stage use the original ordered calculation.
 let cacheable=!(m<bt_stage+424 && m+72>bt_stage);
 if cacheable && load64(bt_stage+416) {
  let same=1;let k=0;while k<9 && same {if load64(m+k*8)!=load64(bt_stage+216+k*8) {same=0;}k=k+1;}
  if same {k=0;while k<26 {store64(bt_stage+k*8,load64(bt_stage+208+k*8));k=k+1;}store64(bt_stage+80,ox);store64(bt_stage+88,oy);store64(bt_stage+96,oz);return 1;}
 }
 let a=0;while a<9 {let v=load64(m+a*8);if v< -16000000 || v>16000000 {return 0;}store64(bt_stage+8+a*8,v);a=a+1;}
 let c=0;while c<3 {let r=0;while r<3 {
  let r1=(r+1)%3;let r2=(r+2)%3;let c1=(c+1)%3;let c2=(c+2)%3;
  let co=load64(m+(c1*3+r1)*8)*load64(m+(c2*3+r2)*8)-load64(m+(c2*3+r1)*8)*load64(m+(c1*3+r2)*8);
  store64(bt_stage+136+(c*3+r)*8,co);r=r+1;
 }c=c+1;}
 // Keep cofactors in trillionths, avoiding loss of tiny valid scales. The
 // split dot computes determinant trillionths without a cubic64 overflow.
 let det=bt_dot(m,load64(bt_stage+136),load64(bt_stage+160),load64(bt_stage+184),0,0);if det<0 {det= -det;}if det<1 {return 0;}
 a=0;while a<9 {let co=load64(bt_stage+136+a*8);let sign=1;if co<0 {co= -co;sign= -1;}let inv=bt_mul_div(co,1000000,det,1000000001)*sign;if inv< -1000000000 || inv>1000000000 {return 0;}store64(bt_stage+136+a*8,inv);a=a+1;}
 // max(row-L1,column-L1) bounds the Euclidean operator norm, including
 // nonuniform scales and shear. Rotation may conservatively retain more detail.
 let bound=0;a=0;while a<3 {let row=0;let col=0;let k=0;while k<3 {let v=load64(m+(k*3+a)*8);if v<0 {v= -v;}row=row+v;v=load64(m+(a*3+k)*8);if v<0 {v= -v;}col=col+v;k=k+1;}if row>bound {bound=row;}if col>bound {bound=col;}a=a+1;}
 store64(bt_stage,1);store64(bt_stage+80,ox);store64(bt_stage+88,oy);store64(bt_stage+96,oz);store64(bt_stage+104,0);store64(bt_stage+112,0);store64(bt_stage+120,0);store64(bt_stage+128,bound);
 if cacheable {a=0;while a<26 {store64(bt_stage+208+a*8,load64(bt_stage+a*8));a=a+1;}store64(bt_stage+416,1);}
 return 1;
}
// Device validation uses the same transaction without mutating live owners.
// Input:9 column-major coefficients then6 raw local bounds, all integer mm.
fn bt_device_buffer() {bt_math_init();if !bt_device_input {bt_device_input=alloc(120);}return bt_device_input;}
fn bt_device_matrix(m) {if !bt_build(m,0,0,0) {return 0;}return bt_stage;}
fn bt_device_bounds(m,b) {bt_math_init();bt_bounds(m,b,bt_scratch,0,0,0);return bt_scratch;}

// Nonnegative floor(n*scale/d), saturating at cap, with no product overflow.
// The bounded coordinate/transform domains keep3*d in signed64 range.
fn bt_mul_div(n,scale,d,cap) {
 let whole=n/d;if whole>cap/scale {return cap;}let value=whole*scale;let rem=n%d;
 if rem<=9223372036854775807/scale {let fraction=rem*scale/d;if value>cap-fraction {return cap;}return value+fraction;}
 let bit=1;while bit<=scale/2 {bit=bit*2;}let fraction=0;let carry=0;
 while bit {fraction=fraction*2;carry=carry*2;if scale&bit {carry=carry+rem;}fraction=fraction+carry/d;carry=carry%d;bit=bit/2;}
 if value>cap-fraction {return cap;}return value+fraction;
}
// Exact dot product divided by1e6 without overflowing on1e12mm source
// coordinates. round<0 floors; round>0 ceils; round0 rounds to nearest mm.
fn bt_dot(m,x,y,z,axis,round) {
 let whole=0;let fraction=0;let a=0;while a<3 {let v=x;if a==1 {v=y;}if a==2 {v=z;}let c=load64(m+(a*3+axis)*8);whole=whole+(v/1000000)*c;fraction=fraction+(v%1000000)*c;a=a+1;}
 let q=fraction/1000000;let rem=fraction%1000000;
 if round<0 && rem<0 {q=q-1;}if round>0 && rem>0 {q=q+1;}
 if !round {if rem>=500000 {q=q+1;}if rem<= -500000 {q=q-1;}}return whole+q;
}
fn bt_bounds(m,b,out,nx,ny,nz) {
 let axis=0;while axis<3 {let lx=load64(b)+nx;let ly=load64(b+8)+ny;let lz=load64(b+16)+nz;let hx=load64(b+24)+nx;let hy=load64(b+32)+ny;let hz=load64(b+40)+nz;let t=0;
  if load64(m+axis*8)<0 {t=lx;lx=hx;hx=t;}if load64(m+(axis+3)*8)<0 {t=ly;ly=hy;hy=t;}if load64(m+(axis+6)*8)<0 {t=lz;lz=hz;hz=t;}
  store64(out+axis*8,bt_dot(m,lx,ly,lz,axis,-1));store64(out+(axis+3)*8,bt_dot(m,hx,hy,hz,axis,1));axis=axis+1;
 }return 1;
}
fn hg_project_at(error,d,focal) {
 if error<0 || d<=0 || focal<=0 || focal>1000000000 {return -1;}
 if error<=9223372036854775807/focal {let v=error*focal;let pixels=v/d;if pixels>=1000000000 {return 1000000000000;}return pixels*1000+(v%d)*1000/d;}
 // Affine error bounds can exceed error*focal's signed64 range.
 return bt_mul_div(error,focal*1000,d,1000000000000);
}
