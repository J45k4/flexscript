// Three signed words in X, Y, Z order, shared by simulation and presentation.
fn game_vector(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn game_x(p) {return load64(p);}
fn game_y(p) {return load64(p+8);}
fn game_z(p) {return load64(p+16);}
fn game_abs(n) {if n<0 {return -n;}return n;}
fn game_max(a,b) {if a>b {return a;}return b;}
fn game_min(a,b) {if a<b {return a;}return b;}
fn game_clamp(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}
