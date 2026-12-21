import "clip.flex";

// Positive signed screen area (Y down). Edges going up or right along the
// top include samples on the edge. The other edges use an integer bias.
fn rz_exclude(x,y) {return y>0 || (!y && x<0);}
fn rz_bounds(ax,ay,bx,by,cx,cy) {
    let x0=(pt_min(ax,pt_min(bx,cx))+127)>>8;
    let y0=(pt_min(ay,pt_min(by,cy))+127)>>8;
    let x1=(pt_max(ax,pt_max(bx,cx))-128)>>8;
    let y1=(pt_max(ay,pt_max(by,cy))-128)>>8;
    if load64(gpu_launch_word(2)+520) {
        // Warped samples need not be at the unwarped pixel centres.
        x0=pt_min(ax,pt_min(bx,cx))>>8;
        y0=pt_min(ay,pt_min(by,cy))>>8;
        x1=pt_min(gpu_launch_word(0)-1,pt_max(ax,pt_max(bx,cx))>>8);
        y1=pt_min(gpu_launch_word(1)-1,pt_max(ay,pt_max(by,cy))>>8);
    }
    if x0>x1 || y0>y1 {return 0;}
    return rz_rectangle(x0,y0,x1,y1);
}
// 96-byte projected triangle. A, B-A, C-A (signed Q8 pixels), area,
// reciprocal depths divided by area, top-left flags, three pairs of clip
// barycentrics, object pointer, bin rectangle and stable source index.
fn rz_emit(slot,source,o,a,b,c) {
    let q=gpu_launch_word(4)+slot*96;
    let va=gpu_shared_load64(a);let vb=gpu_shared_load64(b);let vc=gpu_shared_load64(c);
    let ax=rz_x(va);let ay=rz_y(va);
    let bx=rz_x(vb)-ax;let by=rz_y(vb)-ay;
    let cx=rz_x(vc)-ax;let cy=rz_y(vc)-ay;
    let area=bx*cy-cx*by;
    if !area {return 0;}
    if area<0 {
        let t=b;b=c;c=t;
        t=bx;bx=cx;cx=t;t=by;by=cy;cy=t;area= -area;
    }
    let rect=rz_bounds(ax,ay,ax+bx,ay+by,ax+cx,ay+cy);
    if !rect {return 0;}
    let bias=rz_exclude(cx-bx,cy-by)|(rz_exclude(-cx,-cy)<<1)|(rz_exclude(bx,by)<<2);
    let inv=gpu_f32_rcp_approx(rz_float(area));
    let da=gpu_f32_mul(gpu_shared_load64(a+512),inv);
    let db=gpu_f32_mul(gpu_shared_load64(b+512),inv);
    let dc=gpu_f32_mul(gpu_shared_load64(c+512),inv);
    store64(q,va);store64(q+8,rz_pair(bx,by));store64(q+16,rz_pair(cx,cy));store64(q+24,area);
    store64(q+32,rz_pair(da,db));store64(q+40,rz_pair(dc,bias));
    store64(q+48,gpu_shared_load64(a+1024));store64(q+56,gpu_shared_load64(b+1024));
    store64(q+64,gpu_shared_load64(c+1024));store64(q+72,o);store64(q+80,rect);store64(q+88,source);
    rz_references(rect,slot,0);return 1;
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    // A row table locates the first instance in a wave. Crossing into the
    // next instance only requires walking the adjacent draw records.
    let o=load64(input+368)+load64(load64(input+512)+(index>>5)*8)*256;
    while index>=load64(o+168) {o=o+256;}
    store64(gpu_launch_word(4)+index*96+80,0);
    let k=index-load64(o+160);
    if load64(o)==2 && !(load64(o+192)&(1<<(k>>1))) {return 0;}
    let src=load64(o+176)+k*load64(o+184);
    let focal=gpu_f32_mul(rz_float(load64(input+96)*gpu_launch_word(1)),0x3b800000);
    if load64(input+520) {focal=gpu_f32_mul(focal,gpu_f32_mul(pt_small(load64(input+528)),0x37800000));}
    let p=gpu_thread_x()*8;let spare=p+12288;let mask=0;let reject=31;let i=0;
    while i<3 {
        let code=rz_vertex(p+i*1536,o,src,i,input,focal);
        mask=mask|code;reject=reject&code;i=i+1;
    }
    if reject {return 0;}
    let n=3;let plane=0;
    while mask {
        if mask&1 {
            n=rz_clip(p,spare,n,plane);if n<3 {return 0;}
            let tmp=p;p=spare;spare=tmp;
        }
        mask=mask>>1;plane=plane+1;
    }
    i=0;
    while i<n {rz_project(p+i*1536);i=i+1;}
    i=1;
    while i+1<n {
        let slot=index;
        if i>1 {slot=count+gpu_device_add64(gpu_launch_word(3),1);}
        if slot<output {
            if i>1 {store64(gpu_launch_word(4)+slot*96+80,0);}
            rz_emit(slot,index,o,p,p+i*1536,p+(i+1)*1536);
        }
        i=i+1;
    }
    return 0;
}
fn main(){return 78;}
