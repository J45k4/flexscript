import "../wire.flex";

fn main() {
    let c=cr_alloc(512);if !c {return 1;}
    let p=c+32;
    sw_begin(c,p,16);
    if !sw_byte(c,255) || !sw_word(c,0xffffffff) || !sw_quad(c,-2)
        || sw_left(c)!=3 || sw_word(c,0) || sw_size(c)!= -1 || sw_byte(c,1) {return 2;}
    sw_begin(c,p,13);
    if sw_get8(c)!=255 || sw_get32(c)!=0xffffffff || sw_get64(c)!= -2
        || sw_left(c) || sw_get8(c) || sw_ok(c) {return 3;}
    sw_begin(c,p,4);
    if !sw_word(c,0xffffffff) || sw_field(sw_begin(c,p,4)) || sw_ok(c) {return 4;}
    sw_begin(c,p,256);
    if !sw_text(c,"") || !sw_text(c,"ssh-connection") || !sw_ed_put(c,p+300,32)
        || !sw_ed_put(c,p+300,64) {return 5;}
    let n=sw_size(c);
    sw_begin(c,p,n);
    if !sw_match(c,"") || !sw_match(c,"ssh-connection") || !sw_ed_get(c,32)
        || !sw_ed_get(c,64) || sw_left(c) {return 6;}
    let i=0;
    while i<55 {
        sw_begin(c,p+22,i);
        if sw_ed_get(c,32) || sw_ok(c) {return 7;}
        i=i+1;
    }
    store8(p+30,0);
    if sw_ed_get(sw_begin(c,p+22,55),32) || sw_ok(c) {return 8;}
    if sw_byte(sw_begin(c,p,0),0) || sw_ok(c) || sw_take(c,0) {return 9;}
    if sw_word(sw_begin(c,p,8),-1) || sw_text(sw_begin(c,p,8),0) {return 10;}
    return cr_free(c,512);
}
