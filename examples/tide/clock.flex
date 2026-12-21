import "../../libs/assets/lathe.flex";

// Section through the chapter ring, from its back edge clockwise. Material
// numbers refer to the same brass, gunmetal and enamel as the armillary.
fn tide_row(p,r,y,mat) {ax_xyz(p,tide_q(r),tide_q(y),mat);return p+24;}
fn tide_chapter() {
    let section=alloc(24*20);h_assert(section>0,"dial section");let p=section;
    p=tide_row(p,475,-16,2);
    p=tide_row(p,653,-16,1);
    p=tide_row(p,668,-4,3);
    p=tide_row(p,668,13,1);
    p=tide_row(p,662,20,1);
    p=tide_row(p,655,20,2);
    p=tide_row(p,649,13,3);
    p=tide_row(p,639,13,1);
    p=tide_row(p,633,19,1);
    p=tide_row(p,630,19,2);
    p=tide_row(p,627,15,4);
    p=tide_row(p,571,15,2);
    p=tide_row(p,566,19,1);
    p=tide_row(p,555,19,1);
    p=tide_row(p,552,15,3);
    p=tide_row(p,497,15,1);
    p=tide_row(p,492,22,1);
    p=tide_row(p,481,22,2);
    p=tide_row(p,475,14,2);
    p=tide_row(p,475,-16,2);
    let a=asset_lathe(section,(p-section)/24,256,4,61100);ax_drop(section,24*20);return a;
}
fn tide_glyph_stroke(w,m,a,x,r,angle,width,height) {
    let s=sc_sin(a);let c=sc_cos(a);
    let t=tide_box(w,m,(x*c-r*s)/65536,349+(x*s+r*c)/65536,-390,width,height,4);
    scene_rotate(t,0,0,a+angle);return 1;
}
fn tide_glyph_width(k) {if k==73 {return 19;}return 34;}
fn tide_roman(w,m,a,str) {
    let width=0;let j=0;
    while load8(str+j) {width=width+tide_glyph_width(load8(str+j));j=j+1;}
    j=0;let x= -width/2;
    while load8(str+j) {
        let k=load8(str+j);let pitch=tide_glyph_width(k);
        let b=a-(x+pitch/2)*1669;
        if k==73 {
            tide_glyph_stroke(w,m,b,0,599,0,3,21);
            tide_glyph_stroke(w,m,b,0,620,0,7,1);
            tide_glyph_stroke(w,m,b,0,578,0,7,1);
        }else if k==86 {
            tide_glyph_stroke(w,m,b,-6,599,273000,3,22);
            tide_glyph_stroke(w,m,b,6,599,-273000,2,22);
        }else {
            tide_glyph_stroke(w,m,b,0,599,479000,3,24);
            tide_glyph_stroke(w,m,b,0,599,-479000,2,24);
        }
        j=j+1;x=x+pitch;
    }
    return 1;
}
fn tide_inscription(w,m) {
    tide_roman(w,m,0,"XII");tide_roman(w,m,-523599,"I");
    tide_roman(w,m,-1047198,"II");tide_roman(w,m,-1570796,"III");
    tide_roman(w,m,-2094395,"IV");tide_roman(w,m,-2617994,"V");
    tide_roman(w,m,-3141593,"VI");tide_roman(w,m,2617994,"VII");
    tide_roman(w,m,2094395,"VIII");tide_roman(w,m,1570796,"IX");
    tide_roman(w,m,1047198,"X");tide_roman(w,m,523599,"XI");
    return 1;
}
