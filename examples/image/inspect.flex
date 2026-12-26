// Extract a display-order pair and inspect the results without a window system.
import "../../libs/image.flex";
import "../../libs/image/video-read.flex";
import "../../scripts/lib/host.flex";

fn inspect_save(c,dir,name,i) {
    h_assert(i && image_save(c,i,h_join(dir,name),0),image_error(c));
    return 0;
}
fn inspect_dot(i,x,y,color) {
    if x>=0 && x<image_width(i) && y>=0 && y<image_height(i) {
        bytes_store32(image_pixels(i)+image_stride(i)*y+4*x,color);
    }
    return 0;
}
fn inspect_round(v,n) {
    if v<0 {return (v-n/2)/n;}
    return (v+n/2)/n;
}
// A dot marks the end of the displacement. Clip each sample independently
// since a valid track near the boundary can leave the frame.
fn inspect_vector(i,x,y,dx,dy) {
    let n=dx;if n<0 {n=-n;}
    if dy>n {n=dy;}if -dy>n {n=-dy;}
    let j=0;
    while j<n {
        let u=x+inspect_round(dx*j,n);let v=y+inspect_round(dy*j,n);
        inspect_dot(i,u,v+1,0xff361b10);
        inspect_dot(i,u,v,0xffddf34a);
        j=j+1;
    }
    x=x+dx;y=y+dy;
    inspect_dot(i,x,y,0xffbcfaff);inspect_dot(i,x+1,y,0xffbcfaff);
    inspect_dot(i,x,y+1,0xffbcfaff);inspect_dot(i,x+1,y+1,0xffbcfaff);
    return 0;
}
fn inspect_motion(c,frame,flow) {
    let out=image_clone(c,frame);h_assert(out,image_error(c));
    let stride=image_width(out)/40;if stride<8 {stride=8;}
    let y=stride/2;
    while y<image_height(out) {
        let x=stride/2;
        while x<image_width(out) {
            if image_flow_confidence(flow,x,y)>=96 {
                let dx=inspect_round(image_flow_dx(flow,x,y),65536);
                let dy=inspect_round(image_flow_dy(flow,x,y),65536);
                if dx || dy {inspect_vector(out,x,y,dx,dy);}
            }
            x=x+stride;
        }
        y=y+stride;
    }
    return out;
}
fn inspect_features(c,frame) {
    let set=image_detect_features(c,frame,256,64,12);h_assert(set,image_error(c));
    let out=image_clone(c,frame);h_assert(out,image_error(c));
    let j=0;
    while j<image_feature_count(set) {
        let x=image_feature_x(set,j);let y=image_feature_y(set,j);
        let v=-4;
        while v<=4 {
            let u=-4;
            while u<=4 {
                let rr=u*u+v*v;
                if rr>=5 && rr<=16 {
                    let color=0xff321508;
                    if rr>=8 && rr<=13 {color=0xffddf34a;}
                    inspect_dot(out,x+u,y+v,color);
                }
                u=u+1;
            }
            v=v+1;
        }
        j=j+1;
    }
    image_features_free(set);return out;
}
fn main(argc,argv) {
    h_assert(argc==4 || argc==5,"inspect INPUT FRAME OUTPUT_DIR [STEP]");
    let index=h_number(load64(argv+16));let dir=load64(argv+24);
    h_assert(load8(dir),"missing output directory");
    let step=1;if argc==5 {step=h_number(load64(argv+32));}
    let c=image_context_scalar();h_assert(c,"image context");
    let r=video_open(load64(argv+8));h_assert(r,"cannot open movie");
    h_assert(step>=1 && index<video_frames(r)-step,"frame pair outside movie");
    h_assert(video_seek(r,index),"cannot seek first frame");
    let a=image_video_read(c,r);h_assert(a,image_error(c));
    if step>1 {h_assert(video_seek(r,index+step),"cannot seek second frame");}
    let b=image_video_read(c,r);h_assert(b,image_error(c));
    video_close(r);

    let flow=image_flow(c,a,b);h_assert(flow,image_error(c));
    h_mkdir(dir);
    inspect_save(c,dir,"first.png",a);
    inspect_save(c,dir,"next.png",b);
    let mid=image_interpolate_flow(c,a,b,flow,32768);
    inspect_save(c,dir,"middle.png",mid);image_free(mid);image_free(b);
    let vectors=inspect_motion(c,a,flow);
    inspect_save(c,dir,"flow.png",vectors);image_free(vectors);
    if image_flow_cut(flow) {h_print(1,"Scene cut detected\n");}
    image_flow_free(flow);
    let features=inspect_features(c,a);
    inspect_save(c,dir,"features.png",features);image_free(features);
    let edges=image_canny(c,a,35,90);
    inspect_save(c,dir,"edges.png",edges);image_free(edges);
    image_free(a);image_context_free(c);return h_reset(0);
}
