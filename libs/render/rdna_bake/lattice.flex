// Nearest intersection offsets are shared by all 2,000 translations of
// the same ray. A first hit outside the rectangular fleet is a miss:
// subsequent cells along that axis can only be farther outside.
fn rt_target(cell,hit) {
    let x=cell%20+(hit&63)-32;
    let y=(cell/20)%10-((hit>>6)&31)+16;
    let z=cell/200-((hit>>11)&31)+16;
    if x<0 || x>19 || y<0 || y>9 || z<0 || z>9 {return -1;}
    return x+y*20+z*200;
}
