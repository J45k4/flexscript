// The same CPU RGBA surface is used for SDL presentation and offline captures.
// Only the GUI library's font shaping and rasterization adapters are needed.
import "labels.flex";
import "../math/fixed3.flex";
import "text/shaping.flex";

global hud_pixels=0;
global hud_borrowed=0;
global hud_w=0;
global hud_h=0;
global hud_clip_l=0;
global hud_clip_r=0;
global hud_clip_t=0;
global hud_clip_b=0;
global hud_fonts=0;
global hud_shapes=0;
global hud_glyphs=0;
global hud_small=0;
global hud_body=0;
global hud_bold=0;
global hud_title=0;
global hud_brand=0;
global hud_mono=0;
global hud_time_font=0;
global hud_strings=0;
global hud_string_index=0;

fn hud_release(ptr,n){if ptr>0{syscall(11,ptr,n,0,0,0,0);}return 0;}
fn hud_clip(x,y,w,h){
    hud_clip_l=label_max(0,x);hud_clip_t=label_max(0,y);
    hud_clip_r=label_min(hud_w,x+w);hud_clip_b=label_min(hud_h,y+h);return 1;
}
fn hud_unclip(){return hud_clip(0,0,hud_w,hud_h);}
// A caller can lend a tightly packed RGBA8 surface, for example a
// GPU-accessible display allocation. It must outlive the canvas.
fn hud_canvas_from(w,h,buffer){
    if w<1 || h<1 || w>4096 || h>4096{return 0;}
    let p=buffer;if !p{p=alloc(w*h*4);}
    if p<=0 || (p==hud_pixels && !hud_borrowed){return 0;}
    if !hud_borrowed{hud_release(hud_pixels,hud_w*hud_h*4);}
    hud_borrowed=buffer!=0;
    hud_pixels=p;hud_w=w;hud_h=h;hud_unclip();return 1;
}
fn hud_canvas(w,h){return hud_canvas_from(w,h,0);}
fn hud_paint_close(){
    if !hud_borrowed{hud_release(hud_pixels,hud_w*hud_h*4);}
    hud_pixels=0;hud_borrowed=0;hud_w=0;hud_h=0;
    hud_glyphs=hud_release(hud_glyphs,1024*1088);hud_strings=hud_release(hud_strings,4096);
    hud_shapes=ts_context_free(hud_shapes);hud_fonts=tf_context_free(hud_fonts);return 0;
}
fn hud_paint_open(){
    hud_fonts=tf_context();hud_shapes=ts_context();
    hud_glyphs=alloc(1024*1088);hud_strings=alloc(4096);
    if !hud_fonts || !hud_shapes || hud_glyphs<=0 || hud_strings<=0{return hud_paint_close();}
    hud_small=tf_font_open(hud_fonts,"Open Sans:style=SemiBold",11,0,0);
    hud_body=tf_font_open(hud_fonts,"Open Sans",13,0,0);
    hud_bold=tf_font_open(hud_fonts,"Open Sans:style=SemiBold",13,0,0);
    hud_title=tf_font_open(hud_fonts,"Open Sans:style=SemiBold",15,0,0);
    hud_brand=tf_font_open(hud_fonts,"Open Sans:style=Bold",18,0,0);
    hud_mono=tf_font_open(hud_fonts,"monospace",13,0,0);
    hud_time_font=tf_font_open(hud_fonts,"monospace",15,1,0);
    if !hud_small || !hud_body || !hud_bold || !hud_title || !hud_brand || !hud_mono || !hud_time_font{return hud_paint_close();}
    return 1;
}

// The string ring is for immediate labels only. Persistent strings live in
// the document, input buffer or literals.
fn hud_str(){
    hud_string_index=(hud_string_index+1)%32;
    let p=hud_strings+hud_string_index*128;store8(p,0);return p;
}
fn hud_join(a,b){
    let out=hud_str();let n=label_copy_text(out,a,128);label_copy_text(out+n,b,128-n);return out;
}
fn hud_number(n){let out=hud_str();label_dec(out,n,1);return out;}
fn hud_fixed(n,scale,places){
    let factor=1;let i=0;while i<places{factor=factor*10;i=i+1;}
    let rounded=label_round(n*factor,scale);let out=hud_str();let at=out;
    if rounded<0{store8(at,45);at=at+1;rounded=-rounded;}
    at=at+label_dec(at,rounded/factor,1);
    if places{store8(at,46);label_dec(at+1,rounded%factor,places);}return out;
}
fn hud_clock(t,fps){
    let frame=(t*fps+500)/1000;let out=hud_str();
    label_dec(out,frame/fps/60,2);store8(out+2,58);label_dec(out+3,frame/fps%60,2);
    store8(out+5,58);label_dec(out+6,frame%fps,2);return out;
}
fn hud_hex(rgb){
    let out=hud_str();store8(out,35);let j=0;
    while j<6{store8(out+j+1,load8("0123456789ABCDEF"+((rgb>>(20-4*j))&15)));j=j+1;}
    store8(out+7,0);return out;
}
fn hud_pack(rgb){return 0xff000000|((rgb&255)<<16)|(rgb&0xff00)|((rgb>>16)&255);}
fn hud_blend(p,c,a){
    if a>=255{bytes_store32(p,hud_pack(c));return 0;}
    if a<=0{return 0;}
    let inv=255-a;
    store8(p,((c>>16)*a+load8(p)*inv+127)/255);
    store8(p+1,(((c>>8)&255)*a+load8(p+1)*inv+127)/255);
    store8(p+2,((c&255)*a+load8(p+2)*inv+127)/255);return 0;
}
fn hud_dot(x,y,c,a){
    if x>=hud_clip_l && x<hud_clip_r && y>=hud_clip_t && y<hud_clip_b{
        hud_blend(hud_pixels+(y*hud_w+x)*4,c,a);
    }return 0;
}
fn hud_rect(x,y,w,h,c){
    let right=label_min(x+w,hud_clip_r);let bottom=label_min(y+h,hud_clip_b);
    x=label_max(x,hud_clip_l);y=label_max(y,hud_clip_t);w=right-x;
    if w<=0 || bottom<=y{return 0;}
    let first=hud_pixels+(y*hud_w+x)*4;let color=hud_pack(c);let both=color|(color<<32);
    let at=0;while at+1<w{store64(first+at*4,both);at=at+2;}
    if at<w{bytes_store32(first+at*4,color);}
    let row=first+hud_w*4;y=y+1;
    while y<bottom{bytes_copy(row,first,w*4);row=row+hud_w*4;y=y+1;}return 1;
}
fn hud_tint(x,y,w,h,c,alpha){
    if alpha<=0{return 1;}
    if alpha>=255{hud_rect(x,y,w,h,c);return 1;}
    let right=label_min(x+w,hud_clip_r);let bottom=label_min(y+h,hud_clip_b);
    x=label_max(x,hud_clip_l);y=label_max(y,hud_clip_t);
    // Two pixels at a time in independent 16-bit lanes. For each
    // weighted sum s, (s+128+((s+128)>>8))>>8 rounds s/255 exactly.
    // Preserve the source alpha bytes, just as hud_blend does.
    let inv=255-alpha;let lanes=0x00ff00ff00ff00ff;
    let greens=0x000000ff000000ff;
    let color=hud_pack(c);color=color|(color<<32);
    let rb0=(color&lanes)*alpha+0x0080008000800080;
    let g0=((color>>8)&greens)*alpha+0x0000008000000080;
    while y<bottom{
        let col=x;let p=hud_pixels+(y*hud_w+x)*4;
        while col+1<right{
            let pair=load64(p);
            let rb=(pair&lanes)*inv+rb0;
            let g=((pair>>8)&greens)*inv+g0;
            rb=((rb+((rb>>8)&lanes))>>8)&lanes;
            g=(g+((g>>8)&greens))&0x0000ff000000ff00;
            store64(p,(pair&0xff000000ff000000)|rb|g);
            col=col+2;p=p+8;
        }
        if col<right{hud_blend(p,c,alpha);}y=y+1;
    }return 1;
}
fn hud_panel(x,y,w,h,r,c){
    r=label_min(r,label_min(w/2,h/2));if r<=0{return hud_rect(x,y,w,h,c);}
    hud_rect(x,y+r,w,h-r*2,c);let row=0;
    while row<r{
        let dy=r*2-row*2-1;
        let edge=256*r-fixed3_root((4*r*r-dy*dy)*16384);let skip=(edge+255)/256;
        let coverage=skip*256-edge;
        hud_rect(x+skip,y+row,w-2*skip,1,c);
        hud_rect(x+skip,y+h-row-1,w-2*skip,1,c);
        if coverage{
            hud_dot(x+skip-1,y+row,c,coverage);hud_dot(x+w-skip,y+row,c,coverage);
            hud_dot(x+skip-1,y+h-row-1,c,coverage);hud_dot(x+w-skip,y+h-row-1,c,coverage);
        }
        row=row+1;
    }return 1;
}
// Antialias the outer and inner edge of an icon using squared distance. The
// width argument is in half pixels. Zero fills the disk.
fn hud_ring(x,y,r,width,c){
    if r<1{return 0;}
    let outer=(2*r+1)*(2*r+1);let inner=2*r-width-1;let row=-r;
    while row<=r{
        let col=-r;while col<=r{
            let d=4*(row*row+col*col);let a=(outer-d)*255/(8*r);
            if width && inner>0{a=label_min(a,(d-inner*inner)*255/(4*inner+4));}
            if a>0{hud_dot(x+col,y+row,c,a);}col=col+1;
        }row=row+1;
    }return 1;
}
fn hud_disc(x,y,r,c){return hud_ring(x,y,r,0,c);}
fn hud_line(x,y,tx,ty,c){
    let dx=tx-x;let dy=ty-y;let sx=1;let sy=1;
    if dx<0{dx=-dx;sx=-1;}if dy<0{dy=-dy;sy=-1;}
    if !dx{return hud_rect(x,label_min(y,ty),1,dy+1,c);}
    if !dy{return hud_rect(label_min(x,tx),y,dx+1,1,c);}
    let i=0;
    if dx>=dy{
        while i<=dx{
            let n=i*dy*256/dx;let j=y+sy*(n>>8);
            hud_dot(x+sx*i,j,c,255-(n&255));hud_dot(x+sx*i,j+sy,c,n&255);i=i+1;
        }
    }else{
        while i<=dy{
            let n=i*dx*256/dy;let j=x+sx*(n>>8);
            hud_dot(j,y+sy*i,c,255-(n&255));hud_dot(j+sx,y+sy*i,c,n&255);i=i+1;
        }
    }return 1;
}
fn hud_diamond(x,y,r,c){
    let i=-r;while i<=r{
        let half=r-label_abs(i);hud_rect(x-half,y+i,half*2+1,1,c);i=i+1;
    }return 1;
}
fn hud_triangle(x,y,direction,c){
    let i=-6;while i<=6{
        let width=(7-label_abs(i))*3/2;let left=x-4;if direction<0{left=x+5-width;}
        hud_rect(left,y+i,width,1,c);i=i+1;
    }return 1;
}

// Direct-mapped software glyph cache. Face IDs disambiguate sizes and styles.
// The UI uses grayscale outlines up to 18 px, with bounded 32-square cells.
fn hud_glyph(font,index){
    let id=load64(font+80);let e=hud_glyphs+((id*127+index)&1023)*1088;
    if load64(e)==id && load64(e+8)==index{return e;}
    let slot=tf_glyph_bitmap(font,index);if !slot{return 0;}
    let b=slot+152;let w=bytes_load32(b+4);let h=bytes_load32(b);
    if w>32 || h>32 || (w && h && load8(b+26)!=2){return 0;}
    store64(e,id);store64(e+8,index);store64(e+16,w);store64(e+24,h);
    store64(e+32,tf_i32(slot+192));store64(e+40,tf_i32(slot+196));
    let j=0;while j<h && w{
        bytes_copy(e+64+j*w,load64(b+16)+j*tf_i32(b+8),w);j=j+1;
    }return e;
}
fn hud_width(font,text){
    let shape=ts_run(hud_shapes,font,text);if !shape{return 0;}
    return (load64(shape+8)+32)/64;
}
fn hud_text(font,x,cy,text,c){
    let shape=ts_run(hud_shapes,font,text);if !shape{return 0;}
    let base=cy+(load64(font+56)+load64(font+64))/2;
    let pen=x*64;let i=0;while i<load64(shape){
        let run=shape+64+i*48;let e=hud_glyph(font,load64(run));
        if e{
            let left=((pen+load64(run+32)+32)>>6)+load64(e+32);
            let top=base-((load64(run+40)+32)>>6)-load64(e+40);
            let w=load64(e+16);let h=load64(e+24);
            let x0=label_max(0,hud_clip_l-left);let x1=label_min(w,hud_clip_r-left);
            let row=label_max(0,hud_clip_t-top);let end=label_min(h,hud_clip_b-top);
            while row<end && x0<x1{
                let p=hud_pixels+((top+row)*hud_w+left)*4;
                let glyph=e+64+row*w;let col=x0;
                while col<x1{
                    let a=load8(glyph+col);if a{hud_blend(p+col*4,c,a);}
                    col=col+1;
                }row=row+1;
            }
        }
        pen=pen+load64(run+16);i=i+1;
    }return (pen+32)>>6;
}
fn hud_center(font,x,cy,text,c){return hud_text(font,x-hud_width(font,text)/2,cy,text,c);}
fn hud_right(font,x,cy,text,c){return hud_text(font,x-hud_width(font,text),cy,text,c);}
fn hud_fit(font,x,cy,width,text,c){
    let edge=hud_clip_r;hud_clip_r=label_min(edge,x+width);
    hud_text(font,x,cy,text,c);hud_clip_r=edge;return 0;
}
