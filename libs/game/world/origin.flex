// Camera-relative integer millimetres. Copy the four result words before the next call.
global mro_words=0;
fn mro_abi() {return 1;}
fn mro_limit() {return 4000000000000;}
fn mro_valid(n) {return n>= -mro_limit() && n<=mro_limit();}
fn mro_integer_limit() {return 1071644672;}
fn mro_anchor(eye) {
 let step=4096000;let q=eye/step;let r=eye%step;
 if r>=step/2 {q=q+1;}if r<= -step/2 {q=q-1;}return q*step;
}
// Nearest binary32 integer, ties to even, without host floating point.
fn mro_high(n) {
 let sign=1;if n<0 {n= -n;sign= -1;}let quantum=1;
 while n>16777216*quantum {quantum=quantum*2;}
 let q=n/quantum;let r=n%quantum;
 if r*2>quantum || (r*2==quantum && (q&1)) {q=q+1;}
 return sign*q*quantum;
}
// Result: high translation mm, exact residual mm, anchor mm, anchor-eye mm.
// The bounded high plus a guarded input and residual cannot overflow i32.
// Only the small final anchor-eye difference is converted to metres.
fn mro_axis(resource,normalization,eye) {
 if !mro_valid(resource) || !mro_valid(normalization) || !mro_valid(eye) {return 0;}
 if !mro_words {mro_words=alloc(32);}let anchor=mro_anchor(eye);
 let offset=resource+normalization-anchor;let high=mro_high(offset);
 if high< -mro_integer_limit() || high>mro_integer_limit() {return 0;}
 store64(mro_words,high);store64(mro_words+8,offset-high);store64(mro_words+16,anchor);store64(mro_words+24,anchor-eye);return mro_words;
}
