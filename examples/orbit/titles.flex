// End plate. Custom vector lettering and an analytical planetary limb.
// The pipe carries display-referred RGBA64LE or Orbit's Q12 linear scene.
import "../../scripts/lib/build.flex";
import "../../libs/scene.flex";
import "../../libs/video/hdr10.flex";

fn title_limit(n,lo,hi) {if n<lo {return lo;}if n>hi {return hi;}return n;}
fn title_smooth(n,d) {
    let v=title_limit(n*4096/d,0,4096);return ((v*v>>12)*(12288-2*v))>>12;
}
fn title_segment(s,a,b,c,d) {
    let mask=load64(s);let w=load64(s+8);let h=load64(s+16);let unit=load64(s+24);
    let x0=load64(s+32)+unit*a/1000;let y0=load64(s+40)+unit*b/1000;
    let x1=load64(s+32)+unit*c/1000;let y1=load64(s+40)+unit*d/1000;
    let dx=x1-x0;let dy=y1-y0;let len=dx*dx+dy*dy;
    if !len {return 0;}
    let rad=unit*23/1000;
    let left=x0;let right=x1;if dx<0 {left=x1;right=x0;}
    let y=y0;let end=y1;if dy<0 {y=y1;end=y0;}
    left=title_limit((left-rad-512)>>8,0,w);
    right=title_limit((right+rad+512)>>8,0,w);
    y=title_limit((y-rad-512)>>8,0,h);
    end=title_limit((end+rad+512)>>8,0,h);
    while y<end {
        let x=left;
        while x<right {
            let rx=x*256+128-x0;let ry=y*256+128-y0;
            let f=title_limit((rx*dx+ry*dy)*65536/len,0,65536);
            let d=sc_length(rx-(dx*f>>16),ry-(dy*f>>16),0);
            let cov=title_limit((rad+128-d)*16,0,4096);
            let p=mask+8*(x+y*w);if cov>load64(p) {store64(p,cov);}
            x=x+1;
        }
        y=y+1;
    }
    return 0;
}
fn title_arc(s,x,y,r,start,sweep) {
    let i=0;let a=0;let b=0;
    while i<=40 {
        let t=start+sweep*i/40;
        let c=x+(r*sc_cos(t)>>16);let d=y+(r*sc_sin(t)>>16);
        if i {title_segment(s,a,b,c,d);}
        a=c;b=d;i=i+1;
    }
    return 0;
}
fn title_glyph(s,ch) {
    if ch==80 || ch==82 {
        title_segment(s,-365,1000,-365,0);title_segment(s,-365,0,98,0);
        title_arc(s,98,273,273,-1570796,3141593);
        title_segment(s,98,546,-365,546);
        if ch==82 {title_segment(s,53,546,400,1000);}
    }else if ch==69 {
        title_segment(s,-356,0,356,0);title_segment(s,-356,0,-356,1000);
        title_segment(s,-356,490,197,490);title_segment(s,-356,1000,356,1000);
    }else if ch==73 {
        title_segment(s,0,0,0,1000);
    }else if ch==65 {
        title_segment(s,-472,1000,0,-18);title_segment(s,0,-18,472,1000);
    }else if ch==83 {
        title_segment(s,322,0,-123,0);title_arc(s,-123,249,249,-1570796,-3141593);
        title_segment(s,-123,498,121,498);title_arc(s,121,749,251,-1570796,3141593);
        title_segment(s,121,1000,-334,1000);
    }
    return 0;
}
fn title_text(s,w,h,t) {
    let unit=w*256/27;let stride=unit*(1930+t*2)/1000;
    store64(s+24,unit);store64(s+40,h*119-unit/2);
    let text="PERIAPSIS";let i=0;
    while i<9 {
        let x=w*128+(i-4)*stride;
        if i==3 {x=x-unit/15;}if i==7 {x=x+unit/28;}
        store64(s+32,x);title_glyph(s,load8(text+i));i=i+1;
    }
    return 0;
}
fn title_hash(i) {
    let x=(i*2246822519+3266489917)&4294967295;
    x=((x^(x>>15))*2246822519)&4294967295;return (x^(x>>13))&65535;
}
fn title_rgba(r,g,b) {
    return title_limit(r,0,65535)|(title_limit(g,0,65535)<<16)|(title_limit(b,0,65535)<<32)|0xffff000000000000;
}
fn title_plate(s,rgba,w,h,t) {
    let mask=load64(s);h_zero(mask,w*h*8);title_text(s,w,h,t);
    let fade=title_smooth(t,12)*title_smooth(71-t,16)>>12;
    let logo=title_smooth(t-1,15);let sun=title_smooth(t,30);
    let j=0;
    while j<w {
        let x=(j*2+1-w)*8192/w;let square=x*x;
        let line=h*162+h*square/384000+h*t/8;
        let width=(8192*8192)/(24576+(square>>5));
        let halo=2480000/(720+(square>>11));
        let glow=2700000/(128+(square>>8));
        let i=0;
        while i<h {
            let k=i*w+j;
            let dy=line-i*256-128;
            let v=dy*4096/(h*256);
            let l=0;let sky=0;
            let hash=title_hash(k);
            if v>=0 {
                let ray=title_limit((4608-v),0,4096);
                sky=(ray*ray>>12)*(width+220)>>12;
                l=(halo*205/(205+v))+(glow*37/(37+v));
                if hash>65460 {sky=sky+(hash-65460)*(hash-65460)*3;}
            }
            l=l+width*37*28/(28+v*v);
            l=(l*(1450+sun*5/8))>>12;
            let f=load64(mask+k*8)*logo>>12;
            let c=62500+title_limit(2460-(square>>10),0,2460);
            let noise=((hash-32768)>>9)+98;
            let r=sky/2+l+(c*f>>12)+noise;
            let g=sky*4/5+l*7/10+((c-1400)*f>>12)+noise;
            let b=sky*7/5+l*2/5+((c-4200)*f>>12)+noise;
            store64(rgba+k*8,title_rgba(r*fade>>12,g*fade>>12,b*fade>>12));i=i+1;
        }
        j=j+1;
    }
    return 0;
}
fn title_input(rgba,n) {
    let i=0;
    while i<n {
        let got=syscall(0,0,rgba+i,n-i,0,0,0);
        if got!= -4 {h_assert(got>0,"truncated camera negative");i=i+got;}
    }
    return 1;
}
fn title_fade(rgba,n,gain) {
    if gain==4096 {return 0;}
    let j=0;
    while j<n {
        let c=load64(rgba+j);
        store64(rgba+j,title_rgba((c&65535)*gain>>12,((c>>16)&65535)*gain>>12,((c>>32)&65535)*gain>>12));j=j+8;
    }
    return 0;
}
// The camera negative stays linear through fades. Map the display-referred
// title plate into the same space with graphic white at 203 cd/m².
fn title_scene(rgba,n,table) {
    let p=rgba;
    while p<rgba+n {
        let c=load64(p);
        store64(p,title_rgba(load64(table+8*(c&65535)),load64(table+8*((c>>16)&65535)),
                             load64(table+8*((c>>32)&65535))));p=p+8;
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let w=h_number(b_option(argc,argv,"--width","1920"));let h=h_number(b_option(argc,argv,"--height","804"));
    h_assert(w>=64 && w<=8192 && h>=32 && h<=8192 && w*h<=16777216,"title dimensions");
    let bytes=w*h*8;let mask=alloc(bytes);let rgba=alloc(bytes);let s=h_take(48);
    h_assert(mask>0 && rgba>0,"title allocation");sc_v(s,mask,w,h);
    let n=h_number(b_option(argc,argv,"--lead","0"));
    let format=b_option(argc,argv,"--input","rgba64le");let table=0;
    if h_equal(format,"scene-rgba64le") {
        table=h_take(65536*8);let i=0;
        while i<65536 {store64(table+8*i,(vh_srgb16_linear(i)+131072)>>18);i=i+1;}
    }else {h_assert(h_equal(format,"rgba64le"),"invalid title input format");}
    let j=0;
    while j<n {
        title_input(rgba,bytes);
        title_fade(rgba,bytes,title_smooth(j,9)*title_smooth(n-1-j,11)>>12);
        h_assert(h_write(1,rgba,bytes)==bytes,"output pipe");j=j+1;
    }
    let index=b_option(argc,argv,"--index",0);let t=0;
    if index {t=h_number(index);h_assert(t<72,"title index");}
    while t<72 {
        title_plate(s,rgba,w,h,t);
        if table {title_scene(rgba,bytes,table);}
        h_assert(h_write(1,rgba,bytes)==bytes,"title pipe");if index {t=72;}t=t+1;
    }
    syscall(11,mask,bytes,0,0,0,0);syscall(11,rgba,bytes,0,0,0,0);return 0;
}
